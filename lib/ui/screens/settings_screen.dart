/// settings_screen.dart — экран настроек (View).
///
/// За что отвечает файл:
///   Переключение темы и пользовательских настроек (звук/музыка/уменьшение
///   анимаций) + раздел «о приложении». Чистый View: тема — из
///   [ThemeController], настройки — из [SettingsController]; команды туда же.
///
/// Соответствие TS: `screens/SettingsScreen.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../achievements/achievements_controller.dart';
import '../../achievements/stats_controller.dart';
import '../../auth/auth_controller.dart';
import '../../daily/daily_controller.dart';
import '../../game/saved_game_store.dart';
import '../../notifications/notification_prefs.dart';
import '../../notifications/notification_prefs_controller.dart';
import '../../online/uuid.dart';
import '../../platform/build_flags.dart';
import '../../platform/window_service.dart';
import '../../profile/profile.dart';
import '../../profile/profile_controller.dart';
import '../../settings/settings.dart';
import '../../settings/settings_controller.dart';
import '../../shop/inventory_controller.dart';
import '../../shop/skins_controller.dart';
import '../design_tokens.dart';
import '../theme/custom_themes_controller.dart';
import '../widgets/screen_scaffold.dart';
import '../widgets/theme_switch.dart';

/// Экран настроек.
class SettingsScreen extends ConsumerStatefulWidget {
  /// Создаёт экран настроек.
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// Показывать ли подтверждение сброса прогресса (2-й шаг).
  bool _confirmReset = false;

  /// Активная категория настроек (0 — Звук, 1 — Вид, 2 — Игра, 3 — Аккаунт).
  int _category = 0;

