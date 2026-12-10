/// menu_screen.dart — главное меню (View).
///
/// За что отвечает файл:
///   Стартовый экран: профиль/монеты/иконки сверху, hero с логотипом и
///   декором, кнопка «Играть» → список режимов, переключатель тем, футер.
///   Чистый View (MVVM): локальное UI-состояние (раскрыт ли список режимов)
///   держит сам, тему читает из [ThemeController], навигацию делегирует
///   go_router. Бизнес-логики игры здесь нет.
///
///   Широкое окно (≥ 900): две половины — бренд слева, режимы справа. На
///   десктопе (≥ 1280×800) вся раскладка собирается на макетном холсте и
///   увеличивается целиком коэффициентом `desktopScale`, а карточки режимов
///   идут в две колонки — список виден без прокрутки на 1920×1080.
///
/// Соответствие TS: `screens/MenuScreen.tsx`. Профиль/монеты пока статичны —
/// их ViewModel появится в Фазе 4.
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../audio/audio_service.dart';
import '../../audio/sfx.dart';
import '../../feedback/rating_controller.dart';
import '../../feedback/review_service.dart';
import '../../game/saved_game.dart';
import '../../game/saved_game_store.dart';
import '../../l10n/tr.dart';
import '../../pilot/developer.dart';
import '../../platform/build_flags.dart';
import '../../platform/window_service.dart';
import '../../profile/display_nick.dart';
import '../../profile/profile_controller.dart';
import '../decor/theme_backdrop.dart';
import '../design_tokens.dart';
import '../icons/game_icons.dart';
import '../responsive.dart';
import '../widgets/avatar_view.dart';
import '../widgets/card_grid.dart';
import '../widgets/logo.dart';
import '../widgets/mini_piece.dart';
import '../widgets/scaled_box.dart';

/// Ширина окна, с которой главное меню переходит на двухколоночную раскладку.
const double _wideMenuWidth = 900;

/// Минимальная высота макетного холста широкого меню при увеличении: столько
/// нужно двухколоночному списку режимов вместе с шапкой и кнопкой выхода.
const double _wideMenuCanvasHeight = 860;

/// Режимы игры (как TS `GameMode`).
enum GameMode {
  bot,
  hotseat,
  arcade,
  tutorial,
  botvbot,
  memorySolo,
  memoryDuel,
  coop,
  match3,
  puzzle,
  showcase,
  online,
}

/// Главное меню игры.
class MenuScreen extends ConsumerStatefulWidget {
  /// Создаёт экран меню.
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  /// Раскрыт ли список режимов (локальное состояние View).
  bool _modeOpen = false;

  /// Счётчик тапов по версии — секретный жест для режима разработчика.
  int _devTaps = 0;

  /// Показывали ли запрос оценки в этой сессии (чтобы не дёргать повторно).
  bool _ratingChecked = false;

  /// Проигрывает звук клика по элементу UI.
  void _click() => ref.read(audioServiceProvider).play(Sfx.click);

