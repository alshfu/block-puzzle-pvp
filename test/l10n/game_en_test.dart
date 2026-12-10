/// game_en_test.dart — экран партии на английском без кириллицы.
///
/// Храповик словаря считает строку переведённой, если она есть в словаре,
/// даже когда место показа забыли обернуть в `tr()`. Этот тест ловит именно
/// такие случаи: рендерит партию (с ботом, вдвоём, аркаду) на английском и
/// проверяет, что на экране нет русских букв — в том числе на паузе.
library;

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

const _en =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

final _cyrillic = RegExp('[А-Яа-яЁё]');

List<String> _russianTexts(WidgetTester tester) {
  final found = <String>[];
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    final s = w.text.toPlainText();
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  for (final w in tester.widgetList<Tooltip>(find.byType(Tooltip))) {
    final s = w.message ?? '';
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  return found.toSet().toList();
}

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  for (final route in ['/game/bot', '/game/hotseat', '/game/arcade']) {
    for (final size in const [Size(390, 844), Size(1440, 900)]) {
      testWidgets('EN без кириллицы: $route ${size.width.toInt()}', (
        tester,
      ) async {
        await pumpApp(
          tester,
          route: route,
          size: size,
          prefsValues: {PrefKeys.settings: _en},
        );
        await settle(tester, 6);
        expect(_russianTexts(tester), isEmpty);

        // Пауза (в аркаде и с ботом открывается по P).
        await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
        await settle(tester, 4);
        expect(_russianTexts(tester), isEmpty, reason: 'оверлей паузы');
        await disposeApp(tester);
      });
    }
  }
}
