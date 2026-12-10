/// main_ui_en_test.dart — основные экраны на английском без русского текста.
///
/// За что отвечает файл:
///   Сквозная проверка перевода: главное меню (широкая и узкая раскладка,
///   со списком режимов), настройка матча, статистика, профиль, конструктор
///   тем, онлайн-лобби и таблица лидеров открываются с языком `en`, и ни один
///   видимый текст ([Text] / [RichText]) не содержит кириллицы.
///
/// Ключевые элементы:
///   [_cyrillicTexts] — видимые строки экрана с кириллицей;
///   [_allowed]       — строки, перевод которых живёт вне проверяемой области
///                      (с пояснением у каждой).
library;

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

/// Настройки теста: тихо, без анимаций, английский язык.
const String _quietEn =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

/// Десктопное окно (основная раскладка Steam-сборки).
const Size _desktop = Size(1440, 900);

/// Узкое окно: у меню отдельная одноколоночная раскладка.
const Size _narrow = Size(390, 844);

final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');

/// Строки, которые приходят из файлов вне области этого перевода и не могут
/// быть переведены в месте показа.
const Set<String> _allowed = {
  // Ник по умолчанию задаётся в `lib/profile/profile.dart` и сохраняется как
  // пользовательские данные — переводится там, где создаётся профиль.
  'Игрок',
};

/// Видимые строки текущего экрана, в которых осталась кириллица.
List<String> _cyrillicTexts(WidgetTester tester) {
  final found = <String>{};
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    final s = w.text.toPlainText();
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  return found
      .where((s) => _cyrillic.hasMatch(_allowed.fold(s, _strip)))
      .toList();
}

/// Убирает из [text] разрешённую строку [allowed].
String _strip(String text, String allowed) => text.replaceAll(allowed, '');

/// Открывает [route] на английском в окне [size].
Future<void> _open(WidgetTester tester, String route, Size size) => pumpApp(
  tester,
  route: route,
  size: size,
  prefsValues: {PrefKeys.settings: _quietEn},
);

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  for (final route in const [
    '/setup/bot',
    '/setup/hotseat',
    '/stats',
    '/profile',
    '/theme-builder',
    '/online',
    '/leaderboard',
  ]) {
    testWidgets('en: на экране $route нет русского текста', (tester) async {
      await _open(tester, route, _desktop);
      expect(currentLanguage, AppLanguage.en);
      expect(_cyrillicTexts(tester), isEmpty);
      await disposeApp(tester);
    });
  }

  for (final size in const [_desktop, _narrow]) {
    testWidgets('en: главное меню ${size.width.toInt()}×'
        '${size.height.toInt()} — и hero, и список режимов', (tester) async {
      await _open(tester, '/', size);
      expect(currentLanguage, AppLanguage.en);
      expect(_cyrillicTexts(tester), isEmpty);

      // Раскрываем список режимов (в широкой раскладке он может быть открыт).
      final play = find.byKey(const Key('menu-play'));
      if (play.evaluate().isNotEmpty) {
        await tester.tap(play.first);
        await settle(tester);
      }
      expect(find.text('Vs Bot'), findsWidgets);
      expect(_cyrillicTexts(tester), isEmpty);
      await disposeApp(tester);
    });
  }

  testWidgets('en: строки меню и настройки переведены, а не пропали', (
    tester,
  ) async {
    await _open(tester, '/setup/bot', _desktop);
    expect(find.text('Match Setup'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Hard'), findsOneWidget);
    await disposeApp(tester);
  });
}