  /// Показывает ненавязчивый запрос оценки, если пора (§ 11.5). Один раз за
  /// сессию, после первого кадра меню.
  void _maybePromptRating() {
    if (_ratingChecked) return;
    // На десктопе стора нет (в Steam отзывы — на странице магазина).
    if (!supportsStoreRating) return;
    if (!ref.read(ratingControllerProvider).shouldPrompt) return;
    _ratingChecked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _showRatingDialog();
    });
  }

  /// Диалог оценки: «Оценить» (поход в стор + отметка) / «Позже» / «Не
  /// предлагать».
  Future<void> _showRatingDialog() async {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    final ctrl = ref.read(ratingControllerProvider.notifier);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.panel,
        title: Text(
          tr('Нравится BlockDuel?'),
          style: TextStyle(color: theme.ink),
        ),
        content: Text(
          tr('Оценка в магазине приложений помогает проекту развиваться.'),
          style: TextStyle(color: theme.muted),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ctrl.markDismissed();
              Navigator.of(ctx).pop();
            },
            child: Text(
              tr('Не предлагать'),
              style: TextStyle(color: theme.muted),
            ),
          ),
          TextButton(
            onPressed: () {
              ctrl.snooze();
              Navigator.of(ctx).pop();
            },
            child: Text(tr('Позже'), style: TextStyle(color: theme.ink)),
          ),
          FilledButton(
            onPressed: () {
              ctrl.markRated();
              ref.read(reviewServiceProvider).requestReview();
              Navigator.of(ctx).pop();
            },
            style: FilledButton.styleFrom(backgroundColor: theme.p0),
            child: Text(tr('Оценить')),
          ),
        ],
      ),
    );
  }

  /// Секретный жест: 7 тапов по версии включают/выключают режим разработчика
  /// (скрытый pilot). Работает без Google-входа — нужно на macOS-десктопе.
  void _onVersionTap() {
    _devTaps++;
    if (_devTaps < 7) return;
    _devTaps = 0;
    final dev = ref.read(isDeveloperProvider);
    final ctrl = ref.read(isDeveloperProvider.notifier);
    if (dev) {
      ctrl.disable();
    } else {
      ctrl.enableViaSecret();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          dev ? tr('Режим разработчика выключен') : tr('Pilot включён'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Навигация к выбранному режиму. Для режимов с настройкой (bot/hotseat/
  /// botvbot) — через экран настройки матча; arcade пока напрямую.
  void _start(GameMode mode) {
    _click();
    const setupModes = {GameMode.bot, GameMode.hotseat, GameMode.botvbot};
    if (mode == GameMode.tutorial) {
      context.go('/tutorial');
    } else if (mode == GameMode.memorySolo) {
      context.go('/memory');
    } else if (mode == GameMode.coop) {
      context.go('/coop');
    } else if (mode == GameMode.memoryDuel) {
      context.go('/memory-duel');
    } else if (mode == GameMode.match3) {
      context.go('/match3');
    } else if (mode == GameMode.puzzle) {
      context.go('/puzzle');
    } else if (mode == GameMode.showcase) {
      context.go('/showcase');
    } else if (setupModes.contains(mode)) {
      context.go('/setup/${mode.name}');
    } else {
      context.go('/game/${mode.name}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    final saved = ref.read(savedGameStoreProvider).load();
    _maybePromptRating();
    // Широкое окно (десктоп/планшет): две колонки — слева «витрина» с логотипом,
    // справа сразу список режимов; узкое — прежняя одноколоночная раскладка.
    if (MediaQuery.sizeOf(context).width >= _wideMenuWidth) {
      return _buildWide(context, tokens, saved);
    }
    return Scaffold(
      backgroundColor: tokens.bg,
      body: Stack(
        children: [
          const ThemeBackdrop(hero: true),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                // Центрируем при достаточной высоте, прокручиваем при коротком
                // окне (десктоп-ресайз): минимальная высота = вьюпорт, иначе
                // RenderFlex overflow по высоте на низком окне.
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: IntrinsicHeight(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                          child: Column(
                            children: [
                              const _TopBar(),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Logo(),
                                    const SizedBox(height: 12),
                                    Text(
                                      tr(
                                        'дуэль на поле 9×9 · ставь, очищай, побеждай',
                                      ),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: tokens.muted,
                                        fontSize: clampVw(
                                          context,
                                          min: 12,
                                          prefVw: 3.4,
                                          max: 15,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    const _MiniDeco(),
                                  ],
                                ),
                              ),
                              if (!_modeOpen) ...[
                                const _QuickLinks(),
                                const SizedBox(height: 14),
                              ],
                              if (!_modeOpen && saved != null) ...[
                                _ResumeCard(
                                  tokens: tokens,
                                  saved: saved,
                                  onResume: () => context.go(
                                    '/game/${saved.mode.name}'
                                    '?resume=1&seed=${saved.seed}',
                                  ),
                                  onDiscard: () {
                                    ref.read(savedGameStoreProvider).clear();
                                    setState(() {});
                                  },
                                ),
                                const SizedBox(height: 10),
                              ],
                              _Actions(
                                tokens: tokens,
                                modeOpen: _modeOpen,
                                onOpenModes: () {
                                  _click();
                                  setState(() => _modeOpen = true);
                                },
                                onBack: () {
                                  _click();
                                  setState(() => _modeOpen = false);
                                },
                                onStart: _start,
                              ),
                              const SizedBox(height: 16),
                              const _QuitButton(),
                              GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _onVersionTap,
                                child: Text(
                                  'BlockDuel · v2.0'
                                  '${ref.watch(isDeveloperProvider) ? ' · dev' : ''}',
                                  style: TextStyle(
                                    color: tokens.muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Двухколоночная раскладка для широких окон.
  Widget _buildWide(
    BuildContext context,
    BlockDuelTheme tokens,
    SavedGame? saved,
  ) {
    // Большое окно (десктоп/Steam): вся раскладка собирается на «макетном»
    // холсте и увеличивается целиком — заголовок, шапка и список растут
    // вместе. Холст не ниже [_wideMenuCanvasHeight]: на 1920×1080 список
    // режимов и кнопка выхода помещаются без прокрутки (масштаб 1.26).
    return Scaffold(
      backgroundColor: tokens.bg,
      body: Stack(
        children: [
          const ThemeBackdrop(hero: true),
          SafeArea(
            child: DesktopCanvas(
              minCanvasHeight: _wideMenuCanvasHeight,
              child: Builder(
                builder: (context) => _wideContent(
                  context,
                  tokens,
                  saved,
                  // Режимы в две колонки, когда холст достаточно широк: список
                  // помещается без прокрутки (1280×800, 1920×1080 и больше).
                  MediaQuery.sizeOf(context).width >= bpWideContent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Содержимое двухколоночной раскладки на макетном холсте: слева бренд,
  /// справа быстрые переходы и режимы (в одну или две колонки карточек).
  Widget _wideContent(
    BuildContext context,
    BlockDuelTheme tokens,
    SavedGame? saved,
    bool twoColumns,
  ) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: twoColumns ? 1280 : 1080),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 16, 32, 16),
          child: Column(
            children: [
              const _TopBar(),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Левая колонка: бренд, слоган, декор, «продолжить».
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Logo(),
                          const SizedBox(height: 14),
                          Text(
                            tr('дуэль на поле 9×9 · ставь, очищай, побеждай'),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: tokens.muted, fontSize: 15),
                          ),
                          const SizedBox(height: 24),
                          const _MiniDeco(),
                          if (saved != null) ...[
                            const SizedBox(height: 32),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 380),
                              child: _ResumeCard(
                                tokens: tokens,
                                saved: saved,
                                onResume: () => context.go(
                                  '/game/${saved.mode.name}'
                                  '?resume=1&seed=${saved.seed}',
                                ),
                                onDiscard: () {
                                  ref.read(savedGameStoreProvider).clear();
                                  setState(() {});
                                },
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 40),
                    // Правая колонка: быстрые переходы + все режимы.
                    SizedBox(
                      width: twoColumns ? 700 : 460,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            const _QuickLinks(),
                            const SizedBox(height: 14),
                            _Actions(
                              tokens: tokens,
                              modeOpen: true,
                              showBack: false,
                              columns: twoColumns ? 2 : 1,
                              onOpenModes: () {},
                              onBack: () {},
                              onStart: _start,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const _QuitButton(),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _onVersionTap,
                child: Text(
                  'BlockDuel · v2.0'
                  '${ref.watch(isDeveloperProvider) ? ' · dev' : ''}',
                  style: TextStyle(color: tokens.muted, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Верхняя панель: профиль (заглушка), монеты, иконки дейли/настроек.
class _TopBar extends ConsumerWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    final profile = ref.watch(profileControllerProvider);
    return Row(
      children: [
        _Chip(
          tokens: tokens,
          onTap: () => context.go('/profile'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AvatarView(value: profile.avatar, size: 20, color: tokens.ink),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayNick(profile.nick),
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    tr('ур. {level}', {'level': profile.level}),
                    style: TextStyle(color: tokens.muted, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
        const Spacer(),
        _Chip(
          tokens: tokens,
          onTap: () => context.go('/shop'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.monetization_on_outlined, size: 16, color: tokens.p0),
              const SizedBox(width: 6),
              Text(
                '${profile.coins}',
                style: TextStyle(
                  color: tokens.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _IconChip(
          tokens: tokens,
          icon: Icons.settings_outlined,
          tooltip: tr('Настройки'),
          onTap: () => context.go('/settings'),
        ),
      ],
    );
  }
}

/// Декоративный ряд из нескольких мини-фигур под слоганом.
class _MiniDeco extends StatelessWidget {
  const _MiniDeco();

  @override
  Widget build(BuildContext context) {
    const demo = [
      PieceType.t,
      PieceType.l,
      PieceType.s,
      PieceType.o,
      PieceType.i,
    ];
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (int i = 0; i < demo.length; i++) ...[
          MiniPiece(cells: baseShapes[demo[i]]!, owner: i % 2, cellSize: 13),
          if (i != demo.length - 1) const SizedBox(width: 10),
        ],
      ],
    );
  }
}

/// Блок действий: кнопка «Играть» или раскрытый список режимов.
class _Actions extends StatelessWidget {
  final BlockDuelTheme tokens;
  final bool modeOpen;
  final VoidCallback onOpenModes;
  final VoidCallback onBack;
  final void Function(GameMode) onStart;

  /// Показывать ли кнопку «Назад» под списком (на широком экране список
  /// режимов всегда открыт, возвращаться некуда).
  final bool showBack;

  /// Число колонок карточек режимов (2 — на широком десктопном окне).
  final int columns;

  const _Actions({
    required this.tokens,
    required this.modeOpen,
    required this.onOpenModes,
    required this.onBack,
    required this.onStart,
    this.showBack = true,
    this.columns = 1,
  });

  @override
  Widget build(BuildContext context) {
    if (!modeOpen) {
      return _HeroButton(
        tokens: tokens,
        label: tr('Играть'),
        onTap: onOpenModes,
      );
    }
    // Группы режимов: (заголовок, [(режим, название, подпись)]).
    const groups = <(String, List<(GameMode, String, String)>)>[
      (
        'Дуэли',
        [
          (GameMode.bot, 'С ботом', 'быстрая партия против ИИ'),
          (GameMode.hotseat, 'Вдвоём', 'hot-seat на одном устройстве'),
          (GameMode.memoryDuel, 'Memory Duel', 'расставь · запомни · повтори'),
          (GameMode.match3, 'Match-3 PvP', 'три в ряд, ходы по очереди'),
          (GameMode.coop, 'Co-op Blocks', 'поле 10×20, ходы по очереди'),
        ],
      ),
      (
        'Соло и головоломки',
        [
          (GameMode.arcade, 'Аркада', 'один на доске — на рекорд'),
          (
            GameMode.memorySolo,
            'Память: соло',
            'запомни раскладку и собери её',
          ),
          (GameMode.puzzle, 'Силуэты', 'собери фигуру по контуру'),
        ],
      ),
      (
        'Ещё',
        [
          (GameMode.botvbot, 'Бот × бот', 'смотри как ИИ играет с ИИ'),
          (
            GameMode.showcase,
            'Авто-шоу',
            'ИИ играет сам · формат Shorts + запись',
          ),
          (GameMode.tutorial, 'Обучение', '5 шагов · награда +50 монет'),
        ],
      ),
    ];
    return Column(
      children: [
        for (final (title, modes) in groups) ...[
          _SectionLabel(tokens: tokens, text: tr(title)),
          ...cardRows(columns: columns, stretchLast: true, [
            for (final (mode, name, sub) in modes)
              // «Авто-шоу» — инструмент эфира, в Steam-сборке скрыт.
              if (mode != GameMode.showcase || showsShowcaseMode)
                _ModeButton(
                  tokens: tokens,
                  icon: modeIcon(mode.name),
                  title: tr(name),
                  sub: tr(sub),
                  primary: mode == GameMode.bot,
                  onTap: () => onStart(mode),
                ),
          ]),
        ],
        if (showBack)
          TextButton.icon(
            onPressed: onBack,
            icon: Icon(Icons.arrow_back, size: 18, color: tokens.muted),
            label: Text(tr('Назад'), style: TextStyle(color: tokens.muted)),
          ),
      ],
    );
  }
}

/// Большая основная кнопка (hero).
class _HeroButton extends StatelessWidget {
  final BlockDuelTheme tokens;
  final String label;
  final VoidCallback onTap;

  const _HeroButton({
    required this.tokens,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = tokens.kind == Brightness.dark
        ? const Color(0xFF0B0E13)
        : Colors.white;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        boxShadow: [
          BoxShadow(
            color: tokens.p0.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: tokens.p0,
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        child: InkWell(
          key: const Key('menu-play'),
          borderRadius: BorderRadius.circular(tokens.btnRadius),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.play_arrow_rounded, color: fg, size: 26),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    fontFamily: tokens.fontDisplay,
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

/// Кнопка одного режима в раскрытом списке.
class _ModeButton extends StatelessWidget {
  final BlockDuelTheme tokens;
  final IconData icon;
  final String title;
  final String sub;
  final bool primary;
  final VoidCallback onTap;

  const _ModeButton({
    required this.tokens,
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: primary ? tokens.p0.withValues(alpha: 0.16) : tokens.panel,
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(tokens.btnRadius),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tokens.btnRadius),
              border: Border.all(color: tokens.line),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                // Иконка режима в тонированном чипе — «приложенческий» вид.
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (primary ? tokens.p0 : tokens.ink).withValues(
                      alpha: 0.12,
                    ),
                    borderRadius: BorderRadius.circular(tokens.btnRadius - 2),
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: primary ? tokens.p0 : tokens.ink,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: tokens.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        sub,
                        style: TextStyle(color: tokens.muted, fontSize: 12),
                      ),
                    ],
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

/// Контейнер-«чип» с фоном панели и скруглением темы (кликабельный).
class _Chip extends StatelessWidget {
  final BlockDuelTheme tokens;
  final Widget child;
  final VoidCallback? onTap;

  const _Chip({required this.tokens, required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: tokens.panel,
      borderRadius: BorderRadius.circular(tokens.btnRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.btnRadius),
            border: Border.all(color: tokens.line),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Квадратный чип-иконка (кликабельный) с подсказкой и семантикой.
class _IconChip extends StatelessWidget {
  final BlockDuelTheme tokens;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _IconChip({
    required this.tokens,
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: tokens.panel,
          borderRadius: BorderRadius.circular(tokens.btnRadius),
          child: InkWell(
            borderRadius: BorderRadius.circular(tokens.btnRadius),
            onTap: onTap,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(tokens.btnRadius),
                border: Border.all(color: tokens.line),
              ),
              child: Icon(icon, size: 20, color: tokens.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ряд быстрых переходов под hero: онлайн, квесты, сезон, достижения.
/// Вынесен из верхней панели — там 7 элементов не помещались на узких экранах.
class _QuickLinks extends StatelessWidget {
  const _QuickLinks();

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    Widget tile(String id, IconData icon, String label, String route) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: tokens.panel,
              borderRadius: BorderRadius.circular(tokens.btnRadius),
              child: InkWell(
                key: Key('menu-$id'),
                borderRadius: BorderRadius.circular(tokens.btnRadius),
                onTap: () => context.go(route),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(tokens.btnRadius),
                    border: Border.all(color: tokens.line),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 22, color: tokens.ink),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.muted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
    return Row(
      children: [
        tile('online', Icons.public, tr('Онлайн'), '/online'),
        tile('quests', Icons.flag_outlined, tr('Квесты'), '/quests'),
        tile(
          'season',
          Icons.workspace_premium_outlined,
          tr('Сезон'),
          '/season',
        ),
        tile(
          'achievements',
          Icons.emoji_events_outlined,
          tr('Награды'),
          '/achievements',
        ),
      ],
    );
  }
}

/// Карточка «Продолжить партию»: режим, счёт и кнопки продолжить/сбросить.
class _ResumeCard extends StatelessWidget {
  final BlockDuelTheme tokens;
  final SavedGame saved;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  const _ResumeCard({
    required this.tokens,
    required this.saved,
    required this.onResume,
    required this.onDiscard,
  });

  @override
  Widget build(BuildContext context) {
    final scoreText = '${saved.players[0].score} : ${saved.players[1].score}';
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        color: tokens.panel,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.all(color: tokens.p0, width: 2),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Продолжить партию'),
                  style: TextStyle(
                    color: tokens.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  tr('{mode} · счёт {score}', {
                    'mode': tr(_modeTitle(saved.mode.name)),
                    'score': scoreText,
                  }),
                  style: TextStyle(color: tokens.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onResume,
            icon: Icon(Icons.play_arrow, color: tokens.p0),
            tooltip: tr('Продолжить'),
          ),
          IconButton(
            onPressed: onDiscard,
            icon: Icon(Icons.close, color: tokens.muted),
            tooltip: tr('Сбросить'),
          ),
        ],
      ),
    );
  }
}

/// Человекочитаемое название режима по id (для карточки «Продолжить»).
String _modeTitle(String id) => switch (id) {
  'bot' => 'С ботом',
  'hotseat' => 'Вдвоём',
  'arcade' => 'Аркада',
  'botvbot' => 'Бот × бот',
  _ => id,
};

/// Заголовок группы в списке режимов.
class _SectionLabel extends StatelessWidget {
  final BlockDuelTheme tokens;
  final String text;

  const _SectionLabel({required this.tokens, required this.text});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 0, 8),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            color: tokens.muted,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

/// Кнопка «Выйти из игры». Видна только на десктопе: в браузере и на
/// мобильных приложение закрывает сама система.
class _QuitButton extends ConsumerWidget {
  const _QuitButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = ref.watch(windowServiceProvider);
    if (!window.supported) return const SizedBox.shrink();
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextButton.icon(
        onPressed: window.quit,
        icon: Icon(Icons.power_settings_new, size: 16, color: tokens.muted),
        label: Text(
          tr('Выйти из игры'),
          style: TextStyle(color: tokens.muted, fontSize: 13),
        ),
      ),
    );
  }
}
