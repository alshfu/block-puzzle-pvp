/// game_screen.dart — игровой экран (View, сборка партии).
///
/// За что отвечает файл:
///   Собирает игровой UI: скорборд, доску [BoardView], контролы трансформации,
///   руку [HandView] и оверлей конца партии. Чистый View по MVVM: создаёт
///   стабильный [MatchConfig] один раз (включая seed), читает состояние из
///   [gameProvider] (ViewModel) и шлёт ему команды; игровой логики не содержит.
///
/// Соответствие TS: `screens/GameScreen.tsx`. Blitz-таймер/force-place и
/// результат-оверлей с XP — Фазы 3–4.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:block_duel/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../achievements/achievement.dart';
import '../../achievements/achievements_controller.dart';
import '../../achievements/engine.dart';
import '../../achievements/stats_controller.dart';
import '../../audio/audio_service.dart';
import '../../audio/sfx.dart';
import '../../daily/daily.dart';
import '../../daily/daily_controller.dart';
import '../../feedback/rating_controller.dart';
import '../../game/game_notifier.dart';
import '../../game/game_state.dart';
import '../../game/match_config.dart';
import '../../game/saved_game.dart';
import '../../game/saved_game_store.dart';
import '../../pilot/developer.dart';
import '../../profile/profile_controller.dart';
import '../../profile/xp_formula.dart';
import '../../progression/season_pass_controller.dart';
import '../../quests/quest.dart';
import '../../quests/quests_controller.dart';
import '../../settings/settings.dart';
import '../../settings/settings_controller.dart';
import '../../shop/inventory_controller.dart';
import '../../shop/skins.dart';
import '../../shop/skins_controller.dart';
import '../decor/combo_flash.dart';
import '../decor/mascot.dart';
import '../decor/pause_overlay.dart';
import '../decor/toast_stack.dart';
import '../design_tokens.dart';
import '../game/confetti_overlay.dart';
import '../theme/theme_controller.dart';
import '../widgets/board_view.dart';
import '../widgets/game_glyph.dart';
import '../widgets/hand_view.dart';
import '../widgets/mini_piece.dart';
import '../widgets/pilot_hud.dart';
import '../widgets/powerups_panel.dart';
import '../widgets/scoreboard.dart';
import '../widgets/turn_timer.dart';

/// Порог ширины, с которого матч раскладывается «поле слева, обвязка справа»
/// (на узких — вертикально, с прокруткой).
const double _gameSideBySideWidth = 720;

/// Игровой экран для режима [modeRaw] (строка из маршрута).
class GameScreen extends ConsumerStatefulWidget {
  /// Код режима из маршрута (`bot`/`hotseat`/`botvbot`).
  final String modeRaw;

  /// Seed сохранённой партии для продолжения (resume) либо `null` — новая игра.
  final int? resumeSeed;

  /// Уровень бота (из SetupScreen); null — дефолт.
  final BotLevel? botLevel;

  /// Правила партии (из SetupScreen); null — [defaultConfig].
  final RuleConfig? cfg;

  /// Создаёт игровой экран.
  const GameScreen({
    super.key,
    required this.modeRaw,
    this.resumeSeed,
    this.botLevel,
    this.cfg,
  });

  @override
  ConsumerState<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends ConsumerState<GameScreen>
    with SingleTickerProviderStateMixin {
  /// Конфиг партии, созданный один раз (стабильный ключ провайдера).
  late final MatchConfig _config;

  /// Flame-салют конфетти (живёт всё время жизни экрана).
  final ConfettiGame _confetti = ConfettiGame();

  /// Активная вспышка комбо (null — ничего не показываем).
  _ComboFlashData? _comboFlash;

  /// Активный всплывающий «+N» (null — ничего не показываем).
  _ScorePopupData? _scorePopup;

  /// Контроллер экранной встряски (большие комбо/мульти-очистки).
  late final AnimationController _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );

  // ── Скрытый pilot (таймер у экрана; HUD — общий PilotHud) ──────────────────
  /// Таймер цикла пилота (null — выключен).
  Timer? _pilotTimer;

  /// На паузе ли пилот.
  bool _pilotPaused = false;

  /// Сколько ходов сделал пилот за сессию.
  int _pilotMoves = 0;

  /// Период хода пилота.
  static const Duration _pilotTick = Duration(milliseconds: 650);

  /// Запускает пилота: по таймеру сам играет, по концу партии перезапускает.
  void _startPilot() {
    if (_pilotTimer != null) return;
    setState(() {
      _pilotPaused = false;
      _pilotMoves = 0;
    });
    _pilotTimer = Timer.periodic(_pilotTick, (_) => _pilotStep());
  }

