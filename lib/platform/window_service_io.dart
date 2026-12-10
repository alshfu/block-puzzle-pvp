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
///   [windowSizePrefsKey]    — ключ хранения размера окна между запусками.
///
/// Размер окна запоминается (с задержкой после изменения) и восстанавливается
/// при старте; положение не хранится — окно центрируется, чтобы не оказаться
/// за пределами экрана после смены монитора.
library;

import 'dart:async';
import 'dart:ui' show Size;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../util/log.dart';
import 'build_flags.dart';
import 'window_service.dart';

/// Минимальный размер окна — наименьший, для которого проверены раскладки.
const Size minWindowSize = Size(800, 600);

/// Ключ хранения размера окна (`ширина,высота` в логических пикселях).
const String windowSizePrefsKey = 'bd_window_size';

/// Разбирает сохранённый размер окна; `null`, если строка некорректна или
/// размер меньше [minWindowSize].
Size? parseWindowSize(String? raw) {
  if (raw == null) return null;
  final parts = raw.split(',');
  if (parts.length != 2) return null;
  final w = double.tryParse(parts[0]);
  final h = double.tryParse(parts[1]);
  if (w == null || h == null) return null;
  if (w < minWindowSize.width || h < minWindowSize.height) return null;
  if (w > 16384 || h > 16384) return null;
  return Size(w, h);
}

/// Создаёт сервис окна: на десктопе — [DesktopWindowService], иначе заглушка.
WindowService createWindowService() =>
    isDesktopNative ? DesktopWindowService() : const NoopWindowService();

/// Управление окном на десктопе через `window_manager`.
class DesktopWindowService extends WindowService with WindowListener {
  /// Удалось ли инициализировать плагин. Пока `false`, команды игнорируются.
  bool _ready = false;

  /// Последнее применённое состояние полного экрана (для идемпотентности).
  bool? _fullscreen;

  /// Отложенная запись размера окна (чтобы не писать на каждый кадр).
  Timer? _saveTimer;

  @override
  bool get supported => true;

  @override
  Future<void> init() async {
    try {
      await windowManager.ensureInitialized();
      await windowManager.setMinimumSize(minWindowSize);
      await windowManager.setTitle('BlockDuel');
      final prefs = await SharedPreferences.getInstance();
      final saved = parseWindowSize(prefs.getString(windowSizePrefsKey));
      if (saved != null) {
        await windowManager.setSize(saved);
        await windowManager.center();
      }
      windowManager.addListener(this);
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

  /// Окно изменило размер: запоминаем его (не в полноэкранном режиме).
  @override
  void onWindowResized() {
    if (_fullscreen ?? false) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), _saveSize);
  }

  Future<void> _saveSize() async {
    try {
      if (await windowManager.isFullScreen()) return;
      final size = await windowManager.getSize();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        windowSizePrefsKey,
        '${size.width.round()},${size.height.round()}',
      );
    } catch (e, st) {
      logSwallowed('window.saveSize', e, st);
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
