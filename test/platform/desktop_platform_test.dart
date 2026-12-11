/// desktop_platform_test.dart — тесты платформенного слоя (десктоп / Steam).
///
/// За что отвечает файл:
///   Фиксирует поведение `lib/platform/`: какие возможности видны на какой
///   платформе, запасные шрифты с кириллицей, дефолт сервера матчей и то, что
///   настройки показывают раздел «Окно» только при управляемом окне.
///
/// Тесты:
///   - флаги возможностей на телефоне и на десктопе;
///   - `cyrillicFallbackFor` даёт бандленный шрифт для каждой темы;
///   - `Settings.fullscreen` переживает сериализацию, старые сохранения
///     читаются с дефолтом;
///   - debug-сборка по умолчанию ходит на локальный сервер;
///   - тумблер «Полный экран» виден только при `WindowService.supported`
///     и доходит до сервиса окна.
library;

import 'package:block_duel/online/party_host.dart';
import 'package:block_duel/platform/build_flags.dart';
import 'package:block_duel/platform/window_service.dart';
import 'package:block_duel/platform/window_service_io.dart';
import 'package:block_duel/settings/settings.dart';
import 'package:block_duel/ui/design_tokens.dart';
import 'package:block_duel/ui/router.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

/// Поддельный сервис окна: «десктоп» без плагина, запоминает команды.
class _FakeWindow extends WindowService {
  final List<bool> fullscreenCalls = [];
  int quits = 0;

  @override
  bool get supported => true;

  @override
  Future<void> init() async {}

  @override
  Future<void> setFullscreen(bool on) async {
    if (fullscreenCalls.isNotEmpty && fullscreenCalls.last == on) return;
    fullscreenCalls.add(on);
  }

  @override
  Future<void> quit() async => quits++;
}

void main() {
  group('флаги возможностей', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('телефон: вибрация, push и оценка в сторе доступны', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(isDesktopNative, isFalse);
      expect(supportsHaptics, isTrue);
      expect(supportsPushSettings, isTrue);
      expect(supportsStoreRating, isTrue);
    });

    test('десктоп: мобильные возможности скрыты', () {
      for (final p in [
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      ]) {
        debugDefaultTargetPlatformOverride = p;
        expect(isDesktopNative, isTrue, reason: '$p');
        expect(supportsHaptics, isFalse, reason: '$p');
        expect(supportsPushSettings, isFalse, reason: '$p');
        expect(supportsStoreRating, isFalse, reason: '$p');
      }
    });

    test('обычная сборка (без STEAM) ничего игрового не прячет', () {
      expect(steamBuild, isFalse);
      expect(showsRealMoneyPacks, isTrue);
      expect(showsShowcaseMode, isTrue);
      expect(showsCloudAccount, isTrue);
    });
  });

  test('у каждой темы есть бандленный шрифт с кириллицей', () {
    const bundledCyrillic = {'Onest', 'Nunito', 'Oswald'};
    for (final theme in [neutralTheme, candyTheme, nightTheme]) {
      final fallback = cyrillicFallbackFor(theme.fontDisplay);
      expect(fallback, isNotEmpty);
      expect(bundledCyrillic.containsAll(fallback), isTrue);
      expect(
        buildThemeData(theme).textTheme.bodyMedium!.fontFamilyFallback,
        fallback,
      );
    }
  });

  test('Settings.fullscreen сериализуется; старые сохранения — false', () {
    final on = Settings.initial.copyWith(fullscreen: true);
    expect(Settings.fromJson(on.toJson()).fullscreen, isTrue);
    final legacy = Settings.initial.toJson()..remove('fullscreen');
    expect(Settings.fromJson(legacy).fullscreen, isFalse);
  });

  test('состав режимов: в Steam только релизные, вне Steam все', () {
    for (final m in ['bot', 'hotseat', 'arcade', 'puzzle', 'tutorial']) {
      expect(isModeInRelease(m, steam: true), isTrue, reason: m);
    }
    for (final m in steamHiddenModes) {
      expect(isModeInRelease(m, steam: true), isFalse, reason: m);
      expect(isModeInRelease(m, steam: false), isTrue, reason: m);
    }
  });

  test('скрытые режимы недоступны и по прямому адресу', () {
    for (final r in steamBlockedRoutes) {
      expect(releaseRedirect(r, steam: true), '/', reason: r);
      expect(releaseRedirect(r, steam: false), isNull, reason: r);
    }
    expect(releaseRedirect('/showcase?host=k', steam: true), '/');
    expect(releaseRedirect('/memory/x', steam: true), '/');
    for (final r in ['/', '/puzzle', '/game/bot', '/online', '/settings']) {
      expect(releaseRedirect(r, steam: true), isNull, reason: r);
    }
  });

  test('размер окна: разбор сохранённого значения', () {
    expect(parseWindowSize('1280,800'), const Size(1280, 800));
    expect(parseWindowSize(null), isNull);
    expect(parseWindowSize('мусор'), isNull);
    expect(parseWindowSize('1280'), isNull);
    expect(parseWindowSize('100,100'), isNull, reason: 'меньше минимума');
    expect(parseWindowSize('99999,800'), isNull);
  });

  test('debug-сборка по умолчанию ходит на локальный сервер без TLS', () {
    expect(partyHost, devPartyHost);
    expect(partyTls, isFalse);
  });

  testWidgets('без управляемого окна раздела «Окно» и выхода нет', (
    tester,
  ) async {
    await pumpApp(tester, route: '/', size: const Size(1440, 900));
    expect(find.text('Выйти из игры'), findsNothing);
    appRouter.go('/settings');
    await settle(tester, 10);
    await tester.tap(find.text('Вид'));
    await settle(tester);
    expect(find.textContaining('Полный экран'), findsNothing);
    await disposeApp(tester);
  });

  testWidgets('десктоп: тумблер и F11 переключают полный экран, выход есть', (
    tester,
  ) async {
    final window = _FakeWindow();
    await pumpApp(
      tester,
      route: '/',
      size: const Size(1440, 900),
      window: window,
    );
    expect(window.fullscreenCalls, [false]);

    expect(find.text('Выйти из игры'), findsOneWidget);
    await tester.tap(find.text('Выйти из игры'));
    expect(window.quits, 1);

    appRouter.go('/settings');
    await settle(tester, 10);
    await tester.tap(find.text('Вид'));
    await settle(tester);
    final toggle = find.textContaining('Полный экран');
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await settle(tester);
    expect(window.fullscreenCalls, [false, true]);

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await settle(tester);
    expect(window.fullscreenCalls, [false, true, false]);

    await disposeApp(tester);
  });
}
