/// puzzle_en_test.dart — режим «Силуэты» на английском без кириллицы.
///
/// За что отвечает файл:
///   Открывает `/puzzle` с языком интерфейса `en` на телефоне и десктопе и
///   проверяет, что ни один видимый текст (`Text`, `RichText`, подсказки
///   `Tooltip`) не содержит кириллицы: список уровней (с прокруткой по
///   главам), прохождение первого уровня и плашка подсказки.
///
///   Оверлей победы в виджет-тесте не доигрывается — его строки закрывают
///   статические проверки: все русские литералы файлов режима имеют перевод,
///   у каждой главы и каждого уровня кампании есть английское название.
///
/// Ключевые элементы:
///   [_cyrillicTexts] — видимые строки с кириллицей в текущем дереве;
///   [_pumpEn]        — запуск приложения на `/puzzle` с языком `en`.
library;

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/modes/puzzle/puzzle_pack.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/widgets/puzzle_board_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tools/l10n_scan.dart';
import '../invariants/support.dart';

/// Настройки: тихо, без декоративных анимаций, язык — английский.
const String _enSettings =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

/// Окна: телефон и десктоп (на десктопе у прохождения боковая раскладка).
const Map<String, Size> _viewports = {
  'телефон 390×844': Size(390, 844),
  'десктоп 1440×900': Size(1440, 900),
};

/// Файлы режима, строки которых обязаны иметь перевод.
const List<String> _puzzleSources = [
  'lib/modes/puzzle/',
  'lib/ui/screens/puzzle_screen.dart',
  'lib/ui/widgets/puzzle_board_view.dart',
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

/// Запускает приложение на `/puzzle` с английским языком.
Future<void> _pumpEn(WidgetTester tester, Size size) async {
  await pumpApp(
    tester,
    route: '/puzzle',
    size: size,
    prefsValues: {PrefKeys.settings: _enSettings},
  );
  expect(currentLanguage, AppLanguage.en, reason: 'язык не переключился');
}

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  test('все русские строки режима «Силуэты» имеют английский перевод', () {
    final bad = scanRussianLiterals()
        .where((l) => _puzzleSources.any(l.file.startsWith))
        .where((l) => l.untranslated)
        .map((l) => '${l.file}:${l.line}: ${l.value}')
        .toList();
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('у каждой главы и каждого уровня есть английское название', () {
    final missing = <String>[
      for (final ch in puzzleChapters) ...[
        if (translationFor(ch.title, AppLanguage.en) == null) ch.title,
        if (translationFor(ch.subtitle, AppLanguage.en) == null) ch.subtitle,
      ],
      for (final def in puzzlePack)
        if (translationFor(def.name, AppLanguage.en) == null)
          '${def.id}: ${def.name}',
    ];
    expect(puzzleChapters.length, 8);
    expect(puzzlePack.length, 64);
    expect(missing, isEmpty, reason: missing.join('\n'));

    // Названия уровней различимы и в переводе (иначе два «Cat» в списке).
    final names = [
      for (final def in puzzlePack) translationFor(def.name, AppLanguage.en),
    ];
    expect(names.toSet().length, names.length, reason: 'повтор названия');
  });

  test('подстановки и числовые формы дают английский текст', () {
    currentLanguage = AppLanguage.en;
    expect(
      tr('Решено: {solved} / {total}', {'solved': 3, 'total': 64}),
      'Solved: 3 / 64',
    );
    expect(
      tr('Глава {n}. {title}', {'n': 2, 'title': tr('Зигзаги')}),
      'Chapter 2. Zigzags',
    );
    expect(
      tr('Откроется, когда в главе {chapter} будет решено ещё {n}', {
        'chapter': 1,
        'n': 4,
      }),
      'Unlocks after 4 more solved in chapter 1',
    );
    expect(tr('{name}, закрыт', {'name': tr('Крест')}), 'Cross, locked');
    expect(
      tr('{time}   ходы {moves}/{budget}', {
        'time': '0:07',
        'moves': 2,
        'budget': 6,
      }),
      '0:07   moves 2/6',
    );
    // Оверлей победы (в виджет-тесте не доигрывается).
    expect(tr('Силуэт собран!'), 'Silhouette complete!');
    expect(
      tr('Счёт: {score}   ·   Время: {time}', {'score': 120, 'time': '1:05'}),
      'Score: 120   ·   Time: 1:05',
    );
    expect(tr('Следующий'), 'Next level');
    expect(tr('К списку'), 'Level list');
    // Исходы подсказки, которые не встречаются на первом ходу.
    expect(
      tr('Тупик: из этой позиции силуэт не собрать. Отмени последний ход.'),
      startsWith('Dead end'),
    );
    expect(
      tr('Не удалось быстро найти решение. Попробуй отменить ход.'),
      'No solution found in time. Try undoing a move.',
    );
  });

  for (final vp in _viewports.entries) {
    testWidgets('английский, ${vp.key}: список, уровень, подсказка', (
      tester,
    ) async {
      await _pumpEn(tester, vp.value);

      // Список уровней: шапка, сводка, первая глава.
      expect(find.text('Silhouettes'), findsOneWidget);
      expect(find.text('Solved: 0 / ${puzzlePack.length}'), findsOneWidget);
      expect(find.text('Chapter 1. First Steps'), findsOneWidget);
      expect(find.text('Pennant'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);

      // Вниз по главам: закрытые главы объясняют условие открытия.
      final list = find.byType(Scrollable).first;
      for (int i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, -500));
        await settle(tester, 2);
        expect(_cyrillicTexts(tester), isEmpty);
      }
      expect(find.textContaining('Unlocks after'), findsWidgets);
      expect(find.text('Chapter 8. Finale'), findsOneWidget);
      for (int i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, 500));
        await settle(tester, 2);
      }

      // Прохождение первого уровня.
      await tester.tap(find.text('Pennant'));
      await settle(tester, 6);
      expect(find.byType(PuzzleBoardView), findsOneWidget);
      expect(find.text('Pennant'), findsOneWidget);
      expect(find.text('Rotate'), findsOneWidget);
      expect(find.text('Undo'), findsOneWidget);
      expect(find.text('Hint'), findsOneWidget);
      expect(find.textContaining('Pieces ('), findsOneWidget);
      expect(find.textContaining('moves 0/'), findsOneWidget);
      expect(find.textContaining('Keys: 1–9'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);

      // Подсказка (клавиша H — кнопка на телефоне может быть ниже экрана).
      await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
      await settle(tester, 4);
      expect(
        find.text('The piece and its spot are highlighted.'),
        findsOneWidget,
      );
      expect(_cyrillicTexts(tester), isEmpty);
      await disposeApp(tester);
    });
  }
}
