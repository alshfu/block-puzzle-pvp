/// window_service.dart — управление окном на десктопе (репозиторий, Model-слой).
///
/// За что отвечает файл:
///   Абстракция над окном приложения: полноэкранный режим и выход из игры.
///   На десктопе работает через плагин `window_manager`, на web и мобильных —
///   заглушка [NoopWindowService]. Реализация выбирается условным импортом,
///   чтобы web-сборка не тянула `dart:io`.
///
/// Ключевые элементы:
///   [WindowService]         — интерфейс: [WindowService.supported],
///                             [WindowService.init],
///                             [WindowService.setFullscreen],
///                             [WindowService.quit].
///   [NoopWindowService]     — заглушка для платформ без окна.
///   [windowServiceProvider] — Riverpod-провайдер; в тестах подменяется.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'window_service_stub.dart' if (dart.library.io) 'window_service_io.dart';

/// Управление окном приложения.
abstract class WindowService {
  /// Создаёт сервис.
  const WindowService();

  /// Есть ли у платформы управляемое окно (десктоп). Если `false`, остальные
  /// методы ничего не делают, а View не показывает связанные настройки.
  bool get supported;

  /// Готовит окно: минимальный размер и заголовок. Вызывается один раз из
  /// `main()` до `runApp`.
  Future<void> init();

  /// Включает или выключает полноэкранный режим. Идемпотентен: повторный
  /// вызов с тем же значением ничего не делает.
  Future<void> setFullscreen(bool on);

  /// Закрывает приложение.
  Future<void> quit();
}

/// Заглушка для web и мобильных платформ.
class NoopWindowService extends WindowService {
  /// Создаёт заглушку.
  const NoopWindowService();

  @override
  bool get supported => false;

  @override
  Future<void> init() async {}

  @override
  Future<void> setFullscreen(bool on) async {}

  @override
  Future<void> quit() async {}
}

/// Сервис окна для текущей платформы.
final windowServiceProvider = Provider<WindowService>(
  (ref) => createWindowService(),
);
