/// app.dart — корневой виджет приложения (View, связывает MVVM).
///
/// За что отвечает файл:
///   Строит `MaterialApp.router`: берёт текущую тему из ViewModel
///   [ThemeController], собирает `ThemeData` через [buildThemeData] и
///   подключает навигацию [appRouter]. Это «крыша» View-слоя — здесь сходятся
///   тема (ViewModel) и маршрутизация. Замена заглушки Фазы 0.
///
/// Соответствие TS: `src/ui/App.tsx` (провайдер темы + роутер).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio/music_service.dart';
import 'auth/sync_controller.dart';
import 'l10n/tr.dart';
import 'platform/window_service.dart';
import 'settings/settings_controller.dart';
import 'steam/steam_sync.dart';
import 'ui/design_tokens.dart';
import 'ui/router.dart';
import 'ui/theme/custom_themes_controller.dart';
import 'ui/theme/theme_controller.dart';

/// Корневой виджет BlockDuel. Перестраивается при смене темы.
class BlockDuelApp extends ConsumerWidget {
  /// Создаёт корневой виджет приложения.
  const BlockDuelApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeId = ref.watch(themeControllerProvider);
    // Активные токены: надетая кастомная тема (конструктор § 10.2) либо пресет.
    final tokens = ref.watch(activeThemeProvider);
    // Драйвер фоновой музыки: реагирует на настройку музыки и тему. Вызов
    // идемпотентен (no-op без изменений), сам сервис плагин-зависим.
    final musicOn = ref.watch(
      settingsControllerProvider.select((s) => s.musicOn),
    );
    final musicVolume = ref.watch(
      settingsControllerProvider.select((s) => s.musicVolume),
    );
    ref
        .read(musicServiceProvider)
        .update(enabled: musicOn, theme: themeId, volume: musicVolume);
    // Поднимаем синхронизацию прогресса (no-op без Firebase/входа).
    ref.watch(syncControllerProvider);
    // Steam-сборка: разово отправляем открытые ачивки в Steam (иначе no-op).
    ref.watch(steamStartupSyncProvider);
    // Десктоп: окно следует за настройкой «Полный экран» (идемпотентно; на
    // web/мобильных сервис — заглушка).
    final fullscreen = ref.watch(
      settingsControllerProvider.select((s) => s.fullscreen),
    );
    final window = ref.read(windowServiceProvider);
    window.setFullscreen(fullscreen);
    // Язык: настройка (`system`/`ru`/`en`) + язык системы. Глобальная
    // переменная нужна `tr()` в коде без контекста; смена языка меняет ключ
    // приложения, поэтому всё дерево перестраивается с новыми строками.
    final languageSetting = ref.watch(
      settingsControllerProvider.select((s) => s.language),
    );
    final language = resolveLanguage(
      languageSetting,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    currentLanguage = language;
    return MaterialApp.router(
      key: ValueKey(language),
      title: 'BlockDuel 9×9',
      debugShowCheckedModeBanner: false,
      locale: Locale(language.name),
      supportedLocales: const [Locale('en'), Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: buildThemeData(tokens),
      routerConfig: appRouter,
      builder: (context, child) => window.supported
          ? _FullscreenHotkeys(child: child ?? const SizedBox.shrink())
          : child ?? const SizedBox.shrink(),
    );
  }
}

/// Глобальные клавиши полного экрана на десктопе: F11 и Alt+Enter.
///
/// Слушает клавиатуру через `HardwareKeyboard`, а не через фокус: сочетание
/// должно работать на любом экране, в том числе когда фокус в игровом поле.
/// Само состояние хранит ViewModel настроек — здесь только переключение.
class _FullscreenHotkeys extends ConsumerStatefulWidget {
  /// Поддерево приложения.
  final Widget child;

  const _FullscreenHotkeys({required this.child});

  @override
  ConsumerState<_FullscreenHotkeys> createState() => _FullscreenHotkeysState();
}

class _FullscreenHotkeysState extends ConsumerState<_FullscreenHotkeys> {
  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  /// Обрабатывает F11 / Alt+Enter; остальные клавиши пропускает дальше.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;
    final altEnter =
        HardwareKeyboard.instance.isAltPressed &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter);
    if (key != LogicalKeyboardKey.f11 && !altEnter) return false;
    final settings = ref.read(settingsControllerProvider);
    ref
        .read(settingsControllerProvider.notifier)
        .replace(settings.copyWith(fullscreen: !settings.fullscreen));
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