  void _resetAll() {
    ref
        .read(profileControllerProvider.notifier)
        .replace(Profile.initial.copyWith(id: newUuidV4()));
    ref.read(settingsControllerProvider.notifier).replace(Settings.initial);
    ref.read(achievementsControllerProvider.notifier).reset();
    ref.read(statsControllerProvider.notifier).reset();
    ref.read(skinsControllerProvider.notifier).reset();
    ref.read(inventoryControllerProvider.notifier).reset();
    ref.read(dailyControllerProvider.notifier).resetToday();
    ref.read(savedGameStoreProvider).clear();
    setState(() => _confirmReset = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    final s = ref.watch(settingsControllerProvider);
    final ctrl = ref.read(settingsControllerProvider.notifier);
    void update(Settings next) => ctrl.replace(next);

    return ScreenScaffold(
      title: 'Настройки',
      theme: theme,
      onBack: () => context.go('/'),
      children: [
        // Категории — переключение без длинной прокрутки.
        _CategoryBar(
          theme: theme,
          active: _category,
          onSelect: (i) => setState(() => _category = i),
        ),
        const SizedBox(height: 16),
        ...switch (_category) {
          0 => _soundSection(theme, s, update),
          1 => _viewSection(theme, s, update),
          2 => _gameSection(theme, s, update),
          _ => _accountSection(theme),
        },
      ],
    );
  }

  /// Категория «Звук» — эффекты, музыка, вибрация.
  List<Widget> _soundSection(
    BlockDuelTheme theme,
    Settings s,
    void Function(Settings) update,
  ) => [
    _SectionLabel(text: 'Звук', theme: theme),
    const SizedBox(height: 4),
    _ToggleRow(
      theme: theme,
      label: 'Звуковые эффекты',
      value: s.soundOn,
      onChanged: (v) => update(s.copyWith(soundOn: v)),
    ),
    if (s.soundOn)
      _SliderRow(
        theme: theme,
        label: 'Громкость эффектов',
        value: s.soundVolume,
        onChanged: (v) => update(s.copyWith(soundVolume: v)),
      ),
    _ToggleRow(
      theme: theme,
      label: 'Музыка',
      value: s.musicOn,
      onChanged: (v) => update(s.copyWith(musicOn: v)),
    ),
    if (s.musicOn)
      _SliderRow(
        theme: theme,
        label: 'Громкость музыки',
        value: s.musicVolume,
        onChanged: (v) => update(s.copyWith(musicVolume: v)),
      ),
    // Вибрации на десктопе нет — раздел скрыт.
    if (supportsHaptics) ...[
      const SizedBox(height: 20),
      _SectionLabel(text: 'Вибрация', theme: theme),
      const SizedBox(height: 8),
      _SegmentRow<VibrationMode>(
        theme: theme,
        value: s.vibration,
        options: const {
          VibrationMode.off: 'Выкл',
          VibrationMode.light: 'Лёгкая',
          VibrationMode.strong: 'Сильная',
        },
        onChanged: (v) => update(s.copyWith(vibration: v)),
      ),
    ],
  ];

  /// Категория «Вид» — тема и анимации.
  List<Widget> _viewSection(
    BlockDuelTheme theme,
    Settings s,
    void Function(Settings) update,
  ) => [
    _SectionLabel(text: 'Тема', theme: theme),
    const SizedBox(height: 8),
    const ThemeSwitch(),
    const SizedBox(height: 10),
    _themeBuilderTile(theme),
    // Окно — только на десктопе (на web/мобильных сервис-заглушка).
    if (ref.watch(windowServiceProvider).supported) ...[
      const SizedBox(height: 20),
      _SectionLabel(text: 'Окно', theme: theme),
      const SizedBox(height: 4),
      _ToggleRow(
        theme: theme,
        label: 'Полный экран (F11, Alt+Enter)',
        value: s.fullscreen,
        onChanged: (v) => update(s.copyWith(fullscreen: v)),
      ),
    ],
    const SizedBox(height: 20),
    _SectionLabel(text: 'Анимации и эффекты', theme: theme),
    const SizedBox(height: 4),
    _ToggleRow(
      theme: theme,
      label: 'Конфетти на perfect',
      value: s.confettiEnabled,
      onChanged: (v) => update(s.copyWith(confettiEnabled: v)),
    ),
    _ToggleRow(
      theme: theme,
      label: 'Маскоты и пони-декор',
      value: s.mascotsEnabled,
      onChanged: (v) => update(s.copyWith(mascotsEnabled: v)),
    ),
    _ToggleRow(
      theme: theme,
      label: 'Подсветка цели (призрак)',
      value: s.ghostEnabled,
      onChanged: (v) => update(s.copyWith(ghostEnabled: v)),
    ),
    _ToggleRow(
      theme: theme,
      label: 'Меньше анимаций',
      value: s.reduceMotion,
      onChanged: (v) => update(s.copyWith(reduceMotion: v)),
    ),
    _ToggleRow(
      theme: theme,
      label: 'Нейтральные клетки (без скинов)',
      value: s.accessibilityNeutralSkins,
      onChanged: (v) => update(s.copyWith(accessibilityNeutralSkins: v)),
    ),
  ];

  /// Кнопка входа в конструктор тем (§ 10.2): после разблокировки за кристаллы
  /// открывает `/theme-builder`, иначе предлагает купить.
  Widget _themeBuilderTile(BlockDuelTheme theme) {
    final unlocked = ref.watch(
      customThemesControllerProvider.select((s) => s.unlocked),
    );
    if (unlocked) {
      return OutlinedButton.icon(
        onPressed: () => context.go('/theme-builder'),
        icon: const Icon(Icons.palette_outlined, size: 20),
        label: const Text('Конструктор тем'),
        style: OutlinedButton.styleFrom(
          foregroundColor: theme.ink,
          side: BorderSide(color: theme.line),
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(theme.btnRadius),
          ),
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: () {
        final crystals = ref.read(profileControllerProvider).crystals;
        if (crystals < themeBuilderUnlockPrice) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Нужно $themeBuilderUnlockPrice кристаллов (у тебя $crystals)',
              ),
            ),
          );
          return;
        }
        ref
            .read(profileControllerProvider.notifier)
            .addCrystals(-themeBuilderUnlockPrice);
        ref.read(customThemesControllerProvider.notifier).unlock();
        context.go('/theme-builder');
      },
      icon: const Icon(Icons.lock_open),
      label: Text('Конструктор тем — $themeBuilderUnlockPrice кристаллов'),
      style: OutlinedButton.styleFrom(
        foregroundColor: theme.ink,
        side: BorderSide(color: theme.line),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(theme.btnRadius),
        ),
      ),
    );
  }

  /// Категория «Игра» — задержка бота и параметры матча по умолчанию.
  List<Widget> _gameSection(
    BlockDuelTheme theme,
    Settings s,
    void Function(Settings) update,
  ) => [
    _SectionLabel(text: 'Геймплей', theme: theme),
    const SizedBox(height: 8),
    _SliderRow(
      theme: theme,
      label: 'Задержка хода бота',
      value: (s.botDelayMs - 100) / 800,
      valueLabel: '${s.botDelayMs} мс',
      onChanged: (v) => update(s.copyWith(botDelayMs: (100 + v * 800).round())),
    ),
    const SizedBox(height: 16),
    _SectionLabel(text: 'Матч по умолчанию', theme: theme),
    const SizedBox(height: 8),
    _SegmentRow<String>(
      theme: theme,
      value: s.defaultBotLevel,
      options: const {'easy': 'Тупой', 'medium': 'Умный', 'hard': 'Сложный'},
      onChanged: (v) => update(s.copyWith(defaultBotLevel: v)),
    ),
    const SizedBox(height: 8),
    _ToggleRow(
      theme: theme,
      label: 'Повороты',
      value: s.defaultRotation,
      onChanged: (v) => update(s.copyWith(defaultRotation: v)),
    ),
    _ToggleRow(
      theme: theme,
      label: 'Отражения',
      value: s.defaultFlip,
      onChanged: (v) => update(s.copyWith(defaultFlip: v)),
    ),
    const SizedBox(height: 8),
    _SegmentRow<int>(
      theme: theme,
      value: s.defaultHandSize,
      options: const {1: 'Рука 1', 2: 'Рука 2', 3: 'Рука 3'},
      onChanged: (v) => update(s.copyWith(defaultHandSize: v)),
    ),
    const SizedBox(height: 8),
    _ToggleRow(
      theme: theme,
      label: s.defaultBlitz ? 'Блиц включён' : 'Без таймера',
      value: s.defaultBlitz,
      onChanged: (v) => update(s.copyWith(defaultBlitz: v)),
    ),
    if (s.defaultBlitz)
      _SegmentRow<String>(
        theme: theme,
        value: s.defaultBlitzPreset,
        options: const {
          'hardcore': 'Хардкор',
          'normal': 'Норма',
          'casual': 'Казуал',
        },
        onChanged: (v) => update(s.copyWith(defaultBlitzPreset: v)),
      ),
    const SizedBox(height: 20),
    _SectionLabel(text: 'Бонусы', theme: theme),
    const SizedBox(height: 4),
    if (ref.watch(profileControllerProvider).level >= 100)
      _ToggleRow(
        theme: theme,
        label: 'Зеркальный набор фигур',
        value: s.mirrorPiecesEnabled,
        onChanged: (v) => update(s.copyWith(mirrorPiecesEnabled: v)),
      )
    else
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(Icons.lock_outline, size: 16, color: theme.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Зеркальный набор фигур — откроется на 100-м уровне',
                style: TextStyle(color: theme.muted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
  ];

  /// Секция «Уведомления» (§ 11.2): мастер-тумблер + категории opt-in. Сама
  /// доставка (FCM/APNs) — серверная часть; здесь только предпочтения.
  List<Widget> _notificationsSection(BlockDuelTheme theme) {
    final prefs = ref.watch(notificationPrefsControllerProvider);
    final ctrl = ref.read(notificationPrefsControllerProvider.notifier);
    const labels = {
      NotificationKind.invite: 'Приглашения в матч',
      NotificationKind.season: 'Старт сезона',
      NotificationKind.opponentMove: 'Ход соперника',
      NotificationKind.dailyReminder: 'Напоминание о ежедневках',
    };
    return [
      _SectionLabel(text: 'Уведомления', theme: theme),
      const SizedBox(height: 4),
      _ToggleRow(
        theme: theme,
        label: 'Push-уведомления',
        value: prefs.enabled,
        onChanged: ctrl.setEnabled,
      ),
      if (prefs.enabled)
        for (final kind in NotificationKind.values)
          _ToggleRow(
            theme: theme,
            label: labels[kind]!,
            value: prefs.kinds.contains(kind),
            onChanged: (_) => ctrl.toggle(kind),
          ),
    ];
  }

  /// Категория «Аккаунт» — вход, уведомления, данные, о приложении.
  List<Widget> _accountSection(BlockDuelTheme theme) => [
    // В Steam личность игрока — Steam-аккаунт; вход через Google скрыт.
    if (showsCloudAccount) ...[
      _SectionLabel(text: 'Аккаунт', theme: theme),
      const SizedBox(height: 8),
      _AccountSection(theme: theme),
      const SizedBox(height: 24),
    ],
    // Push-уведомлений на десктопе нет.
    if (supportsPushSettings) ...[
      ..._notificationsSection(theme),
      const SizedBox(height: 24),
    ],
    _SectionLabel(text: 'Данные', theme: theme),
    const SizedBox(height: 8),
    if (!_confirmReset)
      TextButton.icon(
        onPressed: () => setState(() => _confirmReset = true),
        icon: Icon(Icons.warning_amber_rounded, size: 18, color: theme.bad),
        label: Text(
          'Сбросить весь прогресс',
          style: TextStyle(color: theme.bad, fontSize: 14),
        ),
      )
    else ...[
      Text(
        'Удалит профиль, статистику, ачивки и сохранёнку. Необратимо.',
        style: TextStyle(color: theme.bad, fontSize: 13),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          TextButton(
            onPressed: _resetAll,
            child: Text(
              'Да, удалить всё',
              style: TextStyle(color: theme.bad, fontWeight: FontWeight.w700),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _confirmReset = false),
            child: Text('Отмена', style: TextStyle(color: theme.muted)),
          ),
        ],
      ),
    ],
    const SizedBox(height: 24),
    _SectionLabel(text: 'О приложении', theme: theme),
    const SizedBox(height: 8),
    Text(
      'BlockDuel 9×9 · v2.0.0\n'
      'Соревновательный блок-пазл на поле 9×9.',
      style: TextStyle(color: theme.muted, fontSize: 13, height: 1.4),
    ),
  ];
}

