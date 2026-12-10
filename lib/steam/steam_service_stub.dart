/// steam_service_stub.dart — фабрика сервиса Steam для платформ без FFI (web).
///
/// За что отвечает файл:
///   На web Steamworks недоступен — возвращает [NoopSteamService]. Выбирается
///   условным импортом в `steam_service.dart`.
library;

import 'steam_service.dart';

/// Создаёт сервис Steam: без FFI — всегда заглушка.
SteamService createSteamService() => const NoopSteamService();
