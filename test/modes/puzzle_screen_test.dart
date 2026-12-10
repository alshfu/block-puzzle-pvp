/// puzzle_screen_test.dart — виджет-тесты экрана «Силуэты» (кампания + клавиатура).
///
/// Проверяют на настоящем приложении (маршрут `/puzzle`):
///   • уровень проходится ЦЕЛИКОМ с клавиатуры: цифра/Tab — выбор фигуры,
///     R — поворот, стрелки — курсор, Enter/Space — постановка, U — отмена;
///   • курсор не выходит за поле, а постановка «мимо» ничего не ломает;
///   • H показывает подсказку, в тупике — плашку «отмени ход»;
///   • список уровней: главы, замки, общий прогресс; закрытый уровень не
///     запускается; после победы «Следующий» ведёт на доступный уровень;
///   • экран прохождения самого крупного уровня рисуется без ошибок вёрстки
///     на узком телефоне, коротком окне и десктопе.
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/modes/puzzle/puzzle_core.dart';
import 'package:block_duel/modes/puzzle/puzzle_notifier.dart';
import 'package:block_duel/modes/puzzle/puzzle_pack.dart';
import 'package:block_duel/modes/puzzle/puzzle_pieces.dart';
import 'package:block_duel/modes/puzzle/puzzle_state.dart';
import 'package:block_duel/ui/screens/puzzle_screen.dart';
import 'package:block_duel/ui/widgets/puzzle_board_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

/// Текущее состояние прохождения из контейнера приложения.
PuzzleState _state(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(PuzzleScreen)),
).read(puzzleProvider);

/// Курсор-клавиатура, переданный полю.
({int r, int c})? _cursor(WidgetTester tester) =>
    tester.widget<PuzzleBoardView>(find.byType(PuzzleBoardView)).keyboardCursor;

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// Ставит постановку [pl] ТОЛЬКО клавишами: [selectKey] выбирает фигуру, R
/// крутит до нужной ориентации, стрелки ведут курсор к якорю, Enter ставит.
Future<void> _placeByKeyboard(
  WidgetTester tester,
  PuzzlePlacement pl,
  LogicalKeyboardKey selectKey, {
  LogicalKeyboardKey placeKey = LogicalKeyboardKey.enter,
}) async {
  await _key(tester, selectKey);
  expect(_state(tester).selectedPiece?.shapeId, pl.shapeId);
  final target = normalize(pl.cells).toString();
  final os = puzzleOrientations(pl.shapeId);
  final turns = os.indexWhere((o) => o.toString() == target);
  for (int i = 0; i < turns; i++) {
    await _key(tester, LogicalKeyboardKey.keyR);
  }
  final ar = pl.cells.map((c) => c.r).reduce((a, b) => a < b ? a : b);
  final ac = pl.cells.map((c) => c.c).reduce((a, b) => a < b ? a : b);
  var cur = _cursor(tester)!;
  while (cur.r != ar) {
    await _key(
      tester,
      cur.r < ar ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowUp,
    );
    cur = _cursor(tester)!;
  }
  while (cur.c != ac) {
    await _key(
      tester,
      cur.c < ac ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft,
    );
    cur = _cursor(tester)!;
  }
  await _key(tester, placeKey);
}

/// Все уровни решены — открыта вся кампания.
Map<String, Object> get _allSolved => {
  'bd_puzzle_solved': [for (final d in puzzlePack) d.id],
};

