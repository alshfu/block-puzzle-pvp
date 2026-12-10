/// modes_en_test.dart — дополнительные режимы на английском без кириллицы.
///
/// За что отвечает файл:
///   Открывает экраны режимов-платформы (`/coop`, `/match3`, `/memory`,
///   `/memory-duel`) с языком интерфейса `en` на телефоне и десктопе и
///   проверяет, что ни один видимый текст (`Text`, `RichText`, подсказки
///   `Tooltip`) не содержит кириллицы. Режимы с фазами проходятся целиком:
///   «Память: соло» — выбор уровня → показ → сборка → итог; дуэль на память —
///   оба раунда до итогового экрана.
///
///   Экраны итога Co-op Blocks и Match-3 (оверлей после конца партии) до
///   конца не доигрываются — их строки закрывает статическая проверка: все
///   русские литералы файлов режимов имеют перевод.
///
/// Ключевые элементы:
///   [_cyrillicTexts] — видимые строки с кириллицей в текущем дереве;
///   [_pumpEn]        — запуск приложения на маршруте с языком `en`;
///   [_tapText]       — нажатие на виджет с текстом + ожидание перехода.
library;

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tools/l10n_scan.dart';
import '../invariants/support.dart';

/// Настройки: тихо, без декоративных анимаций, язык — английский.
const String _enSettings =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

/// Окна: телефон и десктоп (на десктопе у режимов боковая раскладка).
const Map<String, Size> _viewports = {
  'телефон 390×844': Size(390, 844),
  'десктоп 1440×900': Size(1440, 900),
};

/// Файлы и каталоги режимов, строки которых обязаны иметь перевод.
const List<String> _modeSources = [
  'lib/ui/screens/coop_screen.dart',
  'lib/ui/screens/match3_screen.dart',
  'lib/ui/screens/memory_solo_screen.dart',
  'lib/ui/screens/memory_duel_screen.dart',
  'lib/ui/widgets/coop_board_view.dart',
  'lib/ui/widgets/match3_board_view.dart',
  'lib/modes/coop/',
  'lib/modes/match3/',
  'lib/modes/memory_solo/',
  'lib/modes/memory_duel/',
  'lib/modes/ladder/',
];

final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');