/// Панель категорий настроек (вкладки).
class _CategoryBar extends StatelessWidget {
  final BlockDuelTheme theme;
  final int active;
  final ValueChanged<int> onSelect;

  const _CategoryBar({
    required this.theme,
    required this.active,
    required this.onSelect,
  });

  static const List<(IconData, String)> _cats = [
    (Icons.volume_up_outlined, 'Звук'),
    (Icons.palette_outlined, 'Вид'),
    (Icons.sports_esports_outlined, 'Игра'),
    (Icons.person_outline, 'Аккаунт'),
  ];

  @override
  Widget build(BuildContext context) {
    final onAccent = theme.kind == Brightness.dark ? theme.bg : Colors.white;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.btnRadius),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          for (int i = 0; i < _cats.length; i++)
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Semantics(
                  button: true,
                  selected: i == active,
                  label: _cats[i].$2,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOut,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: i == active ? theme.p0 : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          theme.btnRadius - 3,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _cats[i].$1,
                            size: 20,
                            color: i == active ? onAccent : theme.muted,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _cats[i].$2,
                            style: TextStyle(
                              color: i == active ? onAccent : theme.muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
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
}

/// Секция аккаунта: вход через Google / профиль + выход, либо «недоступно».
class _AccountSection extends ConsumerWidget {
  final BlockDuelTheme theme;

  const _AccountSection({required this.theme});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final ctrl = ref.read(authControllerProvider.notifier);

    if (!auth.available) {
      return Text(
        'Облачная синхронизация недоступна на этой платформе.',
        style: TextStyle(color: theme.muted, fontSize: 13),
      );
    }

    if (auth.signedIn) {
      final u = auth.user!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (u.photoUrl != null)
                ClipOval(
                  child: Image.network(
                    u.photoUrl!,
                    width: 36,
                    height: 36,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.account_circle_outlined,
                      color: theme.ink,
                      size: 32,
                    ),
                  ),
                )
              else
                Icon(Icons.account_circle_outlined, color: theme.ink, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      u.displayName ?? 'Игрок',
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      u.email ?? u.uid,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: theme.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'синхронизация прогресса включена',
            style: TextStyle(color: theme.good, fontSize: 11),
          ),
          const SizedBox(height: 10),
          _AuthButton(
            theme: theme,
            label: 'Выйти',
            ghost: true,
            onTap: ctrl.signOut,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Войди, чтобы синхронизировать прогресс между устройствами.',
          style: TextStyle(color: theme.muted, fontSize: 13),
        ),
        const SizedBox(height: 10),
        _AuthButton(
          theme: theme,
          label: auth.busy ? 'Вход…' : 'Войти через Google',
          icon: Icons.login,
          onTap: auth.busy ? null : ctrl.signInWithGoogle,
        ),
        if (auth.error != null) ...[
          const SizedBox(height: 6),
          Text(auth.error!, style: TextStyle(color: theme.bad, fontSize: 12)),
        ],
      ],
    );
  }
}