  /// Один тик пилота: ход за человека либо перезапуск завершённой партии.
  void _pilotStep() {
    if (_pilotPaused) return;
    final vm = ref.read(gameProvider(_config).notifier);
    final game = ref.read(gameProvider(_config));
    if (game.gameOver) {
      vm.newGame(); // непрерывный демо-цикл
      return;
    }
    if (_config.isBot(game.current)) return; // ждём ход бота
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
    _pilotTimer?.cancel();
    _shake.dispose();
    super.dispose();
  }

  /// Очередь тостов о вновь разблокированных ачивках.
  final List<AchievementDef> _toasts = [];

  // Итог последнего матча (для экрана результата).
  int _resultXp = 0;
  int _resultCoins = 0;
  int _resultStreak = 0;
  List<AchievementDef> _resultAchievements = const [];

  // Накопители статистики текущего матча (ходы игрока 0 — «ты»).
  int _matchClears = 0;
  int _matchMaxMulti = 0;
  int _matchBestCombo = 0;
  bool _matchPerfect = false;

  // Разбивка очков игрока 0 за матч (для экрана результата): база+placement /
  // бонусы (комбо+мульти+скорость) / perfect.
  int _matchBase = 0;
  int _matchBonus = 0;
  int _matchPerfectPts = 0;

  /// Активный power-up в режиме выбора клетки (палочка/бомба) или `null`.
  String? _activePowerup;

  /// Якорь курсора-клавиатуры на доске (web/desktop) или `null`, пока им не
  /// пользовались. Появляется при первом нажатии стрелки/выборе фигуры.
  ({int r, int c})? _kbCursor;

  /// Проигрывает звук клика по элементу UI.
  void _click() => ref.read(audioServiceProvider).play(Sfx.click);

  /// Нажатие по power-up в панели: мгновенные эффекты применяются сразу,
  /// палочка/бомба переводят доску в режим выбора клетки.
  void _handlePowerup(String id) {
    final inv = ref.read(inventoryControllerProvider.notifier);
    if (inv.count(id) <= 0) return;
    final vm = ref.read(gameProvider(_config).notifier);
    _click();
    switch (id) {
      case 'swap_hand':
        if (vm.powerSwapHand()) inv.consume(id);
        setState(() => _activePowerup = null);
      case 'auto_play':
        if (vm.powerAutoPlay()) inv.consume(id);
        setState(() => _activePowerup = null);
      case 'hint':
        if (vm.powerHint()) inv.consume(id);
        setState(() => _activePowerup = null);
      default:
        // stick_row / stick_col / bomb_3x3 — режим выбора клетки (toggle).
        setState(() => _activePowerup = _activePowerup == id ? null : id);
    }
  }

  /// Тап по доске: либо применяем активный power-up к клетке, либо ставим фигуру.
  void _onBoardTap(int r, int c) {
    final active = _activePowerup;
    if (active != null) {
      final vm = ref.read(gameProvider(_config).notifier);
      final used = switch (active) {
        'stick_row' => vm.powerClearRow(r),
        'stick_col' => vm.powerClearCol(c),
        'bomb_3x3' => vm.powerBomb(r, c),
        _ => false,
      };
      if (used) ref.read(inventoryControllerProvider.notifier).consume(active);
      setState(() => _activePowerup = null);
      return;
    }
    ref.read(gameProvider(_config).notifier).placeAt(r, c);
  }

  /// Грамотное управление с клавиатуры (web/desktop):
  ///   1/2/3 — выбрать фигуру руки, Tab — следующая фигура, R / ↑ — поворот,
  ///   стрелки ← ↓ → (и ↑ когда нечего вращать) — двигать курсор по доске,
  ///   Enter / Space — поставить под курсором, Esc — снять выбор/power-up.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey;
    final vm = ref.read(gameProvider(_config).notifier);
    final state = ref.read(gameProvider(_config));
    // На паузе доска заморожена: клавиши не обрабатываем (иначе фигуру можно
    // выбрать/повернуть/поставить под оверлеем); фокус остаётся кнопкам паузы.
    if (state.paused) return KeyEventResult.ignored;
    final hand = state.currentPlayer.hand;
    final canControl = !state.gameOver && !_config.isBot(state.current);

    // Выбор фигуры по номеру (1..3) и Numpad.
    int? digit;
    if (k == LogicalKeyboardKey.digit1 || k == LogicalKeyboardKey.numpad1) {
      digit = 0;
    } else if (k == LogicalKeyboardKey.digit2 ||
        k == LogicalKeyboardKey.numpad2) {
      digit = 1;
    } else if (k == LogicalKeyboardKey.digit3 ||
        k == LogicalKeyboardKey.numpad3) {
      digit = 2;
    }
    if (digit != null) {
      if (canControl && digit < hand.length) {
        vm.selectPiece(hand[digit].id);
        setState(() => _kbCursor ??= (r: 4, c: 4));
      }
      return KeyEventResult.handled;
    }

