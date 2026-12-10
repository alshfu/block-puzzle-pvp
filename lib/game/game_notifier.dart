/// game_notifier.dart — ViewModel партии (MVVM, слой ViewModel).
///
/// За что отвечает файл:
///   Управляет ходом партии поверх чистого ядра (Model): держит мешки и rng,
///   выставляет команды для View (выбор фигуры, поворот/отражение, постановка,
///   новая игра), сам ходит за бота и ведёт blitz-таймер с force-place на
///   таймауте (ТЗ §2.7.1). Никакого `BuildContext`, виджетов и `dart:ui` —
///   только Riverpod + ядро.
///
/// Накопители матча и расчёт итогов:
///   [GameState.tally] ведётся здесь на каждом ходе игрока 0 и пишется в
///   сохранёнку (resume не теряет статистику матча).
///   [GameNotifier.claimSettlement] — одноразовый «жетон» на начисление наград
///   за завершённую партию (см. `match_settlement.dart`).
///
/// Конец партии:
///   любой путь завершения (тупик после хода, отрыв, таймаут без ходов, бот
///   без ходов, «Смена руки» без ходов) стирает сохранёнку (через `_autoSave`
///   / `_endGame`) — «Продолжить» не может поднять уже законченную партию.
///
/// Таймеры:
///   `_botTimer`    — отложенный ход бота (читаемая пауза);
///   `_blitzTicker` — периодический опрос времени хода человека (100 мс);
///   оба переинициализируются на каждой смене хода методом [_armTimers] и
///   отменяются при dispose.
///
/// Время хода — по часам, а не по числу тиков:
///   остаток = «остаток на момент запуска отсчёта» − «прошло по монотонным
///   часам». Если таймер придушен (фоновая вкладка, оверлей Steam, лаг), тики
///   приходят реже, но лишнего времени игрок не получает. Часы инжектируются
///   через [blitzClockProvider] ([MonotonicClock]); в тестах подменяются
///   управляемыми ([debugBlitzClockFactory] — глобально для fake_async).
///
/// Соответствие TS: `src/ui/useGame.ts` (reducer + refs на bag/rng + бот через
/// setTimeout + blitz tick + forcePlace).
library;

import 'dart:async';

import 'package:block_duel/core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/settings_controller.dart';
import 'game_state.dart';
import 'match_config.dart';
import 'opening_hand.dart';
import 'saved_game.dart';
import 'saved_game_store.dart';

/// Задержка перед ходом бота по умолчанию (если настройка недоступна).
const Duration _botThinkDelayDefault = Duration(milliseconds: 350);

/// Период тика blitz-таймера.
const Duration _blitzTick = Duration(milliseconds: 100);

/// Монотонные часы: сколько времени прошло с момента их создания.
typedef MonotonicClock = Duration Function();

/// Фабрика монотонных часов: каждый вызов запускает новый отсчёт с нуля.
typedef MonotonicClockFactory = MonotonicClock Function();

/// Настоящие часы на [Stopwatch] (не зависят от перевода системного времени).
MonotonicClock _stopwatchClock() {
  final watch = Stopwatch()..start();
  return () => watch.elapsed;
}

/// Подмена фабрики часов по умолчанию для тестов (как `debug*Override` во
/// Flutter): тестовое окружение ставит сюда часы виртуального времени
/// fake_async, чтобы таймерные тесты оставались детерминированными. В
/// приложении всегда `null`.
MonotonicClockFactory? debugBlitzClockFactory;

/// Фабрика часов blitz-таймера. По умолчанию — [Stopwatch]; точка инъекции
/// для тестов (override провайдера либо [debugBlitzClockFactory]).
final blitzClockProvider = Provider<MonotonicClockFactory>(
  (ref) =>
      () => (debugBlitzClockFactory ?? _stopwatchClock)(),
);

/// ViewModel партии. Семейство по [MatchConfig]: конфиг приходит в конструктор
/// (API Riverpod 3.x: `NotifierT Function(ArgT)`), `build()` — без параметров.
class GameNotifier extends Notifier<GameState> {
  /// Конфигурация партии (режим, seed, правила) — ключ семейства.
  final MatchConfig config;

  /// Мешки фигур обоих игроков.
  late List<Bag> _bags;

  /// PRNG для решений бота (держим сам генератор, а не тир-офф `.next`, чтобы
  /// снимать его состояние для строгого детерминизма resume).
  late Mulberry32 _botRng;

