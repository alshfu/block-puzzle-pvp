/// window_service_stub.dart — фабрика сервиса окна для web (без `dart:io`).
///
/// За что отвечает файл:
///   На web окна приложения нет — возвращает [NoopWindowService]. Выбирается
///   условным импортом в `window_service.dart`.
library;

import 'window_service.dart';

/// Создаёт сервис окна: на web — всегда заглушка.
WindowService createWindowService() => const NoopWindowService();
