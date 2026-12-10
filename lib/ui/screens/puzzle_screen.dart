/// puzzle_screen.dart — экран режима «Силуэты» (View): кампания + прохождение.
///
/// За что отвечает файл:
///   Две фазы в одном экране: ВЫБОР уровня кампании (главы, общий прогресс,
///   карточки с миниатюрой силуэта, звёздами и лучшим результатом, замки) и
///   ПРОХОЖДЕНИЕ выбранного уровня (поле-силуэт, рука фигур, управление:
///   поворот/отмена/рестарт/подсказка, полное управление с клавиатуры,
///   таймер speedrun, оверлей победы). На решении начисляет монеты за ПЕРВОЕ
///   прохождение и пишет рекорд счёта/времени (репозиторий `PuzzleStore`).
///   Игровой логики нет: постановки/подсказка — в [PuzzleNotifier], а
///   разблокировка и прогресс — в `PuzzleStore.progress()` (pure-расчёт
///   `puzzle_progress.dart`); экран только рисует готовые данные.
///
/// Управление (web/desktop), согласовано с экраном 9×9:
///   1–9 — выбрать фигуру, Tab — следующая фигура, R / ↑ (пока курсора нет) —
///   поворот, стрелки — двигать курсор по полю, Enter / Space — поставить под
///   курсором, U / Backspace — отмена, H — подсказка, Esc — снять выбор/назад.
///
/// Ключевые части: [PuzzleScreen] (состояние экрана: фаза, таймер, курсор),
///   `_ChapterSection`/`_PuzzleCard` (выбор), `_SidePanel`/`_HintBanner`
///   (прохождение), `_WinOverlay`.
///
/// Соответствие ROADMAP: § 9.1/§ 9.4 (режим, прогрессия, рекорды).
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../audio/audio_service.dart';
import '../../audio/sfx.dart';
import '../../l10n/tr.dart';
import '../../modes/puzzle/puzzle_core.dart';
import '../../modes/puzzle/puzzle_notifier.dart';
import '../../modes/puzzle/puzzle_pieces.dart';
import '../../modes/puzzle/puzzle_progress.dart';
import '../../modes/puzzle/puzzle_state.dart';
import '../../modes/puzzle/puzzle_store.dart';
import '../../profile/profile_controller.dart';
import '../../settings/settings_controller.dart';
import '../decor/theme_backdrop.dart';
import '../design_tokens.dart';
import '../widgets/icon_title.dart';
import '../widgets/puzzle_board_view.dart';
import '../widgets/scaled_box.dart';

/// Порог ширины для раскладки «поле слева + рука справа».
const double _puzzleSideBySideWidth = 720;

/// Максимальная ширина списка уровней (на десктопе — 8 карточек в ряд).
const double _pickerMaxWidth = 980;

/// Минимальная ширина карточки уровня; от неё считается число колонок.
const double _cardMinWidth = 104;

/// Экран режима «Силуэты».
class PuzzleScreen extends ConsumerStatefulWidget {
  /// Создаёт экран.
  const PuzzleScreen({super.key});

  @override
  ConsumerState<PuzzleScreen> createState() => _PuzzleScreenState();
}