  /// PRNG для force-place на таймауте. См. [_botRng].
  late Mulberry32 _forceRng;

  /// Таймер отложенного хода бота.
  Timer? _botTimer;

  /// Периодический тикер blitz-таймера хода человека.
  Timer? _blitzTicker;

  /// Часы текущего отсчёта хода (запускаются в [_armTimers]).
  MonotonicClock? _turnClock;

  /// Остаток времени хода (секунды) на момент запуска [_turnClock].
  double _turnBase = 0;

  /// Таймер снятия подсветки power-up «Подсказка».
  Timer? _hintTimer;

  /// Выданы ли уже итоги текущей завершённой партии (см. [claimSettlement]).
  bool _settled = false;

  /// Создаёт ViewModel для конкретной партии [config].
  GameNotifier(this.config);

  /// Одноразовое право на расчёт итогов партии: `true` ровно один раз после
  /// завершения партии (и снова — после [newGame] и следующего завершения).
  /// Пока партия идёт — `false`. Гарантирует, что награды за матч не
  /// начислятся дважды, сколько бы раз View ни дёрнул расчёт.
  bool claimSettlement() {
    if (!state.gameOver || _settled) return false;
    _settled = true;
    return true;
  }

  @override
  GameState build() {
    ref.onDispose(() {
      _botTimer?.cancel();
      _blitzTicker?.cancel();
      _hintTimer?.cancel();
    });
    // Resume: если просили продолжить и есть сохранёнка с тем же seed.
    if (config.resume) {
      final saved = ref.read(savedGameStoreProvider).load();
      if (saved != null && saved.seed == config.seed) {
        try {
          final restored = _restore(saved);
          _armTimers(restored);
          return restored;
        } catch (_) {
          // Битая сохранёнка (например усечённая доска → FormatException):
          // чистим её и стартуем свежую партию, а не крешим resume.
          ref.read(savedGameStoreProvider).clear();
        }
      }
    }
    final fresh = _freshState();
    _armTimers(fresh);
    return fresh;
  }

  // ── Команды View ─────────────────────────────────────────────────────────

  /// Выбирает фигуру из руки текущего игрока (сбрасывает ориентацию).
  void selectPiece(String pieceId) {
    if (!_inputReady) return;
    state = _withPreview(
      state.copyWith(selectedPieceId: pieceId, orientIndex: 0),
    );
  }

  /// Снимает выбор фигуры.
  void deselect() => state = _withPreview(
    state.copyWith(clearSelection: true, orientIndex: 0),
  );

  /// Поворачивает выбранную фигуру на следующую ориентацию.
  void rotateSelected() {
    if (state.paused || state.selectedPiece == null) return;
    state = state.copyWith(orientIndex: state.orientIndex + 1);
  }

  /// Ставит выбранную фигуру с якорем в `(r, c)`, если это допустимо.
  void placeAt(int r, int c) {
    if (!_inputReady) return;
    final piece = state.selectedPiece;
    final cells = state.activeCells;
    if (piece == null || cells == null) return;
    if (!canPlace(state.board, cells, r, c)) return;
    _applyPlacement(piece.id, cells, r, c);
  }

  /// Ставит/снимает партию с паузы: останавливает или перезапускает таймеры.
  void setPaused(bool value) {
    if (state.gameOver || state.paused == value) return;
    state = state.copyWith(paused: value);
    _armTimers(state);
  }

  /// Начинает новую партию с тем же конфигом (сбрасывает сохранёнку).
  void newGame() {
    ref.read(savedGameStoreProvider).clear();
    // Гасим висящий hint-таймер прошлой партии: иначе его отложенный колбэк
    // сработает уже в новой партии и дёрнет лишний clearHint/rebuild.
    _hintTimer?.cancel();
    _hintTimer = null;
    _settled = false;
    final fresh = _freshState();
    state = fresh;
    _armTimers(fresh);
  }

  // ── Power-ups (одиночные режимы) ───────────────────────────────────────────
  //
  // Действуют на текущего игрока-человека. Возвращают `true`, если эффект
  // применён (тогда View списывает 1 шт. из инвентаря). Порт `useGame.ts`
  // (powerSwapHand/powerHint/powerAutoPlay/powerClearRow/Col/Bomb).

