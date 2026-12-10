/// steam_service_test.dart — тесты слоя интеграции со Steam.
///
/// За что отвечает файл:
///   Проверяет поведение вокруг [SteamService] без настоящего Steam:
///   заглушка безопасна, разблокировка ачивки дублируется в Steam, уже
///   открытые ачивки отправляются при старте, владение DLC читается из
///   сервиса. Сама FFI-реализация здесь не проверяется — ей нужен клиент
///   Steam.
library;

import 'package:block_duel/achievements/achievements_controller.dart';
import 'package:block_duel/platform/build_flags.dart';
import 'package:block_duel/steam/steam_service.dart';
import 'package:block_duel/steam/steam_service_stub.dart'
    if (dart.library.ffi) 'package:block_duel/steam/steam_service_ffi.dart';
import 'package:block_duel/steam/steam_sync.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/theme/custom_themes_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Поддельный Steam: запоминает вызовы.
class _FakeSteam extends SteamService {
  final List<String> unlocked = [];
  final Map<String, String> presence = {};
  final Set<int> dlc;

  _FakeSteam({this.dlc = const {}});

  @override
  bool get available => true;

  @override
  String? get steamId => '76561198000000001';

  @override
  String? get personaName => 'Tester';

  @override
  Future<String?> webApiTicket() async => 'deadbeef';

  @override
  void unlockAchievement(String apiName) => unlocked.add(apiName);

  @override
  bool ownsDlc(int dlcAppId) => dlc.contains(dlcAppId);

  @override
  void setRichPresence(String key, String value) => presence[key] = value;

  @override
  void dispose() {}
}

Future<ProviderContainer> _container(SteamService steam) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      steamServiceProvider.overrideWithValue(steam),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('обычная сборка: фабрика даёт заглушку, она безопасна', () async {
    expect(steamBuild, isFalse);
    final steam = createSteamService();
    expect(steam.available, isFalse);
    expect(steam.steamId, isNull);
    expect(await steam.webApiTicket(), isNull);
    expect(steam.ownsDlc(1), isFalse);
    steam.unlockAchievement('x');
    steam.setRichPresence('status', 'x');
    steam.dispose();
  });

  test('ачивки из облака дублируются в Steam, повторно — нет', () async {
    final steam = _FakeSteam();
    final c = await _container(steam);
    final ctrl = c.read(achievementsControllerProvider.notifier);
    final id = ctrl.unlocked.isEmpty ? 'on_w_10' : ctrl.unlocked.first;
    ctrl.mergeUnlocked({'on_w_10', 'on_w_50'});
    expect(steam.unlocked.toSet(), {'on_w_10', 'on_w_50'});
    steam.unlocked.clear();
    ctrl.mergeUnlocked({'on_w_10'});
    expect(steam.unlocked, isEmpty, reason: 'уже открыта: $id');
  });

  test('старт: уже открытые ачивки уходят в Steam, статус выставлен', () async {
    final steam = _FakeSteam();
    final c = await _container(const NoopSteamService());
    c.read(achievementsControllerProvider.notifier).mergeUnlocked({'on_w_10'});
    final prefs = c.read(sharedPreferencesProvider);

    final c2 = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        steamServiceProvider.overrideWithValue(steam),
      ],
    );
    addTearDown(c2.dispose);
    expect(c2.read(steamStartupSyncProvider), isTrue);
    expect(steam.unlocked, contains('on_w_10'));
    expect(steam.presence['status'], isNotEmpty);
  });

  test('без Steam стартовая синхронизация ничего не делает', () async {
    final c = await _container(const NoopSteamService());
    expect(c.read(steamStartupSyncProvider), isFalse);
  });

  test(
    'набор поддержки: без AppID DLC в сборке считается некупленным',
    () async {
      final c = await _container(_FakeSteam(dlc: {123}));
      expect(steamSupporterDlcId, 0);
      expect(c.read(supporterPackOwnedProvider), isFalse);
    },
  );

  test('набор поддержки открывает конструктор тем без кристаллов', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ProviderContainer make(bool owned) {
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          supporterPackOwnedProvider.overrideWithValue(owned),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    expect(make(false).read(customThemesControllerProvider).unlocked, isFalse);
    expect(make(true).read(customThemesControllerProvider).unlocked, isTrue);
    expect(
      prefs.getString(PrefKeys.themeBuilderUnlocked),
      isNull,
      reason: 'владение DLC не записывается как покупка за кристаллы',
    );
  });
}
