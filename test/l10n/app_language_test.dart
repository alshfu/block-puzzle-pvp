/// app_language_test.dart — язык приложения следует настройке и системе.
///
/// За что отвечает файл:
///   Сквозная проверка: `BlockDuelApp` выставляет [currentLanguage] из
///   настройки `language` и языка системы, а переведённая строка реально
///   меняется на экране.
library;

import 'dart:ui';

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

const String _quietEn =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';
const String _quietSystem =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"system"}';

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  testWidgets('настройка en включает английский', (tester) async {
    await pumpApp(
      tester,
      route: '/',
      prefsValues: {PrefKeys.settings: _quietEn},
    );
    expect(currentLanguage, AppLanguage.en);
    await disposeApp(tester);
  });

  testWidgets('переключатель языка в настройках меняет язык сразу', (
    tester,
  ) async {
    await pumpApp(tester, route: '/settings', size: const Size(1440, 900));
    expect(currentLanguage, AppLanguage.ru);
    await tester.tap(find.text('Вид'));
    await settle(tester);
    expect(find.text('Как в системе'), findsOneWidget);
    await tester.ensureVisible(find.text('English'));
    await tester.tap(find.text('English'));
    await settle(tester, 6);
    expect(currentLanguage, AppLanguage.en);
    expect(find.text('System'), findsOneWidget);
    await disposeApp(tester);
  });

  testWidgets('system: русская система → русский', (tester) async {
    await pumpApp(
      tester,
      route: '/',
      prefsValues: {PrefKeys.settings: _quietSystem},
    );
    expect(currentLanguage, AppLanguage.ru);
    await disposeApp(tester);
  });

  testWidgets('system: нерусская система → английский', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('de');
    addTearDown(
      () => tester.platformDispatcher.localeTestValue = const Locale('ru'),
    );
    await pumpApp(
      tester,
      route: '/',
      prefsValues: {PrefKeys.settings: _quietSystem},
    );
    expect(currentLanguage, AppLanguage.en);
    await disposeApp(tester);
  });
}