/// Видимые строки текущего дерева, в которых есть кириллица.
List<String> _cyrillicTexts(WidgetTester tester) {
  final texts = <String>[
    for (final w in tester.widgetList<Text>(find.byType(Text)))
      w.data ?? w.textSpan?.toPlainText() ?? '',
    for (final w in tester.widgetList<RichText>(find.byType(RichText)))
      w.text.toPlainText(),
    for (final w in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      w.message ?? w.richMessage?.toPlainText() ?? '',
  ];
  return texts.where(_cyrillic.hasMatch).toSet().toList();
}

/// Запускает приложение на маршруте [route] с английским языком.
Future<void> _pumpEn(WidgetTester tester, String route, Size size) async {
  await pumpApp(
    tester,
    route: route,
    size: size,
    prefsValues: {PrefKeys.settings: _enSettings},
  );
  expect(currentLanguage, AppLanguage.en, reason: 'язык не переключился');
  expect(find.byType(Text), findsWidgets, reason: 'экран $route пуст');
}

/// Нажимает на виджет с текстом [text] и ждёт конца смены фазы.
Future<void> _tapText(WidgetTester tester, String text) async {
  expect(find.text(text), findsWidgets, reason: 'нет кнопки «$text»');
  await tester.tap(find.text(text).first);
  await settle(tester, 6);
}

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  test('все русские строки режимов имеют английский перевод', () {
    final bad = scanRussianLiterals()
        .where((l) => _modeSources.any(l.file.startsWith))
        .where((l) => l.untranslated)
        .map((l) => '${l.file}:${l.line}: ${l.value}')
        .toList();
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('числовые формы и подстановки дают английский текст', () {
    currentLanguage = AppLanguage.en;
    String pieces(int n) =>
        '$n ${plural(n, one: 'фигура', few: 'фигуры', many: 'фигур')}';
    expect(pieces(1), '1 piece');
    expect(pieces(3), '3 pieces');
    expect(pieces(12), '12 pieces');
    expect(
      tr('{name} победил', {
        'name': tr('Игрок {n}', {'n': 2}),
      }),
      'Player 2 wins',
    );
    expect(
      tr('Ход: Игрок {n} · осталось ходов: {left}', {'n': 1, 'left': 7}),
      'Turn: Player 1 · moves left: 7',
    );
    // Экраны итога Co-op Blocks / Match-3 (в виджет-тестах не доигрываются).
    expect(tr('Счёт {score}', {'score': '12 : 9'}), 'Score 12 : 9');
    expect(tr('Ничья!'), 'Draw!');
    expect(tr('Ещё раз'), 'Play again');
    expect(tr('Партия завершена'), 'Game over');
    // Имена игроков Co-op хранятся в состоянии на русском.
    expect(tr('Игрок 1'), 'Player 1');
  });

  for (final vp in _viewports.entries) {
    group('английский, ${vp.key}:', () {
      testWidgets('Co-op Blocks — без кириллицы', (tester) async {
        await _pumpEn(tester, '/coop', vp.value);
        expect(find.text('Co-op Blocks'), findsOneWidget);
        expect(find.text('Player 1'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);
        await disposeApp(tester);
      });

      testWidgets('Match-3 — без кириллицы', (tester) async {
        await _pumpEn(tester, '/match3', vp.value);
        expect(find.text('Player 2'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);
        await disposeApp(tester);
      });

      testWidgets('Память: соло — все фазы без кириллицы', (tester) async {
        await _pumpEn(tester, '/memory', vp.value);
        // Выбор уровня.
        expect(find.text('Memory: Solo'), findsOneWidget);
        expect(find.textContaining('3 pieces'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);

        // Показ раскладки.
        await _tapText(tester, 'Warm-up');
        expect(find.text('Memorize the layout'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);

        // Сборка по памяти (показ уровня «Разминка» длится 3 с).
        await tester.pump(const Duration(seconds: 4));
        await settle(tester, 6);
        expect(find.text('Rebuild from memory'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);

        // Итог.
        await _tapText(tester, 'Done');
        expect(find.text('Target layout:'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);
        await disposeApp(tester);
      });

      testWidgets('Дуэль на память — оба раунда без кириллицы', (tester) async {
        await _pumpEn(tester, '/memory-duel', vp.value);
        for (int round = 0; round < 2; round++) {
          // Заставка расстановки.
          expect(find.textContaining('Round ${round + 1}.'), findsOneWidget);
          expect(_cyrillicTexts(tester), isEmpty);

          // Расстановка.
          await _tapText(tester, 'Ready to arrange');
          expect(find.textContaining('Pieces left: 6'), findsOneWidget);
          expect(_cyrillicTexts(tester), isEmpty);

          // Заставка запоминания.
          await _tapText(tester, 'Done');
          expect(find.textContaining('for 5 seconds'), findsOneWidget);
          expect(_cyrillicTexts(tester), isEmpty);

          // Показ раскладки.
          await _tapText(tester, 'Show layout');
          expect(find.text('Memorize!'), findsOneWidget);
          expect(_cyrillicTexts(tester), isEmpty);

          // Воспроизведение (показ длится 5 с).
          await tester.pump(const Duration(seconds: 6));
          await settle(tester, 6);
          expect(find.textContaining('repeat the layout'), findsWidgets);
          expect(_cyrillicTexts(tester), isEmpty);

          // Итог раунда.
          await _tapText(tester, 'Done');
          expect(find.textContaining('cells)'), findsOneWidget);
          expect(_cyrillicTexts(tester), isEmpty);
          await _tapText(
            tester,
            round == 0 ? 'Next — swap roles' : 'Show results',
          );
        }
        // Итог дуэли.
        expect(find.text('Play again'), findsOneWidget);
        expect(_cyrillicTexts(tester), isEmpty);
        await disposeApp(tester);
      });
    });
  }
}