    // Tab — циклический выбор следующей фигуры руки.
    if (k == LogicalKeyboardKey.tab) {
      if (canControl && hand.isNotEmpty) {
        final cur = state.selectedPieceId;
        final idx = hand.indexWhere((p) => p.id == cur);
        final next = hand[(idx + 1) % hand.length];
        vm.selectPiece(next.id);
        setState(() => _kbCursor ??= (r: 4, c: 4));
      }
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.keyR) {
      vm.rotateSelected();
      return KeyEventResult.handled;
    }

    // Стрелки — движение курсора (если есть выбранная фигура).
    final dir = switch (k) {
      LogicalKeyboardKey.arrowLeft => (dr: 0, dc: -1),
      LogicalKeyboardKey.arrowRight => (dr: 0, dc: 1),
      LogicalKeyboardKey.arrowDown => (dr: 1, dc: 0),
      LogicalKeyboardKey.arrowUp => (dr: -1, dc: 0),
      _ => null,
    };
    if (dir != null) {
      // ↑ без курсора и с выбранной фигурой — поворот (привычно по TS).
      if (k == LogicalKeyboardKey.arrowUp &&
          _kbCursor == null &&
          state.selectedPiece != null) {
        vm.rotateSelected();
        return KeyEventResult.handled;
      }
      if (canControl && state.selectedPiece != null) {
        final cur = _kbCursor ?? (r: 4, c: 4);
        setState(() {
          _kbCursor = (
            r: (cur.r + dir.dr).clamp(0, 8),
            c: (cur.c + dir.dc).clamp(0, 8),
          );
        });
      }
      return KeyEventResult.handled;
    }