void main() {
  testWidgets('уровень проходится целиком с клавиатуры', (tester) async {
    await pumpApp(tester, route: '/puzzle', size: const Size(1280, 800));
    final def = puzzlePack.first;
    await tester.tap(find.text(def.name));
    await settle(tester);
    expect(find.byType(PuzzleBoardView), findsOneWidget);
    expect(
      _cursor(tester),
      isNull,
      reason: 'курсора нет, пока не выбрана фигура',
    );

    // Первая фигура: цифра 1 + Enter.
    await _placeByKeyboard(tester, def.solution[0], LogicalKeyboardKey.digit1);
    expect(_state(tester).placed.length, 1);
    expect(
      _state(tester).placed.single.cells.toSet(),
      def.solution[0].cells.toSet(),
    );

    // U — отмена: фигура вернулась в руку (в конец).
    await _key(tester, LogicalKeyboardKey.keyU);
    expect(_state(tester).placed, isEmpty);
    expect(_state(tester).hand.length, def.pieceCount);

    // Снова ставим её (теперь она вторая в руке → цифра 2), пробелом.
    await _placeByKeyboard(
      tester,
      def.solution[0],
      LogicalKeyboardKey.digit2,
      placeKey: LogicalKeyboardKey.space,
    );
    expect(_state(tester).placed.length, 1);

    // Остальные — через Tab (первая фигура руки).
    for (final pl in def.solution.skip(1)) {
      await _placeByKeyboard(tester, pl, LogicalKeyboardKey.tab);
    }
    await settle(tester);
    expect(_state(tester).solved, isTrue);
    expect(find.text('Силуэт собран!'), findsOneWidget);
    // Первый уровень решён → доступен следующий.
    expect(find.text('Следующий'), findsOneWidget);
    await tester.tap(find.text('Следующий'));
    await settle(tester);
    expect(_state(tester).def.id, puzzlePack[1].id);
    expect(_state(tester).solved, isFalse);
    await disposeApp(tester);
  });

  testWidgets('курсор не выходит за поле; постановка мимо — без эффекта', (
    tester,
  ) async {
    await pumpApp(tester, route: '/puzzle', size: const Size(1280, 800));
    final def = puzzlePack.first;
    await tester.tap(find.text(def.name));
    await settle(tester);
    await _key(tester, LogicalKeyboardKey.digit1);
    expect(_cursor(tester), (r: def.height ~/ 2, c: def.width ~/ 2));
    for (int i = 0; i < 12; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_cursor(tester), (r: def.height - 1, c: def.width - 1));
    // В правом нижнем углу фигура не помещается: Enter ничего не ставит,
    // а призрак (частично за полем) рисуется без ошибок.
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_state(tester).placed, isEmpty);
    expect(tester.takeException(), isNull);
    for (int i = 0; i < 12; i++) {
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(_cursor(tester), (r: 0, c: 0));
    // Esc снимает выбор и прячет курсор; второй Esc — назад к списку.
    await _key(tester, LogicalKeyboardKey.escape);
    expect(_state(tester).selectedPiece, isNull);
    expect(_cursor(tester), isNull);
    await _key(tester, LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(PuzzleBoardView), findsNothing);
    await disposeApp(tester);
  });

  testWidgets('H: подсказка-ход, а в тупике — просьба отменить ход', (
    tester,
  ) async {
    await pumpApp(
      tester,
      route: '/puzzle',
      size: const Size(1280, 800),
      prefsValues: _allSolved,
    );
    // «Гантель»: ищем тупиковую первую постановку перебором через ядро.
    final def = puzzleById('obj-dumbbell')!;
    await tester.tap(find.text(def.name));
    await settle(tester);

    await _key(tester, LogicalKeyboardKey.keyH);
    expect(_state(tester).hintStatus, PuzzleHintStatus.move);
    expect(find.text('Подсвечены фигура и место для неё.'), findsOneWidget);

    PuzzlePlacement? dead;
    final shapeId = _state(tester).hand.first.shapeId;
    search:
    for (final orient in puzzleOrientations(shapeId)) {
      for (final anchor in def.mask) {
        final cells = [
          for (final c in orient) Coord(anchor.r + c.r, anchor.c + c.c),
        ];
        if (!cells.every(def.mask.contains)) continue;
        final pl = PuzzlePlacement(shapeId: shapeId, cells: cells);
        if (puzzleHint(def, [pl]).status == PuzzleHintStatus.deadEnd) {
          dead = pl;
          break search;
        }
      }
    }
    expect(
      dead,
      isNotNull,
      reason: 'у уровня должна быть тупиковая постановка',
    );
    await _placeByKeyboard(tester, dead!, LogicalKeyboardKey.digit1);
    expect(_state(tester).placed.length, 1);
    expect(_state(tester).hintStatus, PuzzleHintStatus.none);

    await _key(tester, LogicalKeyboardKey.keyH);
    expect(_state(tester).hintStatus, PuzzleHintStatus.deadEnd);
    expect(find.textContaining('Тупик'), findsOneWidget);

    await _key(tester, LogicalKeyboardKey.backspace);
    expect(_state(tester).placed, isEmpty);
    expect(find.textContaining('Тупик'), findsNothing);
    await disposeApp(tester);
  });

  testWidgets(
    'список: главы, общий прогресс, закрытый уровень не запускается',
    (tester) async {
      await pumpApp(tester, route: '/puzzle', size: const Size(1280, 800));
      expect(find.text('Решено: 0 / ${puzzlePack.length}'), findsOneWidget);
      expect(
        find.text('Глава 1. ${puzzleChapters.first.title}'),
        findsOneWidget,
      );
      // Третий уровень первой главы закрыт: тап не запускает прохождение.
      await tester.tap(find.text(puzzlePack[2].name));
      await settle(tester);
      expect(find.byType(PuzzleBoardView), findsNothing);
      // Вторая глава закрыта и объясняет почему.
      final second = find.text('Глава 2. ${puzzleChapters[1].title}');
      await tester.scrollUntilVisible(
        second,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(second, findsOneWidget);
      expect(find.textContaining('Откроется, когда в главе 1'), findsWidgets);
      await disposeApp(tester);
    },
  );

  for (final size in const [Size(320, 568), Size(740, 360), Size(1440, 900)]) {
    testWidgets('прохождение крупного уровня без ошибок вёрстки: '
        '${size.width.toInt()}×${size.height.toInt()}', (tester) async {
      final errors = await collectRenderErrors(() async {
        await pumpApp(
          tester,
          route: '/puzzle',
          size: size,
          prefsValues: _allSolved,
        );
        // Самые широкие/высокие/многофигурные уровни, в порядке кампании: список
        // после возврата остаётся на прежнем месте, крутим только вниз.
        for (final id in ['obj-helicopter', 'obj-shuttle', 'obj-android']) {
          final name = find.text(puzzleById(id)!.name);
          await tester.scrollUntilVisible(
            name,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.ensureVisible(name);
          await tester.pump();
          await tester.tap(name);
          await settle(tester);
          expect(find.byType(PuzzleBoardView), findsOneWidget);
          await _key(tester, LogicalKeyboardKey.digit1);
          await _key(tester, LogicalKeyboardKey.keyH);
          await settle(tester, 2);
          await _key(tester, LogicalKeyboardKey.escape);
          await _key(tester, LogicalKeyboardKey.escape);
          await settle(tester);
        }
        await disposeApp(tester);
      });
      expect(errors, isEmpty, reason: errors.join('\n'));
    });
  }
}