  /// Доступны ли power-ups сейчас: ход человека и партия идёт.
  bool get _powerReady => _inputReady;

  /// Можно ли сейчас принимать игровой ввод человека: партия идёт, не на
  /// паузе и ход не бота. Пауза замораживает партию на уровне ViewModel —
  /// независимо от того, каким путём пришла команда (тап, клавиатура, pilot).
  bool get _inputReady =>
      !state.gameOver && !state.paused && !config.isBot(state.current);

  /// Обновляет всю руку текущего игрока новыми фигурами из его мешка.
  ///
  /// Сразу автосохраняет: View списывает предмет из инвентаря, и без снимка
  /// закрытие приложения вернуло бы старую руку (power-up сгорел бы впустую).
  /// Если новой рукой сходить нельзя — это тупик, и он обрабатывается так же,
  /// как тупик после обычного хода: партия завершается по счёту (иначе при
  /// выключенном блице игра зависла бы без ходов).
  bool powerSwapHand() {
    if (!_powerReady) return false;
    final p = state.current;
    final players = [...state.players];
    players[p] = players[p].copyWith(
      hand: _dealHand(_bags[p], config.cfg.handSize),
    );
    final next = state.copyWith(
      players: players,
      clearSelection: true,
      orientIndex: 0,
      clearHint: true,
      nextPieces: _peekNext(players),
    );
    if (!hasAnyMove(next.board, players[p].hand, config.cfg)) {
      _endGame(next);
      return true;
    }
    state = next;
    _autoSave();
    return true;
  }