    // Enter / Space — поставить под курсором.
    if (k == LogicalKeyboardKey.enter ||
        k == LogicalKeyboardKey.numpadEnter ||
        k == LogicalKeyboardKey.space) {
      final cur = _kbCursor;
      if (canControl && cur != null && state.selectedPiece != null) {
        _onBoardTap(cur.r, cur.c);
      }
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.escape) {
      if (_activePowerup != null) {
        setState(() => _activePowerup = null);
      } else {
        vm.deselect();
        setState(() => _kbCursor = null);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Горизонтальное смещение встряски для фазы [t] (0..1): затухающая синусоида.
  double _shakeDx(double t) => math.sin(t * math.pi * 6) * (1 - t) * 9;

  /// Тактильная отдача по режиму [mode]; [clear] — была ли очистка (сильнее).
  /// На web/десктопе без вибромотора — no-op.
  void _vibrate(VibrationMode mode, bool clear) {
    switch (mode) {
      case VibrationMode.off:
        return;
      case VibrationMode.light:
        HapticFeedback.lightImpact();
      case VibrationMode.strong:
        clear ? HapticFeedback.heavyImpact() : HapticFeedback.mediumImpact();
    }
  }

  @override
  void initState() {
    super.initState();
    final mode = MatchConfig.modeFromString(widget.modeRaw);
    if (widget.resumeSeed != null) {
      // Продолжение: тот же seed + флаг resume (ViewModel восстановит снимок).
      // Правила и уровень бота берём из сохранёнки: иначе партия без таймера
      // (или с другими правилами) после возврата шла бы по `defaultConfig`,
      // то есть «на время».
      _config = resumeMatchConfig(
        mode: mode,
        seed: widget.resumeSeed!,
        saved: ref.read(savedGameStoreProvider).load(),
      );
    } else {
      // Новая игра: seed берётся во View (ядро остаётся детерминированным).
      // Уровень бота и правила приходят из SetupScreen (или дефолт).
      final seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
      _config = MatchConfig(
        mode: mode,
        seed: seed,
        botLevel: widget.botLevel ?? BotLevel.medium,
        cfg: widget.cfg ?? defaultConfig,
      );
    }
  }

  /// Граница «danger-зоны» таймера (с) — ниже неё тикает звук.
  static const double _dangerThreshold = 3.0;

  /// Играет звук хода по диффу состояния: постановка/очистка/perfect — на новом
  /// ходу ([moveSeq] вырос); тик — при входе остатка таймера в danger-зону.
  void _playMoveSfx(GameState? prev, GameState next) {
    final audio = ref.read(audioServiceProvider);
    if (prev != null && next.moveSeq > prev.moveSeq) {
      if (next.lastPerfect) {
        audio.play(Sfx.perfect);
      } else if (next.lastClearCount > 0) {
        audio.playClear(next.lastClearCount);
      } else {
        audio.play(Sfx.place);
      }
    }
    // Тик таймера: только на ходу человека, при пересечении порога вниз.
    if (prev != null &&
        !next.gameOver &&
        !_config.isBot(next.current) &&
        next.turnLimit.isFinite) {
      final crossedDown =
          prev.turnRemaining > _dangerThreshold &&
          next.turnRemaining <= _dangerThreshold;
      if (crossedDown) audio.play(Sfx.tick);
    }
  }

  /// Запускает эффекты на новом ходу: вибрация, салют конфетти на perfect и
  /// вспышку комбо при пересечении вех (3/5/10) ходившим человеком. Анимации
  /// гасятся при reduceMotion / выключенных тогглах. [prev]/[next] — до/после.
  void _playMoveEffects(GameState? prev, GameState next) {
    if (prev == null || next.moveSeq <= prev.moveSeq) return;
    final settings = ref.read(settingsControllerProvider);

    // Вибрация (тач-устройства; на web no-op) — независимо от reduceMotion.
    _vibrate(settings.vibration, next.lastClearCount > 0 || next.lastPerfect);

    if (settings.reduceMotion) return;
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;

    if (next.lastPerfect && settings.confettiEnabled) {
      _confetti.burst([tokens.p0, tokens.p1, tokens.good]);
    }

    // Всплывающие очки «+N» на очистках (ТЗ §8.2).
    final mover = prev.current;
    final gained = next.players[mover].score - prev.players[mover].score;
    if (gained > 0) {
      setState(() {
        _scorePopup = _ScorePopupData(key: next.moveSeq, gained: gained);
      });
    }

    // Экранная встряска на больших комбо/мульти-очистках (ТЗ §8.2).
    final newC = next.players[mover].combo;
    if (next.lastClearCount >= 4 || newC >= 5) _shake.forward(from: 0);

    // Веха комбо: ходивший игрок — prev.current; его combo выросло после хода.
    if (_config.isBot(mover)) return;
    final oldC = prev.players[mover].combo;
    var level = 0;
    if (oldC < 3 && newC >= 3) level = 1;
    if (oldC < 5 && newC >= 5) level = 2;
    if (oldC < 10 && newC >= 10) level = 3;
    if (level == 0) return;

    final themeId = ref.read(themeControllerProvider);
    setState(() {
      _comboFlash = _ComboFlashData(
        key: next.moveSeq,
        level: level,
        combo: newC,
        message: pickComboMessage(themeId, level),
      );
    });
  }

  /// Накапливает статистику матча по ходам игрока 0 («ты»); сбрасывает на новой
  /// партии (когда [moveSeq] обнулился).
  void _accumulateMatch(GameState? prev, GameState next) {
    if (prev != null && next.moveSeq < prev.moveSeq) {
      _matchClears = 0;
      _matchMaxMulti = 0;
      _matchBestCombo = 0;
      _matchPerfect = false;
      _matchBase = 0;
      _matchBonus = 0;
      _matchPerfectPts = 0;
    }
    if (prev == null || next.moveSeq <= prev.moveSeq) return;
    if (prev.current != 0) return; // считаем только свои ходы
    _matchClears += next.lastClearCount;
    if (next.lastClearCount > _matchMaxMulti) {
      _matchMaxMulti = next.lastClearCount;
    }
    final combo = next.players[0].combo;
    if (combo > _matchBestCombo) _matchBestCombo = combo;
    if (next.lastPerfect) _matchPerfect = true;
    // Разбивка очков последнего хода (для экрана результата).
    _matchBase += next.lastBaseGain;
    _matchBonus += next.lastBonusGain;
    _matchPerfectPts += next.lastPerfectGain;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    // Начисляем награды игроку 0 (человеку) при завершении партии — кроме
    // зрительского bot×bot. Срабатывает один раз на переходе в gameOver.
    ref.listen(gameProvider(_config), (prev, next) {
      _playMoveSfx(prev, next);
      _playMoveEffects(prev, next);
      _accumulateMatch(prev, next);
      final justEnded = (prev == null || !prev.gameOver) && next.gameOver;
      if (justEnded && _config.mode != MatchMode.botvbot) {
        final won = next.winner == 0;
        final draw = next.winner == null;
        final winner = draw ? -1 : (won ? 0 : 1);
        // Сначала статистика (обновляет серию побед) — она нужна для XP-бонуса.
        final stats = ref
            .read(statsControllerProvider.notifier)
            .recordOffline(
              winner: winner,
              matchClears: _matchClears,
              maxMulti: _matchMaxMulti,
              bestScore: next.players[0].score,
            );
        final xpBefore = ref.read(profileControllerProvider).xp;
        // Множитель сложности: по уровню бота (vs Bot) либо нейтральный.
        final diffMult = _config.mode == MatchMode.bot
            ? diffMultForBot(_config.botLevel)
            : 1.0;
        final coins = ref
            .read(profileControllerProvider.notifier)
            .recordResult(
              won: won,
              draw: draw,
              diffMult: diffMult,
              winStreak: stats.currentWinStreak,
            );
        final fresh = ref
            .read(achievementsControllerProvider.notifier)
            .recordMatch(
              MatchContext(
                winner: winner,
                hadPerfectClear: _matchPerfect,
                maxMultiClear: _matchMaxMulti,
                bestCombo: _matchBestCombo,
                mode: _config.mode.name,
                botLevel: _config.mode == MatchMode.bot
                    ? _config.botLevel.name
                    : null,
                statsAfter: stats,
                winStreak: stats.currentWinStreak,
              ),
            );
        // Кристаллы за очки (1 за 150) — премиум-валюта для power-ups.
        ref
            .read(profileControllerProvider.notifier)
            .earnCrystalsFromScore(next.players[0].score);
        // Прирост XP за матч (награды + XP ачивок) — для экрана результата.
        final gainedXp = ref.read(profileControllerProvider).xp - xpBefore;
        // Сезонный пропуск (§ 10.4): прогресс по тому же XP.
        ref.read(seasonPassControllerProvider.notifier).addXp(gainedXp);
        // Счётчик матчей для запроса оценки (§ 11.5).
        ref.read(ratingControllerProvider.notifier).recordMatch();
        setState(() {
          if (fresh.isNotEmpty) _toasts.addAll(fresh);
          _resultXp = gainedXp;
          _resultCoins = coins;
          _resultAchievements = fresh;
          _resultStreak = won && !draw ? stats.currentWinStreak : 0;
        });
        ref
            .read(dailyControllerProvider.notifier)
            .recordGame(DailyGameEvent(won: won && !draw, coinsEarned: coins));
        // Недельные/сезонные квесты (ROADMAP § 8.4).
        ref
            .read(questsControllerProvider.notifier)
            .recordEvent(
              QuestEvent(
                won: won && !draw,
                perfect: _matchPerfect,
                vsHardBot:
                    _config.mode == MatchMode.bot &&
                    _config.botLevel == BotLevel.hard,
                clears: _matchClears,
                winStreak: won && !draw ? stats.currentWinStreak : 0,
              ),
            );
      }
      if (justEnded) {
        final audio = ref.read(audioServiceProvider);
        audio.play(
          next.winner == null
              ? Sfx.draw
              : (next.winner == 0 ? Sfx.win : Sfx.lose),
        );
      }
    });
    final state = ref.watch(gameProvider(_config));
    final vm = ref.read(gameProvider(_config).notifier);
    final humanTurn = !state.gameOver && !_config.isBot(state.current);
    final canRotate =
        state.selectedPiece != null &&
        (_config.cfg.rotationEnabled || _config.cfg.flipEnabled);

    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: theme.bg,
        body: Stack(
          children: [
            // Контент с экранной встряской на больших комбо.
            AnimatedBuilder(
              animation: _shake,
              builder: (context, child) => Transform.translate(
                offset: Offset(_shakeDx(_shake.value), 0),
                child: child,
              ),
              child: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Широкий экран: поле слева, обвязка панелью справа.
                    final wide = constraints.maxWidth >= _gameSideBySideWidth;
                    // Место под таймер держим всю партию с включённым блицем:
                    // на ходу бота он скрыт, но высоту сохраняет — доска не
                    // прыгает по вертикали при смене хода.
                    final timerOn =
                        state.turnLimit.isFinite && state.turnLimit > 0;
                    final timer = Visibility(
                      visible: humanTurn,
                      maintainSize: true,
                      maintainAnimation: true,
                      maintainState: true,
                      child: TurnTimer(state: state, theme: theme),
                    );
                    final board = BoardView(
                      state: state,
                      theme: theme,
                      onPlace: _onBoardTap,
                      showGhost: ref
                          .watch(settingsControllerProvider)
                          .ghostEnabled,
                      // Доступность (§ 10.3): нейтральные клетки — игнор скинов.
                      skin:
                          ref.watch(
                            settingsControllerProvider.select(
                              (s) => s.accessibilityNeutralSkins,
                            ),
                          )
                          ? SkinStyle.plain
                          : skinStyleOf(
                              ref.watch(skinsControllerProvider).equipped,
                            ),
                      // Призрак под курсором-клавиатуры — только когда фигура
                      // выбрана (иначе ставить нечего).
                      keyboardCursor: state.selectedPiece != null
                          ? _kbCursor
                          : null,
                    );
                    final topBar = _TopBar(
                      theme: theme,
                      onNewGame: vm.newGame,
                      onPause: () {
                        _click();
                        vm.setPaused(true);
                      },
                    );
                    final scoreboard = Scoreboard(
                      state: state,
                      theme: theme,
                      solo: _config.isSolo,
                    );
                    // Обвязка под/рядом с доской (управление, power-ups, рука).
                    final panel = <Widget>[
                      _Controls(
                        theme: theme,
                        humanTurn: humanTurn,
                        canRotate: canRotate,
                        hasSelection: state.selectedPiece != null,
                        onRotate: vm.rotateSelected,
                        onDeselect: vm.deselect,
                      ),
                      if (_config.mode != MatchMode.botvbot) ...[
                        const SizedBox(height: 8),
                        PowerupsPanel(
                          theme: theme,
                          inventory: ref.watch(inventoryControllerProvider),
                          active: _activePowerup,
                          enabled: humanTurn,
                          onTap: _handlePowerup,
                        ),
                      ],
                      const SizedBox(height: 8),
                      if (state.nextPieces.length > state.current)
                        _NextPreview(
                          theme: theme,
                          type: state.nextPieces[state.current],
                          owner: state.current,
                        ),
                      const SizedBox(height: 6),
                      HandView(
                        hand: state.currentPlayer.hand,
                        selectedId: state.selectedPieceId,
                        selectedCells: state.activeCells,
                        interactive: humanTurn,
                        owner: state.current,
                        theme: theme,
                        onSelect: vm.selectPiece,
                        onRotate: vm.rotateSelected,
                      ),
                    ];

                    if (wide) {
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 940),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 520,
                                      maxHeight: 520,
                                    ),
                                    child: board,
                                  ),
                                ),
                                const SizedBox(width: 20),
                                SizedBox(
                                  width: 330,
                                  child: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        topBar,
                                        const SizedBox(height: 10),
                                        scoreboard,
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

                    // Узкий экран — прежняя вертикальная раскладка (без изменений).
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        // Прокрутка, если окно ниже контента (десктоп-ресайз/
                        // короткий экран): иначе RenderFlex overflow по высоте.
                        child: SingleChildScrollView(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                topBar,
                                const SizedBox(height: 10),
                                scoreboard,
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
            ),
            // Салют конфетти (perfect clear) — поверх поля, под оверлеями.
            Positioned.fill(child: ConfettiOverlay(game: _confetti)),
            // Всплывающие очки «+N».
            if (_scorePopup != null)
              _ScorePopup(
                key: ValueKey(_scorePopup!.key),
                gained: _scorePopup!.gained,
                theme: theme,
                onDone: () => setState(() => _scorePopup = null),
              ),
            // Вспышка комбо-вехи.
            if (_comboFlash != null)
              ComboFlash(
                key: ValueKey(_comboFlash!.key),
                themeId: ref.watch(themeControllerProvider),
                level: _comboFlash!.level,
                combo: _comboFlash!.combo,
                message: _comboFlash!.message,
                onComplete: () => setState(() => _comboFlash = null),
              ),
            // Оверлей паузы (таймеры остановлены в ViewModel).
            if (state.paused && !state.gameOver)
              PauseOverlay(
                theme: theme,
                onResume: () {
                  _click();
                  vm.setPaused(false);
                },
                onRestart: () {
                  _click();
                  vm.setPaused(false);
                  vm.newGame();
                },
                onExit: () {
                  _click();
                  context.go('/');
                },
              ),
            if (state.gameOver)
              _GameOverOverlay(
                theme: theme,
                themeId: ref.watch(themeControllerProvider),
                winnerName: state.winner == null
                    ? null
                    : state.players[state.winner!].name,
                scores: [state.players[0].score, state.players[1].score],
                gainedXp: _resultXp,
                gainedCoins: _resultCoins,
                achievements: _resultAchievements,
                winStreak: _resultStreak,
                solo: _config.isSolo,
                baseGain: _matchBase,
                bonusGain: _matchBonus,
                perfectGain: _matchPerfectPts,
                onNewGame: () {
                  _click();
                  vm.newGame();
                },
                onMenu: () {
                  _click();
                  context.go('/');
                },
              ),
            // Тосты о вновь разблокированных ачивках (поверх всего).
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

/// Превью «дальше»: следующая фигура текущего игрока (ТЗ §8.1).
class _NextPreview extends StatelessWidget {
  final BlockDuelTheme theme;
  final PieceType type;
  final int owner;

  const _NextPreview({
    required this.theme,
    required this.type,
    required this.owner,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          'Дальше',
          style: TextStyle(
            color: theme.muted,
            fontSize: 11,
            fontFamily: theme.fontMono,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: theme.panel,
            borderRadius: BorderRadius.circular(theme.btnRadius),
            border: Border.all(color: theme.line),
          ),
          // Фиксированная высота (2 клетки — самая высокая базовая фигура):
          // иначе плоская I делает блок на 10 px ниже и доска «прыгает»
          // при смене хода.
          child: SizedBox(
            height: 20,
            child: Center(
              widthFactor: 1,
              child: MiniPiece(
                cells: baseShapes[type]!,
                owner: owner,
                cellSize: 10,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Данные активного всплывающего «+N» ([key] перезапускает анимацию).
class _ScorePopupData {
  final int key;
  final int gained;
  const _ScorePopupData({required this.key, required this.gained});
}

/// Всплывающие очки «+N»: всплывает вверх и гаснет (~0.9с), затем [onDone].
class _ScorePopup extends StatefulWidget {
  final int gained;
  final BlockDuelTheme theme;
  final VoidCallback onDone;

  const _ScorePopup({
    super.key,
    required this.gained,
    required this.theme,
    required this.onDone,
  });

  @override
  State<_ScorePopup> createState() => _ScorePopupState();
}

class _ScorePopupState extends State<_ScorePopup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onDone();
    });
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SafeArea(
        child: Align(
          alignment: const Alignment(0, -0.45),
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              final opacity = (t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8).clamp(
                0.0,
                1.0,
              );
              return Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, -40 * t),
                  child: Text(
                    '+${widget.gained}',
                    style: TextStyle(
                      color: widget.theme.p0,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      fontFamily: widget.theme.fontMono,
                      shadows: [
                        Shadow(
                          color: widget.theme.p0.withValues(alpha: 0.5),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Данные активной вспышки комбо ([key] перезапускает анимацию на новой вехе).
class _ComboFlashData {
  final int key;
  final int level;
  final int combo;
  final String message;

  const _ComboFlashData({
    required this.key,
    required this.level,
    required this.combo,
    required this.message,
  });
}

/// Верхняя панель игрового экрана: назад + новая игра.
class _TopBar extends StatelessWidget {
  final BlockDuelTheme theme;
  final VoidCallback onNewGame;
  final VoidCallback onPause;

  const _TopBar({
    required this.theme,
    required this.onNewGame,
    required this.onPause,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _IconButton(
          theme: theme,
          icon: Icons.arrow_back,
          label: 'Меню',
          onTap: () => context.go('/'),
        ),
        const Spacer(),
        _IconButton(
          theme: theme,
          icon: Icons.pause,
          label: 'Пауза',
          onTap: onPause,
        ),
        const SizedBox(width: 8),
        _IconButton(
          theme: theme,
          icon: Icons.refresh,
          label: 'Новая',
          onTap: onNewGame,
        ),
      ],
    );
  }
}

/// Контролы трансформации выбранной фигуры.
class _Controls extends StatelessWidget {
  final BlockDuelTheme theme;
  final bool humanTurn;
  final bool canRotate;
  final bool hasSelection;
  final VoidCallback onRotate;
  final VoidCallback onDeselect;

  const _Controls({
    required this.theme,
    required this.humanTurn,
    required this.canRotate,
    required this.hasSelection,
    required this.onRotate,
    required this.onDeselect,
  });

  @override
  Widget build(BuildContext context) {
    if (!humanTurn) {
      return SizedBox(
        height: 38,
        child: Center(
          child: Text(
            'Ход бота…',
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
            'выбери фигуру, затем тапни по доске',
            style: TextStyle(color: theme.muted, fontSize: 13),
          ),
        ),
      );
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _IconButton(
          theme: theme,
          icon: Icons.rotate_right,
          label: 'Повернуть',
          onTap: canRotate ? onRotate : null,
        ),
        const SizedBox(width: 10),
        _IconButton(
          theme: theme,
          icon: Icons.close,
          label: 'Снять',
          onTap: onDeselect,
        ),
      ],
    );
  }
}

/// Небольшая кнопка-панель с текстом.
class _IconButton extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;

  const _IconButton({
    required this.theme,
    required this.label,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: theme.panel,
      borderRadius: BorderRadius.circular(theme.btnRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(theme.btnRadius),
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? 0.5 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(theme.btnRadius),
              border: Border.all(color: theme.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: theme.ink),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Разбивка очков игрока за матч: база / бонусы (комбо+мульти+скорость) /
/// perfect / итого. Показывается на экране результата (паритет с TS).
class _ScoreBreakdownBlock extends StatelessWidget {
  final BlockDuelTheme theme;
  final int base;
  final int bonus;
  final int perfect;

  const _ScoreBreakdownBlock({
    required this.theme,
    required this.base,
    required this.bonus,
    required this.perfect,
  });

  @override
  Widget build(BuildContext context) {
    final total = base + bonus + perfect;
    Widget row(String label, int value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: strong ? theme.ink : theme.muted,
                fontSize: 12,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Text(
            '$value',
            style: TextStyle(
              color: strong ? theme.ink : theme.muted,
              fontSize: 12,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
              fontFamily: theme.fontMono,
            ),
          ),
        ],
      ),
    );

    return Container(
      width: 220,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: theme.panel2,
        borderRadius: BorderRadius.circular(theme.btnRadius),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        children: [
          row('База', base),
          row('Бонусы (комбо/мульти/скорость)', bonus),
          if (perfect > 0) row('Perfect', perfect),
          Divider(color: theme.line, height: 12),
          row('Итого (ты)', total, strong: true),
        ],
      ),
    );
  }
}

/// Оверлей конца партии: результат + кнопки.
class _GameOverOverlay extends StatelessWidget {
  final BlockDuelTheme theme;
  final ThemeId themeId;
  final String? winnerName;
  final List<int> scores;
  final int gainedXp;
  final int gainedCoins;
  final List<AchievementDef> achievements;
  final int winStreak;
  final bool solo;
  // Разбивка очков игрока 0 за матч (база+placement / бонусы / perfect).
  final int baseGain;
  final int bonusGain;
  final int perfectGain;
  final VoidCallback onNewGame;
  final VoidCallback onMenu;

  const _GameOverOverlay({
    required this.theme,
    required this.themeId,
    required this.winnerName,
    required this.scores,
    required this.gainedXp,
    required this.gainedCoins,
    required this.achievements,
    required this.onNewGame,
    required this.onMenu,
    this.winStreak = 0,
    this.solo = false,
    this.baseGain = 0,
    this.bonusGain = 0,
    this.perfectGain = 0,
  });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.6),
      // Карточка не шире 380 и прокручивается, если не влезает по высоте
      // (короткое окно / длинный список новых ачивок).
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: _card(),
            ),
          ),
        ),
      ),
    );
  }

  /// Карточка результата: маскот, итог, разбивка, награды, ачивки, кнопки.
  Widget _card() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 32,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Mascot(themeId: themeId, size: 96),
          const SizedBox(height: 8),
          Text(
            solo
                ? 'Игра окончена'
                : (winnerName == null ? 'Ничья' : 'Победил $winnerName'),
            style: TextStyle(
              color: theme.ink,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              fontFamily: theme.fontDisplay,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            solo ? 'счёт ${scores[0]}' : 'счёт ${scores[0]} : ${scores[1]}',
            style: TextStyle(
              color: theme.muted,
              fontSize: 15,
              fontFamily: theme.fontMono,
            ),
          ),
          // Разбивка очков игрока 0 за матч (база / бонусы / perfect).
          if (baseGain + bonusGain + perfectGain > 0) ...[
            const SizedBox(height: 10),
            _ScoreBreakdownBlock(
              theme: theme,
              base: baseGain,
              bonus: bonusGain,
              perfect: perfectGain,
            ),
          ],
          const SizedBox(height: 10),
          // Награды за матч (ТЗ §8.1): XP + монеты.
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '+$gainedXp XP',
                style: TextStyle(
                  color: theme.good,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFamily: theme.fontMono,
                ),
              ),
              const SizedBox(width: 14),
              Icon(Icons.monetization_on_outlined, size: 16, color: theme.good),
              const SizedBox(width: 4),
              Text(
                '+$gainedCoins',
                style: TextStyle(
                  color: theme.good,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  fontFamily: theme.fontMono,
                ),
              ),
            ],
          ),
          // Баннер серии побед (от 2 подряд).
          if (winStreak >= 2) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: theme.p0.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(theme.btnRadius),
                border: Border.all(color: theme.p0),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.local_fire_department, size: 16, color: theme.p0),
                  const SizedBox(width: 6),
                  Text(
                    'Серия побед ×$winStreak',
                    style: TextStyle(
                      color: theme.p0,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
          // Разблокированные за матч ачивки.
          if (achievements.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Новые ачивки',
              style: TextStyle(color: theme.muted, fontSize: 11),
            ),
            const SizedBox(height: 4),
            for (final a in achievements)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GameGlyph(a.icon, size: 15, color: theme.p0),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        a.title,
                        style: TextStyle(color: theme.ink, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 20),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _IconButton(
                theme: theme,
                icon: Icons.arrow_back,
                label: 'Меню',
                onTap: onMenu,
              ),
              const SizedBox(width: 12),
              _IconButton(
                theme: theme,
                icon: Icons.refresh,
                label: 'Реванш',
                onTap: onNewGame,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
