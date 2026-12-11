/// online_game_screen.dart — экран живого онлайн-матча (View, сборка).
///
/// За что отвечает файл:
///   Собирает онлайн-партию: адаптирует серверное состояние в [GameState] и
///   переиспустит игровые виджеты (BoardView/HandView/Scoreboard/TurnTimer),
///   отправляет ходы в [OnlineGameNotifier], играет звук/конфетти по диффу и
///   показывает оверлеи (соперник ушёл, переподключение, конец матча с
///   ремачом). Игровой логики нет — она на сервере; здесь только View+команды.
///
/// Управление — то же, что в офлайн-партии (общий обработчик
/// `lib/ui/input/game_input.dart`), кроме паузы (часы хода у сервера):
///   1 / 2 / 3, Tab / Shift+Tab — выбрать фигуру; R — повернуть; F — отразить;
///   стрелки / WASD — целевая клетка; Enter / Space — поставить; Esc — снять
///   выбор. Мышь: клик или перетаскивание из руки — поставить (на отпускании),
///   колесо / правая кнопка — повернуть, средняя кнопка — отразить.
///
/// Паритет с офлайн-экраном: место под таймер зарезервировано на всю партию
/// (доска не прыгает при смене хода), учитываются настройки «призрак» и
/// «нейтральные клетки», а «Сдаться» и «Меню» во время матча спрашивают
/// подтверждение (диалог управляется и с клавиатуры: Tab / Enter / Esc).
///
/// Потеря фокуса окна на онлайн-матч НЕ влияет: паузы нет, часы у сервера.
///
/// Соответствие TS: `screens/OnlineGame.tsx`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../achievements/achievement.dart';
import '../../../achievements/achievements_controller.dart';
import '../../../achievements/engine.dart';
import '../../../achievements/stats_controller.dart';
import '../../../audio/audio_service.dart';
import '../../../audio/sfx.dart';
import '../../../game/game_state.dart';
import '../../../l10n/tr.dart';
import '../../../online/online_game_notifier.dart';
import '../../../online/online_match_state.dart';
import '../../../online/online_models.dart';
import '../../../online/online_to_game_state.dart';
import '../../../pilot/developer.dart';
import '../../../profile/profile_controller.dart';
import '../../../quests/quest.dart';
import '../../../quests/quests_controller.dart';
import '../../../settings/settings_controller.dart';
import '../../../shop/skins.dart';
import '../../../shop/skins_controller.dart';
import '../../decor/toast_stack.dart';
import '../../design_tokens.dart';
import '../../game/confetti_overlay.dart';
import '../../input/game_input.dart';
import '../../input/piece_mouse_shortcuts.dart';
import '../../responsive.dart';
import '../../theme/theme_controller.dart';
import '../../widgets/board_view.dart';
import '../../widgets/hand_view.dart';
import '../../widgets/pilot_hud.dart';
import '../../widgets/scaled_box.dart';
import '../../widgets/scoreboard.dart';
import '../../widgets/turn_timer.dart';
import 'online_overlays.dart';

/// Экран живого онлайн-матча.
class OnlineGameScreen extends ConsumerStatefulWidget {
  /// Id игровой комнаты.
  final String roomId;

  /// Свой профиль (для `hello`).
  final OnlineProfile me;

  /// Профиль соперника (для отображения до `joined`).
  final OnlineProfile opponent;

  /// Токен слота из `matched` (SEC-2) — для аутентификации в `hello`.
  final String? token;

  /// Играть за себя автопилотом с первого хода (ИИ ведущего эфира). В этом
  /// режиме экран сам уходит на [returnTo] после матча или если соперник так
  /// и не появился.
  final bool autoPilot;

  /// Куда уходить по «в меню» и после матча (`null` — меню онлайна).
  final String? returnTo;

  /// Создаёт экран.
  const OnlineGameScreen({
    super.key,
    required this.roomId,
    required this.me,
    required this.opponent,
    this.token,
    this.autoPilot = false,
    this.returnTo,
  });

  @override
  ConsumerState<OnlineGameScreen> createState() => _OnlineGameScreenState();
}