class _PuzzleScreenState extends ConsumerState<PuzzleScreen>
    with SingleTickerProviderStateMixin {
  /// Идёт ли прохождение (иначе — список выбора).
  bool _playing = false;

  /// Тикер таймера speedrun.
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  double _accum = 0;

  /// Прошло секунд на текущем уровне.
  int _elapsed = 0;

  /// Учтено ли завершение текущего уровня (награды/рекорд — один раз).
  bool _solveHandled = false;

  /// Якорь курсора-клавиатуры на поле или `null`, пока клавиатурой не
  /// пользовались (появляется при выборе фигуры с клавиатуры/стрелке).
  ({int r, int c})? _kbCursor;

  /// Узел фокуса для клавиатуры.
  final FocusNode _focus = FocusNode();

  /// Прокрутка списка уровней. Список снимается с экрана на время прохождения,
  /// поэтому позицию запоминаем сами — иначе после уровня из 8-й главы игрок
  /// возвращался бы в начало списка.
  ScrollController _pickerScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _focus.dispose();
    _pickerScroll.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    if (dt <= 0) return;
    final st = ref.read(puzzleProvider);
    if (st.solved) return;
    _accum += dt;
    if (_accum >= 1.0) {
      _accum -= 1.0;
      setState(() => _elapsed += 1);
    }
  }

  /// Запускает прохождение уровня [def].
  void _start(PuzzleDef def) {
    if (_pickerScroll.hasClients) {
      final offset = _pickerScroll.offset;
      _pickerScroll.dispose();
      _pickerScroll = ScrollController(initialScrollOffset: offset);
    }
    ref.read(puzzleProvider.notifier).loadPuzzle(def);
    setState(() {
      _playing = true;
      _elapsed = 0;
      _accum = 0;
      _solveHandled = false;
      _kbCursor = null;
    });
    _last = Duration.zero;
    _ticker
      ..stop()
      ..start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  /// Перезапуск текущего уровня.
  void _restart() {
    ref.read(puzzleProvider.notifier).restart();
    setState(() {
      _elapsed = 0;
      _accum = 0;
      _solveHandled = false;
    });
    _last = Duration.zero;
    _ticker
      ..stop()
      ..start();
  }

  /// Возврат к списку.
  void _toList() {
    _ticker.stop();
    setState(() => _playing = false);
  }

  /// Центр поля текущего уровня — стартовая позиция курсора-клавиатуры.
  ({int r, int c}) _centerCursor(PuzzleState st) =>
      (r: st.def.height ~/ 2, c: st.def.width ~/ 2);

  /// Клавиатура (web/desktop) — те же клавиши, что на экране 9×9.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final vm = ref.read(puzzleProvider.notifier);
    final st = ref.read(puzzleProvider);
    final k = event.logicalKey;

    // 1..9 (и Numpad) — выбор фигуры руки по номеру.
    final idx = _digitIndex[k];
    if (idx != null) {
      if (!st.solved && idx < st.hand.length) {
        vm.selectPiece(st.hand[idx].instanceId);
        setState(() => _kbCursor ??= _centerCursor(st));
      }
      return KeyEventResult.handled;
    }

    // Tab — следующая фигура руки по кругу (рука бывает длиннее девяти).
    if (k == LogicalKeyboardKey.tab) {
      if (!st.solved && st.hand.isNotEmpty) {
        vm.selectNext();
        setState(() => _kbCursor ??= _centerCursor(st));
      }
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.keyR) {
      vm.rotate();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyU || k == LogicalKeyboardKey.backspace) {
      vm.undo();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.keyH) {
      vm.hint();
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
      // ↑ без курсора и с выбранной фигурой — поворот (как на экране 9×9).
      if (k == LogicalKeyboardKey.arrowUp &&
          _kbCursor == null &&
          st.selectedPiece != null) {
        vm.rotate();
        return KeyEventResult.handled;
      }
      if (!st.solved && st.selectedPiece != null) {
        final cur = _kbCursor ?? _centerCursor(st);
        setState(() {
          _kbCursor = (
            r: (cur.r + dir.dr).clamp(0, st.def.height - 1),
            c: (cur.c + dir.dc).clamp(0, st.def.width - 1),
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
      if (!st.solved && cur != null && st.selectedPiece != null) {
        vm.placeAt(cur.r, cur.c);
      }
      return KeyEventResult.handled;
    }

    if (k == LogicalKeyboardKey.escape) {
      if (st.selectedInstanceId != null) {
        vm.deselect();
        setState(() => _kbCursor = null);
      } else {
        _toList();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Реакция на решение: рекорд/монеты/звук — один раз.
  void _onState(PuzzleState? prev, PuzzleState next) {
    if (next.solved && !_solveHandled) {
      _solveHandled = true;
      _ticker.stop();
      final store = ref.read(puzzleStoreProvider);
      final first = store.recordSolved(next.def.id, next.score, _elapsed);
      ref.read(audioServiceProvider).play(Sfx.win);
      if (first) {
        ref
            .read(profileControllerProvider.notifier)
            .addCoins(puzzleCoinReward(next.def.difficulty));
      }
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    ref.listen(puzzleProvider, _onState);
    if (!_playing) return _buildPicker(theme);
    return _buildPlay(theme);
  }

  // ── Список уровней ───────────────────────────────────────────────────────────

  Widget _buildPicker(BlockDuelTheme theme) {
    final progress = ref.watch(puzzleStoreProvider).progress();
    return Scaffold(
      backgroundColor: theme.bg,
      body: Stack(
        children: [
          const ThemeBackdrop(),
          SafeArea(
            // Десктоп: экран на макетном холсте, увеличен в desktopScale.
            child: DesktopCanvas(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _pickerMaxWidth),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 16, 6),
                        child: Row(
                          children: [
                            IconButton(
                              onPressed: () => context.go('/'),
                              tooltip: tr('Назад'),
                              icon: Icon(Icons.arrow_back, color: theme.ink),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  tr('Силуэты'),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: theme.ink,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    fontFamily: theme.fontDisplay,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          controller: _pickerScroll,
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                          children: [
                            Text(
                              tr(
                                'Собери силуэт из выданных фигур. Ставить можно '
                                'только внутри контура.',
                              ),
                              style: TextStyle(
                                color: theme.muted,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 10),
                            _CampaignSummary(theme: theme, progress: progress),
                            for (final chapter in progress.chapters)
                              _ChapterSection(
                                theme: theme,
                                chapter: chapter,
                                onStart: _start,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Прохождение ──────────────────────────────────────────────────────────────

  Widget _buildPlay(BlockDuelTheme theme) {
    final state = ref.watch(puzzleProvider);
    final ghost = ref.watch(
      settingsControllerProvider.select((s) => s.ghostEnabled),
    );
    final vm = ref.read(puzzleProvider.notifier);
    // Прогресс нужен только оверлею победы — не пересчитываем его каждый тик.
    final next = state.solved
        ? ref.watch(puzzleStoreProvider).progress().nextPlayable(state.def.id)
        : null;

    final board = PuzzleBoardView(
      state: state,
      theme: theme,
      onPlace: vm.placeAt,
      showGhost: ghost,
      hintCells: state.hintCells,
      keyboardCursor: state.selectedPiece != null ? _kbCursor : null,
    );
    final side = _SidePanel(
      theme: theme,
      state: state,
      onSelect: vm.selectPiece,
      onRotate: vm.rotate,
      onUndo: vm.undo,
      onReset: _restart,
      onHint: vm.hint,
    );

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: theme.bg,
        body: Stack(
          children: [
            const ThemeBackdrop(),
            SafeArea(
              // Десктоп: экран на макетном холсте, увеличен в desktopScale.
              child: DesktopCanvas(
                child: Column(
                  children: [
                    _PlayTopBar(
                      theme: theme,
                      title: tr(state.def.name),
                      moves: state.movesUsed,
                      budget: puzzleMoveBudget(state.def),
                      elapsed: _elapsed,
                      onBack: _toList,
                      onRestart: _restart,
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final wide =
                              constraints.maxWidth >= _puzzleSideBySideWidth;
                          final content = wide
                              ? Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        flex: 5,
                                        child: Center(child: board),
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        flex: 4,
                                        child: SingleChildScrollView(
                                          child: side,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : SingleChildScrollView(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    12,
                                  ),
                                  child: Column(
                                    children: [
                                      // Высокие силуэты не выталкивают руку за
                                      // экран: поле ужимается по высоте окна.
                                      ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: 520,
                                          maxHeight:
                                              (constraints.maxHeight * 0.6)
                                                  .clamp(160.0, 520.0),
                                        ),
                                        child: board,
                                      ),
                                      const SizedBox(height: 12),
                                      side,
                                    ],
                                  ),
                                );
                          return Stack(
                            children: [
                              content,
                              if (state.solved)
                                _WinOverlay(
                                  theme: theme,
                                  score: state.score,
                                  stars: puzzleStars(state.def, state.score),
                                  elapsed: _elapsed,
                                  onNext: next == null
                                      ? null
                                      : () => _start(next),
                                  onList: _toList,
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Клавиши-цифры → индекс фигуры в руке.
final Map<LogicalKeyboardKey, int> _digitIndex = {
  LogicalKeyboardKey.digit1: 0,
  LogicalKeyboardKey.digit2: 1,
  LogicalKeyboardKey.digit3: 2,
  LogicalKeyboardKey.digit4: 3,
  LogicalKeyboardKey.digit5: 4,
  LogicalKeyboardKey.digit6: 5,
  LogicalKeyboardKey.digit7: 6,
  LogicalKeyboardKey.digit8: 7,
  LogicalKeyboardKey.digit9: 8,
  LogicalKeyboardKey.numpad1: 0,
  LogicalKeyboardKey.numpad2: 1,
  LogicalKeyboardKey.numpad3: 2,
  LogicalKeyboardKey.numpad4: 3,
  LogicalKeyboardKey.numpad5: 4,
  LogicalKeyboardKey.numpad6: 5,
  LogicalKeyboardKey.numpad7: 6,
  LogicalKeyboardKey.numpad8: 7,
  LogicalKeyboardKey.numpad9: 8,
};

/// Сводка кампании: решено / всего, звёзды, полоса прогресса.
class _CampaignSummary extends StatelessWidget {
  final BlockDuelTheme theme;
  final PuzzleCampaignProgress progress;

  const _CampaignSummary({required this.theme, required this.progress});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                tr('Решено: {solved} / {total}', {
                  'solved': progress.solvedCount,
                  'total': progress.totalCount,
                }),
                style: TextStyle(color: theme.ink, fontWeight: FontWeight.w700),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.star_rounded, color: theme.p0, size: 18),
                  const SizedBox(width: 2),
                  Text(
                    '${progress.stars} / ${progress.maxStars}',
                    style: TextStyle(
                      color: theme.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 8,
              backgroundColor: theme.bg2,
              color: theme.good,
            ),
          ),
        ],
      ),
    );
  }
}

/// Раздел главы: заголовок, прогресс/замок и сетка карточек уровней.
class _ChapterSection extends StatelessWidget {
  final BlockDuelTheme theme;
  final PuzzleChapterProgress chapter;
  final ValueChanged<PuzzleDef> onStart;

  const _ChapterSection({
    required this.theme,
    required this.chapter,
    required this.onStart,
  });

  @override
  Widget build(BuildContext context) {
    final locked = !chapter.unlocked;
    final note = locked
        ? tr('Откроется, когда в главе {chapter} будет решено ещё {n}', {
            'chapter': chapter.number - 1,
            'n': chapter.solvesToUnlock,
          })
        : tr(chapter.chapter.subtitle);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        Row(
          children: [
            if (locked) ...[
              Icon(Icons.lock_outline, color: theme.muted, size: 16),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  tr('Глава {n}. {title}', {
                    'n': chapter.number,
                    'title': tr(chapter.chapter.title),
                  }),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: locked ? theme.muted : theme.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${chapter.solvedCount}/${chapter.levels.length}',
              style: TextStyle(
                color: theme.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(note, style: TextStyle(color: theme.muted, fontSize: 12)),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 8.0;
            // 8 / 4 / 2 колонки: глава из восьми уровней всегда ложится ровно.
            var cols = 2;
            for (final n in const [8, 4]) {
              if ((constraints.maxWidth - gap * (n - 1)) / n >= _cardMinWidth) {
                cols = n;
                break;
              }
            }
            final width = ((constraints.maxWidth - gap * (cols - 1)) / cols)
                .floorToDouble();
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final level in chapter.levels)
                  SizedBox(
                    width: width,
                    child: _PuzzleCard(
                      theme: theme,
                      level: level,
                      onTap: level.unlocked ? () => onStart(level.def) : null,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Карточка уровня: миниатюра силуэта, имя, звёзды/замок, лучший результат.
class _PuzzleCard extends StatelessWidget {
  final BlockDuelTheme theme;
  final PuzzleLevelProgress level;
  final VoidCallback? onTap;

  const _PuzzleCard({
    required this.theme,
    required this.level,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final def = level.def;
    final locked = !level.unlocked;
    final best = level.solved && level.bestScore > 0
        ? '${level.bestScore}'
              '${level.bestTimeSeconds > 0 ? ' · ${_fmt(level.bestTimeSeconds)}' : ''}'
        : '${def.pieceCount} '
              '${plural(def.pieceCount, one: 'фигура', few: 'фигуры', many: 'фигур')}';
    final name = tr(def.name);
    return Semantics(
      button: true,
      enabled: !locked,
      label: locked ? tr('{name}, закрыт', {'name': name}) : name,
      child: Material(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(theme.cardRadius),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(theme.cardRadius),
              border: Border.all(
                color: level.solved ? theme.good : theme.line,
                width: level.solved ? 2 : 1,
              ),
            ),
            child: Opacity(
              opacity: locked ? 0.45 : 1,
              child: Column(
                children: [
                  PuzzleSilhouetteThumb(
                    mask: def.mask,
                    gridWidth: def.width,
                    gridHeight: def.height,
                    color: level.solved ? theme.good : theme.muted,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 16,
                    child: locked
                        ? Icon(Icons.lock_outline, color: theme.muted, size: 14)
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (int i = 0; i < 3; i++)
                                Icon(
                                  i < level.stars
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  color: i < level.stars
                                      ? theme.p0
                                      : theme.muted,
                                  size: 16,
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    best,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: theme.muted, fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Боковая/нижняя панель прохождения: рука + подсказка + управление.
class _SidePanel extends StatelessWidget {
  final BlockDuelTheme theme;
  final PuzzleState state;
  final ValueChanged<String> onSelect;
  final VoidCallback onRotate;
  final VoidCallback onUndo;
  final VoidCallback onReset;
  final VoidCallback onHint;

  const _SidePanel({
    required this.theme,
    required this.state,
    required this.onSelect,
    required this.onRotate,
    required this.onUndo,
    required this.onReset,
    required this.onHint,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Фигуры ({n})', {'n': state.hand.length}),
            style: TextStyle(
              color: theme.muted,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in state.hand)
                _HandChip(
                  theme: theme,
                  piece: p,
                  selected: p.instanceId == state.selectedInstanceId,
                  hinted: p.instanceId == state.hintInstanceId,
                  onTap: () => onSelect(p.instanceId),
                ),
              if (state.hand.isEmpty)
                Text(
                  tr('— рука пуста —'),
                  style: TextStyle(color: theme.muted, fontSize: 12),
                ),
            ],
          ),
          if (state.hintStatus != PuzzleHintStatus.none) ...[
            const SizedBox(height: 10),
            _HintBanner(theme: theme, status: state.hintStatus),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              _ActBtn(
                theme: theme,
                icon: Icons.rotate_right,
                label: tr('Поворот'),
                onTap: onRotate,
              ),
              const SizedBox(width: 8),
              _ActBtn(
                theme: theme,
                icon: Icons.undo,
                label: tr('Отменить ход'),
                onTap: onUndo,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _ActBtn(
                theme: theme,
                icon: Icons.lightbulb_outline,
                label: tr('Подсказка'),
                onTap: onHint,
              ),
              const SizedBox(width: 8),
              _ActBtn(
                theme: theme,
                icon: Icons.refresh,
                label: tr('Заново'),
                onTap: onReset,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr(
              'Клавиши: 1–9 / Tab — фигура · R — поворот · стрелки — курсор · '
              'Enter / пробел — поставить · U — отмена · H — подсказка · '
              'Esc — назад',
            ),
            style: TextStyle(color: theme.muted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Плашка с исходом подсказки: ход найден / тупик / решатель не успел.
class _HintBanner extends StatelessWidget {
  final BlockDuelTheme theme;
  final PuzzleHintStatus status;

  const _HintBanner({required this.theme, required this.status});

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = switch (status) {
      PuzzleHintStatus.move => (
        Icons.lightbulb_outline,
        theme.good,
        'Подсвечены фигура и место для неё.',
      ),
      PuzzleHintStatus.deadEnd => (
        Icons.undo,
        theme.bad,
        'Тупик: из этой позиции силуэт не собрать. Отмени последний ход.',
      ),
      PuzzleHintStatus.unknown => (
        Icons.help_outline,
        theme.muted,
        'Не удалось быстро найти решение. Попробуй отменить ход.',
      ),
      PuzzleHintStatus.none => (Icons.lightbulb_outline, theme.muted, ''),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: theme.bg2,
          borderRadius: BorderRadius.circular(theme.btnRadius),
          border: Border.all(color: color),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr(text),
                style: TextStyle(color: theme.ink, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Чип фигуры в руке (мини-рендер в цвете + выделение выбора/подсказки).
class _HandChip extends StatelessWidget {
  final BlockDuelTheme theme;
  final HandPiece piece;
  final bool selected;
  final bool hinted;
  final VoidCallback onTap;

  const _HandChip({
    required this.theme,
    required this.piece,
    required this.selected,
    required this.hinted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final border = selected
        ? theme.p0
        : hinted
        ? theme.good
        : theme.line;
    return InkWell(
      borderRadius: BorderRadius.circular(theme.btnRadius),
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.bg2,
          borderRadius: BorderRadius.circular(theme.btnRadius),
          border: Border.all(
            color: border,
            width: (selected || hinted) ? 2 : 1,
          ),
        ),
        child: CustomPaint(
          size: const Size(40, 40),
          painter: _MiniShapePainter(
            cells: puzzleBaseShapes[piece.shapeId]!,
            color: puzzlePalette[piece.color % puzzlePalette.length],
          ),
        ),
      ),
    );
  }
}

/// Рисует мини-полимино, вписывая его в доступный квадрат.
class _MiniShapePainter extends CustomPainter {
  final List<Coord> cells;
  final Color color;

  const _MiniShapePainter({required this.cells, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    var maxR = 0;
    var maxC = 0;
    for (final c in cells) {
      if (c.r > maxR) maxR = c.r;
      if (c.c > maxC) maxC = c.c;
    }
    final cols = maxC + 1;
    final rows = maxR + 1;
    final cell = (size.width / cols).clamp(0.0, size.height / rows);
    final offX = (size.width - cell * cols) / 2;
    final offY = (size.height - cell * rows) / 2;
    final paint = Paint()..color = color;
    final edge = Paint()
      ..color = Color.lerp(color, const Color(0xFF000000), 0.35)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final c in cells) {
      final rect = Rect.fromLTWH(
        offX + c.c * cell + 1,
        offY + c.r * cell + 1,
        cell - 2,
        cell - 2,
      );
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(2));
      canvas.drawRRect(rr, paint);
      canvas.drawRRect(rr, edge);
    }
  }

  @override
  bool shouldRepaint(_MiniShapePainter old) =>
      old.color != color || old.cells != cells;
}

/// Кнопка действия панели.
class _ActBtn extends StatelessWidget {
  final BlockDuelTheme theme;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActBtn({
    required this.theme,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 18),
        label: Text(label, style: const TextStyle(fontSize: 12)),
        style: OutlinedButton.styleFrom(
          foregroundColor: theme.ink,
          side: BorderSide(color: theme.line),
          padding: const EdgeInsets.symmetric(vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(theme.btnRadius),
          ),
        ),
      ),
    );
  }
}

/// Верхняя панель прохождения.
class _PlayTopBar extends StatelessWidget {
  final BlockDuelTheme theme;
  final String title;
  final int moves;
  final int budget;
  final int elapsed;
  final VoidCallback onBack;
  final VoidCallback onRestart;

  const _PlayTopBar({
    required this.theme,
    required this.title,
    required this.moves,
    required this.budget,
    required this.elapsed,
    required this.onBack,
    required this.onRestart,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('К списку'),
            onPressed: onBack,
            icon: Icon(Icons.arrow_back, color: theme.ink),
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: theme.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontFamily: theme.fontDisplay,
              ),
            ),
          ),
          Icon(Icons.timer_outlined, size: 14, color: theme.muted),
          const SizedBox(width: 3),
          Text(
            tr('{time}   ходы {moves}/{budget}', {
              'time': _fmt(elapsed),
              'moves': moves,
              'budget': budget,
            }),
            style: TextStyle(color: theme.muted, fontSize: 12),
          ),
          IconButton(
            tooltip: tr('Заново'),
            onPressed: onRestart,
            icon: Icon(Icons.refresh, color: theme.ink),
          ),
        ],
      ),
    );
  }
}

/// Оверлей победы. [onNext] `null` — следующего доступного уровня нет.
class _WinOverlay extends StatelessWidget {
  final BlockDuelTheme theme;
  final int score;
  final int stars;
  final int elapsed;
  final VoidCallback? onNext;
  final VoidCallback onList;

  const _WinOverlay({
    required this.theme,
    required this.score,
    required this.stars,
    required this.elapsed,
    required this.onNext,
    required this.onList,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: ColoredBox(
        color: theme.bg.withValues(alpha: 0.82),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconTitle(
                  icon: Icons.celebration_outlined,
                  text: tr('Силуэт собран!'),
                  center: true,
                  iconColor: theme.p0,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    fontFamily: theme.fontDisplay,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (int i = 0; i < 3; i++)
                      Icon(
                        i < stars
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: i < stars ? theme.p0 : theme.muted,
                        size: 30,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Счёт: {score}   ·   Время: {time}', {
                    'score': score,
                    'time': _fmt(elapsed),
                  }),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: theme.muted, fontSize: 16),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton(
                      onPressed: onList,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.ink,
                        side: BorderSide(color: theme.line),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                      ),
                      child: Text(tr('К списку')),
                    ),
                    if (onNext != null)
                      FilledButton(
                        onPressed: onNext,
                        style: FilledButton.styleFrom(
                          backgroundColor: theme.p0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 14,
                          ),
                        ),
                        child: Text(tr('Следующий')),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Формат времени `m:ss`.
String _fmt(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}
