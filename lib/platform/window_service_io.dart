/// window_service_io.dart — сервис окна на плагине `window_manager`.
///
/// За что отвечает файл:
///   Реализация [WindowService] для нативных платформ. На десктопе
///   (Windows / Linux / macOS) управляет окном через `window_manager`, на
///   мобильных возвращает заглушку. Ошибки плагина не роняют приложение:
///   окно — удобство, а не условие запуска.
///
/// Ключевые элементы:
///   [createWindowService]   — фабрика (выбирается условным импортом).
///   [DesktopWindowService]  — реализация на `window_manager`.
///   [minWindowSize]         — минимальный размер окна; совпадает с нативными
///                             ограничениями в `windows/` и `linux/`.
library;

import 'dart:ui' show Size;

import 'package:window_manager/window_manager.dart';

import '../util/log.dart';
import 'build_flags.dart';
import 'window_service.dart';

/// Минимальный размер окна — наименьший, для которого проверены раскладки.
const Size minWindowSize = Size(800, 600);

/// Создаёт сервис окна: на десктопе — [DesktopWindowService], иначе заглушка.
WindowService createWindowService() =>
    isDesktopNative ? DesktopWindowService() : const NoopWindowService();

/// Управление окном на десктопе через `window_manager`.
class DesktopWindowService extends WindowService {
  /// Удалось ли инициализировать плагин. Пока `false`, команды игнорируются.
  bool _ready = false;

  /// Последнее применённое состояние полного экрана (для идемпотентности).
  bool? _fullscreen;

  @override
  bool get supported => true;

  @override
  Future<void> init() async {
    try {
      await windowManager.ensureInitialized();
      await windowManager.setMinimumSize(minWindowSize);
      await windowManager.setTitle('BlockDuel');
      _ready = true;
    } catch (e, st) {
      logSwallowed('window.init', e, st);
    }
  }

  @override
  Future<void> setFullscreen(bool on) async {
    if (!_ready || _fullscreen == on) return;
    _fullscreen = on;
    try {
      await windowManager.setFullScreen(on);
    } catch (e, st) {
      logSwallowed('window.fullscreen', e, st);
    }
  }

  @override
  Future<void> quit() async {
    if (!_ready) return;
    try {
      await windowManager.close();
    } catch (e, st) {
      logSwallowed('window.quit', e, st);
    }
  }
}