class _OnlineGameScreenState extends ConsumerState<OnlineGameScreen>
    with GameInputMixin<OnlineGameScreen> {
  late final OnlineMatchArgs _args = OnlineMatchArgs(
    roomId: widget.roomId,
    me: widget.me,
    token: widget.token,
  );
  final ConfettiGame _confetti = ConfettiGame();

  /// id матча, по которому уже записан результат — защита от двойной записи;
  /// при ремаче приходит новый matchId, поэтому результат запишется снова.
  String? _recordedMatchId;

  /// Тосты о вновь разблокированных PvP-ачивках.
  final List<AchievementDef> _toasts = [];

  // ── Скрытый pilot (таймер у экрана; HUD — общий PilotHud) ──────────────────
  /// Таймер цикла пилота (null — выключен).
  Timer? _pilotTimer;

  /// На паузе ли пилот.
  bool _pilotPaused = false;

  /// Сколько ходов сделал пилот за сессию.
  int _pilotMoves = 0;

  /// Период хода пилота (как у офлайн-пилота).
  static const Duration _pilotTick = Duration(milliseconds: 650);

  /// Период хода автопилота эфира — темп Авто-шоу (ход в 0,5 c).
  static const Duration _autoPilotTick = Duration(milliseconds: 500);

  /// Сколько показывать итог матча в эфире перед возвратом.
  static const Duration _autoReturnAfterResult = Duration(seconds: 7);

  /// Сколько ждать соперника, прежде чем вернуться (не пришёл по ссылке).
  static const Duration _autoReturnNoShow = Duration(seconds: 40);

  /// Таймер авто-возврата на [OnlineGameScreen.returnTo] (режим автопилота).
  Timer? _autoReturn;

  /// Куда уходить по «в меню».
  String get _exitRoute => widget.returnTo ?? '/online';

  @override
  void initState() {
    super.initState();
    if (widget.autoPilot) {
      _pilotTimer = Timer.periodic(_autoPilotTick, (_) => _pilotStep());
      _armAutoReturn(_autoReturnNoShow);
    }
  }

  /// (Пере)взводит авто-возврат через [after] — только в режиме автопилота.
  void _armAutoReturn(Duration after) {
    if (!widget.autoPilot) return;
    _autoReturn?.cancel();
    _autoReturn = Timer(after, () {
      if (mounted) context.go(_exitRoute);
    });
  }

  /// Запускает пилота: по таймеру играет за нас, когда наш ход.
  void _startPilot() {
    if (_pilotTimer != null) return;
    setState(() {
      _pilotPaused = false;
      _pilotMoves = 0;
    });
    _pilotTimer = Timer.periodic(_pilotTick, (_) => _pilotStep());
  }

  /// Один тик пилота: ход, если сейчас наш ход. Ремач не запрашивает —
  /// в онлайне на него нужно согласие соперника (в отличие от офлайн-цикла).
  void _pilotStep() {
    if (_pilotPaused || !mounted) return;
    final vm = ref.read(onlineGameProvider(_args).notifier);
    if (vm.pilotPlayTurn()) {
      setState(() => _pilotMoves++);
    }
  }

  void _togglePilotPause() => setState(() => _pilotPaused = !_pilotPaused);

  void _stopPilot() {
    _pilotTimer?.cancel();
    _pilotTimer = null;
    setState(() => _pilotPaused = false);
  }

  @override
  void dispose() {
    _autoReturn?.cancel();
    _pilotTimer?.cancel();
    super.dispose();
  }

  // ── Общий ввод (клавиатура/мышь) — команды для [GameInputMixin] ──────────

  /// Серверное состояние как [GameState] с локальным выбором фигуры.
  GameState? _gameStateOf(OnlineMatchState match) {
    final game = match.game;
    if (game == null) return null;
    return onlineToGameState(game, you: match.you).copyWith(
      selectedPieceId: match.selectedPieceId,
      orientIndex: match.orientIndex,
    );
  }

  @override
  GameState? get inputGame => _gameStateOf(ref.read(onlineGameProvider(_args)));

  @override
  bool get inputEnabled {
    final m = ref.read(onlineGameProvider(_args));
    final g = m.game;
    return m.connected && g != null && !g.isOver && g.current == m.you;
  }

  @override
  void inputSelect(String pieceId) =>
      ref.read(onlineGameProvider(_args).notifier).selectPiece(pieceId);

  @override
  void inputRotate() =>
      ref.read(onlineGameProvider(_args).notifier).rotateSelected();

  @override
  void inputDeselect() =>
      ref.read(onlineGameProvider(_args).notifier).deselect();

  @override
  void inputPlace(int r, int c) =>
      ref.read(onlineGameProvider(_args).notifier).placeAt(r, c);

  // ── Подтверждения (сдаться / выйти) ───────────────────────────────────────

  /// Спрашивает подтверждение опасного действия. Кнопка отмены в фокусе по
  /// умолчанию: случайный Enter ничего не ломает; Esc закрывает диалог.
  Future<bool> _confirm({
    required String title,
    required String body,
    required String confirmLabel,
    required Key confirmKey,
  }) async {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.panel,
        title: Text(title, style: TextStyle(color: theme.ink)),
        content: Text(body, style: TextStyle(color: theme.muted)),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              tr('Остаться в игре'),
              style: TextStyle(color: theme.ink),
            ),
          ),
          FilledButton(
            key: confirmKey,
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: theme.bad,
              foregroundColor: theme.onAccent,
            ),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  /// «Сдаться»: только после подтверждения.
  Future<void> _confirmResign() async {
    final ok = await _confirm(
      title: tr('Сдаться в этом матче?'),
      body: tr('Матч сразу закончится твоим поражением.'),
      confirmLabel: tr('Да, сдаться'),
      confirmKey: const Key('online-confirm-resign'),
    );
    if (ok && mounted) ref.read(onlineGameProvider(_args).notifier).resign();
  }

  /// «Меню»: пока матч идёт — после подтверждения; после конца матча или при
  /// окончательной потере связи — сразу.
  Future<void> _confirmLeave() async {
    final m = ref.read(onlineGameProvider(_args));
    final live = m.game != null && !m.game!.isOver && !m.connectionLost;
    if (live) {
      final ok = await _confirm(
        title: tr('Выйти из матча?'),
        body: tr('Матч ещё идёт. Если не вернуться, он будет проигран.'),
        confirmLabel: tr('Да, выйти'),
        confirmKey: const Key('online-confirm-leave'),
      );
      if (!ok) return;
    }
    if (mounted) context.go(_exitRoute);
  }

  /// Сегодняшняя дата `YYYY-MM-DD` (клиентская) — для серии «дней подряд».
  String _today() {
    final d = DateTime.now();
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  /// Звук/эффекты по диффу состояния матча.
  void _reactToDiff(OnlineMatchState? prev, OnlineMatchState next) {
    final audio = ref.read(audioServiceProvider);
    final reduceMotion = ref.read(settingsControllerProvider).reduceMotion;

    // Ход совершён (любым игроком): звук + конфетти на perfect.
    if (prev != null && next.moveSeq > prev.moveSeq) {
      final cleared = next.game?.lastClearedCells ?? const [];
      if (next.lastPerfect) {
        audio.play(Sfx.perfect);
        if (!reduceMotion) {
          final t = Theme.of(context).extension<BlockDuelTheme>()!;
          _confetti.burst([t.p0, t.p1, t.good]);
        }
      } else if (cleared.isNotEmpty) {
        audio.playClear((cleared.length / 9).round().clamp(1, 8));
      } else {
        audio.play(Sfx.place);
      }
    }

    // Конец матча: звук исхода + запись результата (один раз на matchId).
    final justOver =
        (prev?.game?.isOver != true) && (next.game?.isOver == true);
    // Автопилот эфира: матч начался — снимаем ожидание соперника; закончился —
    // показываем итог и возвращаемся к Авто-шоу.
    if (widget.autoPilot) {
      // Первый сделанный ход — соперник на месте, ожидание снимаем.
      final moved = next.moveSeq > (prev?.moveSeq ?? 0);
      if (moved && next.game?.isOver != true) _autoReturn?.cancel();
      if (justOver) _armAutoReturn(_autoReturnAfterResult);
    }
    if (justOver) {
      final game = next.game!;
      final result = game.result;
      final winner = result?.winner ?? -1;
      final draw = winner < 0;
      audio.play(draw ? Sfx.draw : (winner == next.you ? Sfx.win : Sfx.lose));
      // ИИ ведущего эфира (автопилот) — не игрок: его матчи не идут в
      // профиль, статистику и ачивки (и не засыпают кадр тостами).
      if (!widget.autoPilot && _recordedMatchId != game.matchId) {
        _recordedMatchId = game.matchId;
        _recordMatch(next);
      }
    }
  }

  /// Записывает итог онлайн-матча: профильные W/L/D, накопительную статистику и
  /// прогон движка PvP-ачивок (вновь разблокированные → тосты).
  void _recordMatch(OnlineMatchState s) {
    final game = s.game!;
    final result = game.result;
    final winner = result?.winner ?? -1;
    final won = winner == s.you;
    final drew = winner < 0;
    final you = s.you;
    final opIndex = 1 - you;

    final scores = result?.scores ?? const [0, 0];
    final myScore = you < scores.length ? scores[you] : 0;
    final opScore = opIndex < scores.length ? scores[opIndex] : 0;
    final scoreGap = myScore - opScore;
    final opId = opIndex < game.players.length
        ? game.players[opIndex].id
        : 'unknown';
    final opNick = opIndex < game.players.length
        ? game.players[opIndex].nick
        : '';
    final themeId = ref.read(themeControllerProvider).name;
    // Мой рейтинг ПОСЛЕ матча (сервер прислал в финальном result).
    final elos = result?.elos;
    final myElo = (elos != null && you < elos.length) ? elos[you] : null;

    // Профильные счётчики (как раньше).
    ref
        .read(profileControllerProvider.notifier)
        .recordOnlineResult(outcome: drew ? 0 : (won ? 1 : -1));

    // Недельные/сезонные квесты: онлайн-победы и общий зачёт (ROADMAP § 8.4).
    ref
        .read(questsControllerProvider.notifier)
        .recordEvent(
          QuestEvent(
            won: won,
            online: true,
            onlineWin: won,
            perfect: s.matchPerfects > 0,
            clears: s.matchClears,
          ),
        );

    // Накопительная статистика → снимок ПОСЛЕ матча.
    final stats = ref
        .read(statsControllerProvider.notifier)
        .recordOnline(
          won: won,
          drew: drew,
          matchClears: s.matchClears,
          perfects: s.matchPerfects,
          maxMultiClear: s.matchMaxMulti,
          bestCombo: s.matchBestCombo,
          turnCount: game.turnCount,
          themeId: themeId,
          opponentId: opId,
          opponentNick: opNick,
          today: _today(),
        );

    // PvP-ачивки. myElo приходит от сервера в финальном result (для on_e_*/on_top).
    final fresh = ref
        .read(achievementsControllerProvider.notifier)
        .recordOnlineMatch(
          stats,
          OnlineMatchInfo(
            won: won,
            drew: drew,
            scoreGap: scoreGap,
            opponentScore: opScore,
            turnCount: game.turnCount,
            maxMultiClear: s.matchMaxMulti,
            bestCombo: s.matchBestCombo,
            themeId: themeId,
            opponentId: opId,
            reason: result?.reason,
            myElo: myElo,
          ),
        );
    if (fresh.isNotEmpty && mounted) {
      setState(() => _toasts.addAll(fresh));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    ref.listen(onlineGameProvider(_args), _reactToDiff);

    final match = ref.watch(onlineGameProvider(_args));
    final vm = ref.read(onlineGameProvider(_args).notifier);
    final game = match.game;

    if (game == null) {
      // Подключение окончательно не удалось (лимит попыток / отказ сервера):
      // вместо вечного спиннера — причина и выход в меню.
      final lost = match.connectionLost;
      return Scaffold(
        backgroundColor: theme.bg,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (lost)
                  Icon(Icons.cloud_off_outlined, color: theme.bad, size: 40)
                else
                  CircularProgressIndicator(color: theme.p0),
                const SizedBox(height: 16),
                Text(
                  lost
                      ? tr('Не удалось подключиться к матчу')
                      : tr('Подключение к матчу…'),
                  key: lost ? const Key('online-connect-failed') : null,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: lost ? theme.ink : theme.muted,
                    fontSize: 14,
                  ),
                ),
                if (lost) ...[
                  if (match.lastError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      match.lastError!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: theme.muted, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => context.go(_exitRoute),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('В меню'),
                    style: TextButton.styleFrom(foregroundColor: theme.ink),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final gs = _gameStateOf(match)!;
    final settings = ref.watch(settingsControllerProvider);
    final myTurn = match.connected && !game.isOver && game.current == match.you;
    final canRotate =
        gs.selectedPiece != null &&
        (game.cfg.rotationEnabled || game.cfg.flipEnabled);

    return Focus(
      autofocus: true,
      onKeyEvent: handleGameKey,
      child: Scaffold(
        backgroundColor: theme.bg,
        body: Stack(
          children: [
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 720;
                  // Просторная панель с крупной рукой — только когда она помещается.
                  final panelSpec = widePanelSpec(MediaQuery.sizeOf(context));
                  // Жесты мыши для выбранной фигуры (колесо/правая/средняя).
                  final mouseOn = myTurn && gs.selectedPiece != null;
                  final board = PieceMouseShortcuts(
                    enabled: mouseOn,
                    onRotate: vm.rotateSelected,
                    onFlip: flipCallback,
                    child: BoardView(
                      state: gs,
                      theme: theme,
                      onPlace: vm.placeAt,
                      showGhost: settings.ghostEnabled,
                      // Доступность (§ 10.3): нейтральные клетки — игнор скинов.
                      skin: settings.accessibilityNeutralSkins
                          ? SkinStyle.plain
                          : skinStyleOf(
                              ref.watch(skinsControllerProvider).equipped,
                            ),
                      cursor: boardCursor,
                    ),
                  );
                  // Место под таймер держим всю партию: на ходу соперника он
                  // скрыт, но высоту сохраняет — доска не прыгает при смене
                  // хода (как на офлайн-экране).
                  final timerOn = gs.turnLimit.isFinite && gs.turnLimit > 0;
                  final timer = Visibility(
                    visible: myTurn,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: TurnTimer(state: gs, theme: theme),
                  );
                  final topBar = _TopBar(
                    theme: theme,
                    onMenu: _confirmLeave,
                    onResign: game.isOver ? null : _confirmResign,
                    reconnecting:
                        !match.connected &&
                        !game.isOver &&
                        !match.connectionLost,
                    connectionLost: match.connectionLost && !game.isOver,
                  );
                  final panel = <Widget>[
                    _Controls(
                      theme: theme,
                      myTurn: myTurn,
                      canRotate: canRotate,
                      hasSelection: gs.selectedPiece != null,
                      onRotate: vm.rotateSelected,
                      onDeselect: vm.deselect,
                    ),
                    const SizedBox(height: 10),
                    PieceMouseShortcuts(
                      enabled: mouseOn,
                      onRotate: vm.rotateSelected,
                      onFlip: flipCallback,
                      child: HandView(
                        hand: gs.currentPlayer.hand,
                        selectedId: gs.selectedPieceId,
                        selectedCells: gs.activeCells,
                        interactive: myTurn,
                        owner: game.current,
                        theme: theme,
                        onSelect: vm.selectPiece,
                        onRotate: vm.rotateSelected,
                        slotScale: wide ? panelSpec.handScale : 1,
                        onDragStart: handDragStart,
                        onDragUpdate: handDragUpdate,
                        onDragEnd: handDragEnd,
                        onDragCancel: handDragCancel,
                      ),
                    ),
                  ];

                  if (wide) {
                    // Большое окно (десктоп/Steam): поле растёт до ~80 % высоты
                    // окна, панель справа — тем же коэффициентом desktopScale.
                    final window = MediaQuery.sizeOf(context);
                    final scale = desktopScale(window);
                    final boardCap = wideBoardSide(window);
                    return Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              boardCap + (panelSpec.width + 20) * scale + 32,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: boardCap,
                                    maxHeight: boardCap,
                                  ),
                                  child: board,
                                ),
                              ),
                              SizedBox(width: 20 * scale),
                              SingleChildScrollView(
                                child: ScaledBox(
                                  width: panelSpec.width,
                                  scale: scale,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      topBar,
                                      const SizedBox(height: 10),
                                      Scoreboard(state: gs, theme: theme),
                                      if (timerOn) ...[
                                        const SizedBox(height: 10),
                                        timer,
                                      ],
                                      const SizedBox(height: 12),
                                      ...panel,
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              topBar,
                              const SizedBox(height: 10),
                              Scoreboard(state: gs, theme: theme),
                              if (timerOn) ...[
                                const SizedBox(height: 10),
                                timer,
                              ],
                              const SizedBox(height: 12),
                              board,
                              const SizedBox(height: 10),
                              ...panel,
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            // Фигура под указателем, пока её тащат из руки к доске.
            Positioned.fill(
              child: HandDragAvatar(
                position: handDragPosition,
                cells: gs.activeCells,
                owner: game.current,
                grab: handDragGrab,
              ),
            ),
            Positioned.fill(child: ConfettiOverlay(game: _confetti)),
            if (match.opponentLeft && !game.isOver)
              OpponentLeftBanner(
                theme: theme,
                timeoutMs: match.opponentTimeoutMs,
              ),
            if (game.isOver && game.result != null)
              OnlineGameOverOverlay(
                theme: theme,
                themeId: ref.watch(themeControllerProvider),
                result: game.result!,
                you: match.you,
                rematchYours: match.rematchYours,
                rematchTheirs: match.rematchTheirs,
                onToggleRematch: () => match.rematchYours
                    ? vm.cancelRematch()
                    : vm.requestRematch(),
                onMenu: () => context.go(_exitRoute),
                connectionError: match.connectionLost ? match.lastError : null,
              ),
            // Тосты о вновь разблокированных PvP-ачивках (поверх всего).
            ToastStack(
              toasts: _toasts,
              theme: theme,
              onDismiss: (id) =>
                  setState(() => _toasts.removeWhere((a) => a.id == id)),
            ),
            // Скрытый pilot — только в режиме разработчика.
            if (ref.watch(isDeveloperProvider))
              Positioned(
                left: 12,
                bottom: 12,
                child: PilotHud(
                  theme: theme,
                  running: _pilotTimer != null,
                  paused: _pilotPaused,
                  moves: _pilotMoves,
                  onStart: _startPilot,
                  onPause: _togglePilotPause,
                  onStop: _stopPilot,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Верхняя панель: меню, статус соперника/переподключения, сдаться.
class _TopBar extends StatelessWidget {
  final BlockDuelTheme theme;
  final VoidCallback onMenu;
  final VoidCallback? onResign;
  final bool reconnecting;

  /// Соединение потеряно окончательно (попытки reconnect прекращены).
  final bool connectionLost;

  const _TopBar({
    required this.theme,
    required this.onMenu,
    required this.onResign,
    required this.reconnecting,
    this.connectionLost = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _Chip(
          theme: theme,
          icon: Icons.arrow_back,
          label: tr('Меню'),
          onTap: onMenu,
        ),
        const Spacer(),
        // Индикатор и подпись — только пока соединение потеряно.
        if (reconnecting) ...[
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: theme.muted,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            tr('Переподключение…'),
            style: TextStyle(color: theme.muted, fontSize: 12),
          ),
        ],
        if (connectionLost) ...[
          Icon(Icons.cloud_off_outlined, color: theme.bad, size: 14),
          const SizedBox(width: 6),
          Text(
            tr('Нет связи'),
            key: const Key('online-connection-lost'),
            style: TextStyle(color: theme.bad, fontSize: 12),
          ),
        ],
        if (onResign != null) ...[
          const SizedBox(width: 8),
          _Chip(
            theme: theme,
            icon: Icons.flag_outlined,
            label: tr('Сдаться'),
            onTap: onResign!,
          ),
        ],
      ],
    );
  }
}

/// Контролы трансформации выбранной фигуры (поворот/снять выбор).
class _Controls extends StatelessWidget {
  final BlockDuelTheme theme;
  final bool myTurn;
  final bool canRotate;
  final bool hasSelection;
  final VoidCallback onRotate;
  final VoidCallback onDeselect;

  const _Controls({
    required this.theme,
    required this.myTurn,
    required this.canRotate,
    required this.hasSelection,
    required this.onRotate,
    required this.onDeselect,
  });

  @override
  Widget build(BuildContext context) {
    if (!myTurn) {
      return SizedBox(
        height: 38,
        child: Center(
          child: Text(
            tr('Ход соперника…'),
            style: TextStyle(color: theme.muted, fontSize: 13),
          ),
        ),
      );
    }
    if (!hasSelection) {
      return SizedBox(
        height: 38,
        child: Center(
          child: Text(
            tr('выбери фигуру, затем нажми на доску'),
            style: TextStyle(color: theme.muted, fontSize: 13),
          ),
        ),
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _Chip(
          theme: theme,
          icon: Icons.rotate_right,
          label: 'Повернуть',
          onTap: canRotate ? onRotate : null,
        ),
        const SizedBox(width: 10),
        _Chip(
          theme: theme,
          icon: Icons.close,
          label: 'Снять',
          onTap: onDeselect,
        ),
      ],
    );
  }
}

/// Маленькая кнопка-чип с необязательной иконкой.
class _Chip extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  const _Chip({
    required this.theme,
    required this.label,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? theme.ink : theme.muted;
    return Material(
      color: theme.panel,
      borderRadius: BorderRadius.circular(theme.btnRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(theme.btnRadius),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(theme.btnRadius),
            border: Border.all(color: theme.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
