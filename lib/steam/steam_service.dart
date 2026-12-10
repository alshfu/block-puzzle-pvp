/// steam_service.dart — интеграция со Steam (репозиторий, Model-слой).
///
/// За что отвечает файл:
///   Абстракция над Steamworks: личность игрока, билет для проверки на нашем
///   сервере, достижения, владение DLC, статус в списке друзей. Остальной код
///   знает только этот интерфейс; реализация на FFI подключается условным
///   импортом, чтобы web-сборка не тянула `dart:ffi`.
///
///   Вне Steam-сборки (`--dart-define=STEAM=true`) и на платформах без
///   поддержки всегда работает [NoopSteamService]: приложение ведёт себя как
///   раньше.
///
/// Ключевые элементы:
///   [SteamService]         — интерфейс.
///   [NoopSteamService]     — заглушка («Steam недоступен»).
///   [steamServiceProvider] — Riverpod-провайдер; `main()` подставляет
///                            инициализированный сервис, тесты — поддельный.
///   [steamAppId], [steamSupporterDlcId] — идентификаторы из флагов сборки.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'steam_service_stub.dart' if (dart.library.ffi) 'steam_service_ffi.dart';

/// AppID игры в Steam (`--dart-define=STEAM_APP_ID=...`). 0 — не задан.
const int steamAppId = int.fromEnvironment('STEAM_APP_ID');

/// AppID платного набора поддержки (`--dart-define=STEAM_SUPPORTER_DLC=...`).
/// 0 — не задан (набор считается некупленным).
const int steamSupporterDlcId = int.fromEnvironment('STEAM_SUPPORTER_DLC');

/// Доступ к Steam. Все методы безопасно вызывать, когда Steam недоступен:
/// они ничего не делают и возвращают «пустые» значения.
abstract class SteamService {
  /// Создаёт сервис.
  const SteamService();

  /// Запущена ли игра из Steam и удалось ли подключиться к клиенту.
  bool get available;

  /// SteamID64 игрока строкой либо `null`.
  String? get steamId;

  /// Имя игрока в Steam либо `null`.
  String? get personaName;

  /// Запрашивает билет сессии для Web API (шестнадцатеричная строка), чтобы
  /// наш сервер проверил личность игрока. `null` — Steam недоступен или
  /// билет не выдан за разумное время.
  Future<String?> webApiTicket();

  /// Открывает достижение с API-именем [apiName] (совпадает с id ачивки в
  /// игре). Повторный вызов для открытого достижения безвреден.
  void unlockAchievement(String apiName);

  /// Владеет ли игрок DLC с идентификатором [dlcAppId].
  bool ownsDlc(int dlcAppId);

  /// Задаёт строку статуса (Rich Presence) с ключом [key].
  void setRichPresence(String key, String value);

  /// Останавливает обработку колбэков и отключается от Steam.
  void dispose();
}

/// Заглушка: Steam недоступен.
class NoopSteamService extends SteamService {
  /// Создаёт заглушку.
  const NoopSteamService();

  @override
  bool get available => false;

  @override
  String? get steamId => null;

  @override
  String? get personaName => null;

  @override
  Future<String?> webApiTicket() async => null;

  @override
  void unlockAchievement(String apiName) {}

  @override
  bool ownsDlc(int dlcAppId) => false;

  @override
  void setRichPresence(String key, String value) {}

  @override
  void dispose() {}
}

/// Сервис Steam для текущей сборки и платформы.
final steamServiceProvider = Provider<SteamService>((ref) {
  final service = createSteamService();
  ref.onDispose(service.dispose);
  return service;
});

/// Куплен ли набор поддержки (DLC). Вне Steam — всегда `false`.
final supporterPackOwnedProvider = Provider<bool>((ref) {
  if (steamSupporterDlcId == 0) return false;
  return ref.watch(steamServiceProvider).ownsDlc(steamSupporterDlcId);
});