  /// Подсвечивает лучший ход: выбирает фигуру, подгоняет ориентацию и ставит
  /// подсветку цели на 3 секунды. Возвращает `false`, если ходов нет.
  bool powerHint() {
    if (!_powerReady) return false;
    final move = _bestMove();
    if (move == null) return false;
    final os = orientations(
      move.type,
      config.cfg.rotationEnabled,
      config.cfg.flipEnabled,
    );
    final oi = _orientIndexOf(os, move.cells);
    final hint = [
      for (final cell in move.cells) Coord(move.r + cell.r, move.c + cell.c),
    ];
    state = _withPreview(
      state.copyWith(
        selectedPieceId: move.pieceId,
        orientIndex: oi,
        hintCells: hint,
      ),
    );
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(seconds: 3), () {
      _hintTimer = null;
      if (!state.gameOver) state = state.copyWith(clearHint: true);
    });
    return true;
  }

  /// Сам находит и применяет лучший ход текущего игрока.
  bool powerAutoPlay() {
    if (!_powerReady) return false;
    final move = _bestMove();
    if (move == null) return false;
    state = state.copyWith(clearHint: true);
    _applyPlacement(move.pieceId, move.cells, move.r, move.c);
    return true;
  }

  /// Очищает строку [row], начисляя очки текущему игроку.
  bool powerClearRow(int row) =>
      _applyArbitraryClear([for (int c = 0; c < boardSize; c++) Coord(row, c)]);

  /// Очищает столбец [col], начисляя очки текущему игроку.
  bool powerClearCol(int col) =>
      _applyArbitraryClear([for (int r = 0; r < boardSize; r++) Coord(r, col)]);

  /// Очищает квадрат 3×3 вокруг `(centerR, centerC)`.
  bool powerBomb(int centerR, int centerC) => _applyArbitraryClear([
    for (int dr = -1; dr <= 1; dr++)
      for (int dc = -1; dc <= 1; dc++) Coord(centerR + dr, centerC + dc),
  ]);

  // ── Pilot (скрытый авто-игрок для разработчиков) ───────────────────────────

  /// Один ход «пилота»: за текущего игрока-человека выбирает лучший ход
  /// (`chooseBotMove`), показывает выбор/ориентацию и ставит фигуру через
  /// штатный путь. Аналог TS-пилота (`src/ui/pilot`), но драйвит ViewModel.
  /// Возвращает `true`, если ход сделан.
  bool pilotPlayTurn() {
    if (!_inputReady) return false;
    final move = _bestMove();
    if (move == null) return false;
    final os = orientations(
      move.type,
      config.cfg.rotationEnabled,
      config.cfg.flipEnabled,
    );
    // Показать выбор и ориентацию (наглядно, как реальные действия игрока).
    state = _withPreview(
      state.copyWith(
        selectedPieceId: move.pieceId,
        orientIndex: _orientIndexOf(os, move.cells),
      ),
    );
    _applyPlacement(move.pieceId, move.cells, move.r, move.c);
    return true;
  }

  /// Лучший ход текущего игрока (оценка уровнем `hard`).
  CandidateMove? _bestMove() => chooseBotMove(
    state.board,
    state.currentPlayer.hand,
    BotLevel.hard,
    config.cfg,
    _botRng.next,
    context: _botContext(),
  );

  /// Открытая информация партии для бота уровня Hard: комбо и счёт ходящего,
  /// рука/комбо/счёт соперника. В соло-режиме соперника нет — его рука пуста.
  BotContext _botContext() {
    final me = state.currentPlayer;
    if (config.isSolo) return BotContext(combo: me.combo, score: me.score);
    final opp = state.players[1 - state.current];
    return BotContext(
      combo: me.combo,
      score: me.score,
      oppHand: opp.hand,
      oppCombo: opp.combo,
      oppScore: opp.score,
    );
  }

  /// Индекс ориентации в [os], совпадающей с [cells] (или 0).
  int _orientIndexOf(List<List<Coord>> os, List<Coord> cells) {
    for (int i = 0; i < os.length; i++) {
      if (_sameCells(os[i], cells)) return i;
    }
    return 0;
  }

  /// Поэлементное равенство наборов клеток (оба нормализованы ядром).
  bool _sameCells(List<Coord> a, List<Coord> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].r != b[i].r || a[i].c != b[i].c) return false;
    }
    return true;
  }

  /// Очищает произвольный набор клеток (только заполненные), начисляя очки
  /// текущему игроку как одиночную очистку. Ход НЕ передаётся. Возвращает
  /// `false`, если очищать нечего.
  bool _applyArbitraryClear(List<Coord> targets) {
    if (!_powerReady) return false;
    final cleared = <Coord>[
      for (final t in targets)
        if (t.r >= 0 &&
            t.r < boardSize &&
            t.c >= 0 &&
            t.c < boardSize &&
            state.board[t.r][t.c].filled)
          t,
    ];
    if (cleared.isEmpty) return false;
    final board = cloneBoard(state.board);
    applyClears(board, cleared);
    final p = state.current;
    final gained = scoreForMove(1, 0, false, config.cfg);
    final players = [...state.players];
    players[p] = players[p].copyWith(score: players[p].score + gained);
    state = state.copyWith(
      board: board,
      players: players,
      moveSeq: state.moveSeq + 1,
      lastClearCount: 0,
      lastPerfect: false,
      lastBaseGain: gained,
      lastBonusGain: 0,
      lastPerfectGain: 0,
      clearHint:
          true, // Очки power-up идут в «базу» разбивки (как раньше считал View).
      tally: p == 0
          ? state.tally.afterMove(
              clearCount: 0,
              comboAfter: players[0].combo,
              perfectClear: false,
              baseGain: gained,
              bonusGain: 0,
              perfectGain: 0,
            )
          : null,
    );
    _autoSave();
    return true;
  }

  // ── Старт партии ─────────────────────────────────────────────────────────

  /// Создаёт стартовое состояние: новые мешки, розданные руки, пустая доска.
  GameState _freshState() {
    _bags = [Bag(config.seed), Bag(config.seed ^ 0x9e3779b9)];
    _botRng = Mulberry32(config.seed + 777);
    _forceRng = Mulberry32(config.seed + 999);
    final names = [
      switch (config.mode) {
        MatchMode.hotseat => 'Игрок 1',
        MatchMode.botvbot => 'Бот 1',
        _ => 'Ты',
      },
      switch (config.mode) {
        MatchMode.hotseat => 'Игрок 2',
        MatchMode.botvbot => 'Бот 2',
        _ => 'Бот',
      },
    ];
    // Игроку 0 (человеку) гарантируем валидный стартовый hand (ROADMAP § 8.3) —
    // на пустой доске это защитная проверка (последовательность мешка та же).
    final players = [
      for (int i = 0; i < 2; i++)
        PlayerState(
          score: 0,
          combo: 0,
          hand: i == 0
              ? dealOpeningHand(
                  _bags[0],
                  config.cfg.handSize,
                  emptyBoard(),
                  config.cfg,
                )
              : _dealHand(_bags[i], config.cfg.handSize),
          name: names[i],
        ),
    ];
    final limit = turnTimeForRound(0, config.cfg);
    return GameState(
      board: emptyBoard(),
      players: players,
      current: 0,
      round: 0,
      gameOver: false,
      winner: null,
      selectedPieceId: null,
      orientIndex: 0,
      turnLimit: limit,
      turnRemaining: limit,
      cfg: config.cfg,
      nextPieces: _peekNext(players),
    );
  }

  /// Следующая фигура каждого игрока (для превью «дальше») — ровно та, что
  /// выдаст [Bag.drawAvoiding] после хода.
  ///
  /// Добор избегает типов, ОСТАЮЩИХСЯ в руке, поэтому результат зависит от
  /// того, какой фигурой сыграют: для текущего игрока берём выбранную
  /// ([selectedPieceId]); пока выбора нет (и для второго игрока) — первую в
  /// руке. Как только фигура выбрана, превью точное.
  List<PieceType> _peekNext(
    List<PlayerState> players, {
    int? current,
    String? selectedPieceId,
  }) => [
    for (var i = 0; i < players.length; i++)
      _bags[i].peekAvoiding(
        _typesLeftAfterPlaying(
          players[i].hand,
          i == current ? selectedPieceId : null,
        ),
      ),
  ];

  /// Типы, которые останутся в руке [hand], если сыграть фигуру [playedId]
  /// (или первую, если [playedId] не задан / не найден).
  Set<PieceType> _typesLeftAfterPlaying(
    List<PieceInstance> hand,
    String? playedId,
  ) {
    if (hand.isEmpty) return const {};
    final played = hand.any((p) => p.id == playedId) ? playedId : hand.first.id;
    return {
      for (final p in hand)
        if (p.id != played) p.type,
    };
  }

  /// Пересчитывает превью под текущий выбор фигуры в [s].
  GameState _withPreview(GameState s) => s.copyWith(
    nextPieces: _peekNext(
      s.players,
      current: s.current,
      selectedPieceId: s.selectedPieceId,
    ),
  );

  /// Раздаёт руку из [k] фигур, по возможности без повторов типов.
  List<PieceInstance> _dealHand(Bag bag, int k) {
    final hand = <PieceInstance>[];
    for (int i = 0; i < k; i++) {
      hand.add(bag.drawAvoiding(hand.map((p) => p.type).toSet()));
    }
    return hand;
  }

  // ── Save / resume ──────────────────────────────────────────────────────────

  /// Восстанавливает состояние из сохранёнки: мешки (точное внутреннее
  /// состояние), руки (клетки выводятся из типа), доска, ход, раунд. rng бота и
  /// force-place воссоздаются от seed (допустимая микро-расхождение).
  GameState _restore(SavedGame saved) {
    _bags = [for (final b in saved.bags) b.toBag()];
    // Строгий детерминизм: если снимок содержит состояние RNG — восстанавливаем
    // его точно; иначе (старые сохранёнки) воссоздаём от seed (прежнее поведение).
    _botRng = saved.botRngState != null
        ? Mulberry32.fromState(saved.botRngState!)
        : Mulberry32(config.seed + 777);
    _forceRng = saved.forceRngState != null
        ? Mulberry32.fromState(saved.forceRngState!)
        : Mulberry32(config.seed + 999);
    final players = [
      for (final sp in saved.players)
        PlayerState(
          score: sp.score,
          combo: sp.combo,
          name: sp.name,
          hand: [
            for (final h in sp.hand)
              PieceInstance(
                id: h.id,
                type: h.type,
                cells: normalize(baseShapes[h.type]!),
              ),
          ],
        ),
    ];
    final limit = turnTimeForRound(saved.round, config.cfg);
    return GameState(
      board: decodeBoard(saved.board),
      players: players,
      current: saved.current,
      round: saved.round,
      gameOver: false,
      winner: null,
      selectedPieceId: null,
      orientIndex: 0,
      turnLimit: limit,
      turnRemaining: limit,
      cfg: config.cfg,
      nextPieces: _peekNext(players),
      tally: saved.tally,
    );
  }

  /// Снимает текущее состояние партии в сериализуемую сохранёнку.
  SavedGame _snapshot() => SavedGame(
    mode: config.mode,
    botLevel: config.botLevel,
    seed: config.seed,
    board: encodeBoard(state.board),
    players: [
      for (final p in state.players)
        SavedPlayer(
          score: p.score,
          combo: p.combo,
          name: p.name,
          hand: [for (final pi in p.hand) (id: pi.id, type: pi.type)],
        ),
    ],
    bags: [for (final b in _bags) BagSnapshot.of(b)],
    current: state.current,
    round: state.round,
    botRngState: _botRng.state,
    forceRngState: _forceRng.state,
    rules: SavedRules.of(config.cfg),
    tally: state.tally,
  );

  /// Авто-сохранение после хода: пишем снимок (или удаляем сохранёнку по
  /// завершении). Зрительский bot×bot не сохраняем.
  void _autoSave() {
    if (config.mode == MatchMode.botvbot) return;
    final store = ref.read(savedGameStoreProvider);
    if (state.gameOver) {
      store.clear();
    } else {
      store.save(_snapshot());
    }
  }

  // ── Ход ──────────────────────────────────────────────────────────────────

  /// Применяет постановку фигуры [pieceId] (клетки [cells]) с якорем `(r, c)`:
  /// очистка, очки, пополнение руки, передача хода, сброс таймера, тупик.
  void _applyPlacement(String pieceId, List<Coord> cells, int r, int c) {
    final player = state.current;
    final board = cloneBoard(state.board);
    place(board, cells, r, c, player);
    final clears = findClears(board);
    applyClears(board, clears.cleared);
    final perfect = clears.count > 0 && isPerfectClear(board);

    final before = state.players[player];
    // Полная формула очков (паритет с TS-офлайн `useGame.ts` и онлайн-сервером):
    // box-бонус, placement за тип фигуры, speed-бонус по остатку времени. Раньше
    // офлайн считал упрощённым scoreForMove (без них) — расхождение паритета.
    final piece = before.hand.firstWhere((p) => p.id == pieceId);
    final timeRatio = (config.cfg.turnTimerEnabled && state.turnLimit > 0)
        ? (state.turnRemaining / state.turnLimit).clamp(0.0, 1.0)
        : null;
    final breakdown = scoreMoveDetailed(
      ScoreInput(
        rows: clears.rows.length,
        cols: clears.cols.length,
        boxes: clears.boxes.length,
        pieceType: piece.type,
        combo: before.combo,
        perfect: perfect,
        timeRatio: timeRatio,
        cfg: config.cfg,
      ),
    );
    final gained = breakdown.total;
    // Разбивка для накопления и экрана результата.
    final baseGain = breakdown.base + breakdown.placement;
    final perfectGain = breakdown.perfectBonus;
    final bonusGain = gained - baseGain - perfectGain;
    final newHand = [
      for (final p in before.hand)
        if (p.id != pieceId) p,
    ];
    newHand.add(_bags[player].drawAvoiding(newHand.map((p) => p.type).toSet()));

    final players = [...state.players];
    players[player] = before.copyWith(
      score: before.score + gained,
      combo: clears.count > 0 ? before.combo + 1 : 0,
      hand: newHand,
    );

    // В аркаде ход не передаётся (соло), раунд растёт каждым ходом; иначе —
    // обычная передача и инкремент раунда после хода игрока 1.
    final next = config.isSolo ? player : 1 - player;
    final round = config.isSolo
        ? state.round + 1
        : (player == 1 ? state.round + 1 : state.round);
    final limit = turnTimeForRound(round, config.cfg);

    var nextState = state.copyWith(
      board: board,
      players: players,
      current: next,
      round: round,
      clearSelection: true,
      orientIndex: 0,
      turnLimit: limit,
      turnRemaining: limit,
      moveSeq: state.moveSeq + 1,
      lastClearCount: clears.count,
      lastPerfect: perfect,
      lastBaseGain: baseGain,
      lastBonusGain: bonusGain,
      lastPerfectGain: perfectGain,
      nextPieces: _peekNext(players),
      // Накопители матча — только по ходам игрока 0.
      tally: player == 0
          ? state.tally.afterMove(
              clearCount: clears.count,
              comboAfter: players[0].combo,
              perfectClear: perfect,
              baseGain: baseGain,
              bonusGain: bonusGain,
              perfectGain: perfectGain,
            )
          : null,
    );

    // Досрочная победа по отрыву (только если задана в конфиге, см.
    // [MatchConfig.leadToWin]) либо тупик: следующий игрок не может сходить.
    final lead = config.leadToWin;
    final leadReached =
        lead != null &&
        !config.isSolo &&
        (players[0].score - players[1].score).abs() >= lead;
    if (leadReached || !hasAnyMove(board, players[next].hand, config.cfg)) {
      nextState = _finishGame(nextState);
    }

    state = nextState;
    _armTimers(state);
    _autoSave();
  }

  /// Завершает партию: считает победителя по счёту (равенство — ничья).
  GameState _finishGame(GameState s) {
    final s0 = s.players[0].score;
    final s1 = s.players[1].score;
    final winner = s0 == s1 ? null : (s0 > s1 ? 0 : 1);
    return s.copyWith(
      gameOver: true,
      winner: winner,
      clearWinner: winner == null,
      clearSelection: true,
    );
  }

  /// Завершает партию из состояния [s] вне обычного хода (тупик на таймауте,
  /// у бота, после «Смены руки»): фиксирует победителя, гасит таймеры и
  /// стирает сохранёнку — как и завершение после хода в [_applyPlacement].
  void _endGame(GameState s) {
    state = _finishGame(s);
    _armTimers(state);
    _autoSave();
  }

  // ── Таймеры (бот + blitz) ──────────────────────────────────────────────────

  /// Переинициализирует таймеры под ход состояния [s]: бот — отложенный ход;
  /// человек — запуск blitz-тикера (если таймер включён). Состояние не эмитит
  /// (лимит уже выставлен при смене хода).
  void _armTimers(GameState s) {
    _botTimer?.cancel();
    _blitzTicker?.cancel();
    if (s.gameOver || s.paused) return;
    if (config.isBot(s.current)) {
      final fixed = config.botThinkDelay;
      final delayMs = ref.read(settingsControllerProvider).botDelayMs;
      _botTimer = Timer(
        fixed ??
            (delayMs > 0
                ? Duration(milliseconds: delayMs)
                : _botThinkDelayDefault),
        _botMove,
      );
      return;
    }
    if (!s.turnLimit.isFinite) return; // blitz выключен
    // Отсчёт от текущего остатка: после паузы он продолжается, а не начинается
    // заново; время на паузе в него не попадает (часы новые).
    _turnBase = s.turnRemaining;
    _turnClock = ref.read(blitzClockProvider)();
    _blitzTicker = Timer.periodic(_blitzTick, (_) => _tick());
  }

  /// Один тик blitz-таймера: остаток по часам (а не «минус шаг за тик» —
  /// придушенный таймер не дарит время), при нуле — force-place.
  void _tick() {
    final s = state;
    if (s.gameOver || s.paused || config.isBot(s.current)) {
      _blitzTicker?.cancel();
      return;
    }
    final clock = _turnClock;
    if (clock == null) return;
    final remaining = _turnBase - clock().inMicroseconds / 1e6;
    // Порог в полмиллисекунды гасит погрешность вычитания дробей: ровно на
    // границе лимита время считается истёкшим.
    if (remaining <= 0.0005) {
      _onTimeout();
    } else {
      state = s.copyWith(turnRemaining: remaining);
    }
  }

  /// Таймаут хода: ставит фигуру force-place (предпочитая выбранную), либо
  /// завершает партию при тупике.
  void _onTimeout() {
    _blitzTicker?.cancel();
    final s = state;
    final move = forcePlace(
      s.board,
      s.currentPlayer.hand,
      config.cfg,
      _forceRng.next,
      preferredPieceId: s.selectedPieceId,
    );
    if (move == null) {
      _endGame(s);
      return;
    }
    _applyPlacement(move.pieceId, move.cells, move.r, move.c);
  }

  /// Ход бота: выбирает и применяет ход, либо завершает партию при тупике.
  void _botMove() {
    if (state.gameOver || !config.isBot(state.current)) return;
    final move = chooseBotMove(
      state.board,
      state.currentPlayer.hand,
      config.botLevel,
      config.cfg,
      _botRng.next,
      context: _botContext(),
    );
    if (move == null) {
      _endGame(state);
      return;
    }
    _applyPlacement(move.pieceId, move.cells, move.r, move.c);
  }
}

/// Провайдер ViewModel партии (семейство по [MatchConfig]).
final gameProvider =
    NotifierProvider.family<GameNotifier, GameState, MatchConfig>(
      GameNotifier.new,
    );