/// Кнопка авторизации (основная/призрак) с необязательной иконкой.
class _AuthButton extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final IconData? icon;
  final bool ghost;
  final VoidCallback? onTap;

  const _AuthButton({
    required this.theme,
    required this.label,
    required this.onTap,
    this.icon,
    this.ghost = false,
  });

  @override
  Widget build(BuildContext context) {
    final onAccent = theme.kind == Brightness.dark ? theme.bg : Colors.white;
    final fg = ghost ? theme.ink : onAccent;
    return Opacity(
      opacity: onTap == null ? 0.6 : 1,
      child: Material(
        color: ghost ? Colors.transparent : theme.p0,
        borderRadius: BorderRadius.circular(theme.btnRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(theme.btnRadius),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(theme.btnRadius),
              border: ghost ? Border.all(color: theme.line) : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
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

/// Заголовок секции настроек.
class _SectionLabel extends StatelessWidget {
  final String text;
  final BlockDuelTheme theme;

  const _SectionLabel({required this.text, required this.theme});

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        color: theme.muted,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
      ),
    );
  }
}

/// Строка-переключатель настройки (кликабельна целиком).
class _ToggleRow extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _ToggleRow({
    required this.theme,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(theme.btnRadius),
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(color: theme.ink, fontSize: 15),
                ),
              ),
              Switch(
                value: value,
                onChanged: onChanged,
                activeTrackColor: theme.p0,
                activeThumbColor: theme.kind == Brightness.dark
                    ? theme.bg
                    : Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Строка-слайдер настройки (значение 0..1).
class _SliderRow extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final double value;
  final String? valueLabel;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.theme,
    required this.label,
    required this.value,
    required this.onChanged,
    this.valueLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: TextStyle(color: theme.ink, fontSize: 14)),
              Text(
                valueLabel ?? '${(value * 100).round()}%',
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 12,
                  fontFamily: theme.fontMono,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderThemeData(
              activeTrackColor: theme.p0,
              thumbColor: theme.p0,
              inactiveTrackColor: theme.line,
            ),
            child: Slider(value: value.clamp(0.0, 1.0), onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

/// Сегментированный переключатель настройки из вариантов [options].
class _SegmentRow<T> extends StatelessWidget {
  final BlockDuelTheme theme;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  const _SegmentRow({
    required this.theme,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.btnRadius),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          for (final entry in options.entries)
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Semantics(
                  button: true,
                  selected: entry.key == value,
                  label: entry.value,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(entry.key),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOut,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: entry.key == value
                            ? theme.p0
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          theme.btnRadius - 3,
                        ),
                      ),
                      child: Text(
                        entry.value,
                        style: TextStyle(
                          color: entry.key == value
                              ? (theme.kind == Brightness.dark
                                    ? theme.bg
                                    : Colors.white)
                              : theme.muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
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
}
