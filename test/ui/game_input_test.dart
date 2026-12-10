/// game_input_test.dart — модульные тесты слоя ввода (`lib/ui/input/`).
///
/// За что отвечает файл:
///   Проверяет «кирпичики» десктопного ввода по отдельности, без экрана:
///     • [gameKeyActionFor] — таблица раскладки клавиатуры;
///     • [BoardCursor] — единая целевая клетка (последнее устройство побеждает,
///       уход указателя, смещение захвата при перетаскивании);
///     • [flipRotateSteps] — отражение через шаги поворота;
///     • [grabbedCell] — какую клетку фигуры схватили в слоте руки;
///     • [PieceMouseShortcuts] — колесо (с защитой от потока тачпада), правая
///       и средняя кнопки, Shift-варианты, выключенное состояние.
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_state.dart';
import 'package:block_duel/ui/input/board_cursor.dart';
import 'package:block_duel/ui/input/game_input.dart';
import 'package:block_duel/ui/input/piece_mouse_shortcuts.dart';
import 'package:block_duel/ui/widgets/hand_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Партия с одной фигурой [type] в руке, выбранной в ориентации [orient].
GameState _stateWith(PieceType type, {int orient = 0, RuleConfig? cfg}) {
  final piece = PieceInstance(
    id: 'p',
    type: type,
    cells: normalize(baseShapes[type]!),
  );
  return GameState(
    board: emptyBoard(),
    players: [
      PlayerState(score: 0, combo: 0, hand: [piece], name: 'A'),
      const PlayerState(score: 0, combo: 0, hand: [], name: 'B'),
    ],
    current: 0,
    round: 0,
    gameOver: false,
    winner: null,
    selectedPieceId: 'p',
    orientIndex: orient,
    turnLimit: double.infinity,
    turnRemaining: double.infinity,
    cfg: cfg ?? defaultConfig,
  );
}

Set<String> _keys(List<Coord> cells) => {
  for (final c in cells) '${c.r},${c.c}',
};

void main() {
  group('gameKeyActionFor', () {
    test('полная раскладка', () {
      const k = LogicalKeyboardKey.digit1;
      expect(gameKeyActionFor(k), GameKeyAction.select1);
      expect(
        gameKeyActionFor(LogicalKeyboardKey.numpad3),
        GameKeyAction.select3,
      );
      expect(gameKeyActionFor(LogicalKeyboardKey.tab), GameKeyAction.nextPiece);
      expect(
        gameKeyActionFor(LogicalKeyboardKey.tab, shift: true),
        GameKeyAction.prevPiece,
      );
      expect(gameKeyActionFor(LogicalKeyboardKey.keyR), GameKeyAction.rotate);
      expect(gameKeyActionFor(LogicalKeyboardKey.keyF), GameKeyAction.flip);
      expect(gameKeyActionFor(LogicalKeyboardKey.arrowUp), GameKeyAction.up);
      expect(gameKeyActionFor(LogicalKeyboardKey.keyS), GameKeyAction.down);
      expect(gameKeyActionFor(LogicalKeyboardKey.keyA), GameKeyAction.left);
      expect(gameKeyActionFor(LogicalKeyboardKey.keyD), GameKeyAction.right);
      expect(gameKeyActionFor(LogicalKeyboardKey.space), GameKeyAction.confirm);
      expect(
        gameKeyActionFor(LogicalKeyboardKey.numpadEnter),
        GameKeyAction.confirm,
      );
      expect(gameKeyActionFor(LogicalKeyboardKey.escape), GameKeyAction.cancel);
      expect(gameKeyActionFor(LogicalKeyboardKey.keyP), GameKeyAction.pause);
      expect(gameKeyActionFor(LogicalKeyboardKey.keyZ), isNull);
    });

    test('слоты и шаги', () {
      expect(GameKeyAction.select2.slot, 1);
      expect(GameKeyAction.rotate.slot, isNull);
      expect(GameKeyAction.left.step, (dr: 0, dc: -1));
      expect(GameKeyAction.confirm.step, isNull);
    });
  });

  group('BoardCursor', () {
    test(
      'побеждает последнее устройство; уход указателя возвращает клавиатуру',
      () {
        final c = BoardCursor();
        var notified = 0;
        c.addListener(() => notified++);
        expect(c.target, isNull);

        c.ensureKeyboard();
        expect(c.target, (r: 4, c: 4));

        c.pointerAt((r: 1, c: 7));
        expect(c.target, (r: 1, c: 7), reason: 'мышь двинулась последней');
        expect(c.pointerTarget, (r: 1, c: 7));

        c.moveKeyboard(0, 1);
        expect(c.target, (r: 1, c: 8), reason: 'стрелка — от призрака мыши');
        expect(c.pointerTarget, isNull, reason: 'мышь больше не главная');
        c.moveKeyboard(0, 1);
        expect(c.target, (r: 1, c: 8), reason: 'за край доски не выходит');

        c.pointerAt((r: 5, c: 5));
        expect(c.target, (r: 5, c: 5));
        c.pointerAt(null);
        expect(c.target, (r: 1, c: 8), reason: 'мышь ушла — снова клавиатура');

        c.clearKeyboard();
        expect(c.target, isNull);
        expect(notified, greaterThan(0));

        final before = notified;
        c.pointerAt(null);
        c.clearKeyboard();
        expect(notified, before, reason: 'без изменений слушателей не будим');
        c.dispose();
      },
    );

    test('перетаскивание: якорь = клетка под указателем − захват', () {
      final c = BoardCursor();
      c.attachBoard(
        (global) =>
            global.dx < 0 ? null : (r: global.dy ~/ 10, c: global.dx ~/ 10),
      );
      c.beginDrag((r: 1, c: 2));
      expect(c.dragTo(const Offset(55, 45)), isTrue);
      expect(c.target, (r: 3, c: 3), reason: '(4,5) − (1,2)');
      expect(c.dragTo(const Offset(-5, 45)), isFalse);
      expect(c.target, isNull, reason: 'мимо доски');
      c.dragTo(const Offset(5, 5));
      expect(c.target, (r: -1, c: -2), reason: 'якорь может выйти за край');
      c.endDrag();
      expect(c.target, isNull);
      c.pointerAt((r: 2, c: 2));
      expect(c.target, (r: 2, c: 2), reason: 'смещение захвата сброшено');
      c.dispose();
    });
  });

  group('flipRotateSteps', () {
    test('после шагов поворота фигура зеркальна', () {
      for (final type in PieceType.values) {
        final os = orientations(type, true, true);
        for (int i = 0; i < os.length; i++) {
          final s = _stateWith(type, orient: i);
          final steps = flipRotateSteps(s);
          final after = os[(i + steps) % os.length];
          expect(
            _keys(after),
            _keys(flipH(os[i])),
            reason: '$type, ориентация $i, шагов $steps',
          );
        }
      }
    });

    test('отражение выключено правилами или фигура не выбрана — 0', () {
      final noFlip = defaultConfig.copyWith(flipEnabled: false);
      expect(flipRotateSteps(_stateWith(PieceType.l, cfg: noFlip)), 0);
      expect(
        flipRotateSteps(_stateWith(PieceType.l).copyWith(clearSelection: true)),
        0,
      );
      // Квадрат симметричен — шагать некуда.
      expect(flipRotateSteps(_stateWith(PieceType.o)), 0);
    });
  });

  test('grabbedCell: клетка фигуры под точкой слота', () {
    // I лежит горизонтально: 4 клетки по 18 px по центру слота 84×84.
    final i = normalize(baseShapes[PieceType.i]!);
    expect(grabbedCell(i, const Offset(42, 42)), (r: 0, c: 2));
    expect(grabbedCell(i, const Offset(8, 42)), (r: 0, c: 0));
    expect(grabbedCell(i, const Offset(80, 42)), (r: 0, c: 3));
    // Точка мимо рисунка прижимается к краю фигуры.
    expect(grabbedCell(i, const Offset(0, 0)), (r: 0, c: 0));
    expect(grabbedCell(i, const Offset(84, 84)), (r: 0, c: 3));
    // O — 2×2: правый нижний квадрант.
    final o = normalize(baseShapes[PieceType.o]!);
    expect(grabbedCell(o, const Offset(50, 50)), (r: 1, c: 1));
    expect(grabbedCell(o, const Offset(30, 50)), (r: 1, c: 0));
  });

  group('PieceMouseShortcuts', () {
    late int rotates;
    late int flips;
    late Duration now;

    Future<void> pump(
      WidgetTester tester, {
      bool enabled = true,
      bool withFlip = true,
    }) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: PieceMouseShortcuts(
            enabled: enabled,
            onRotate: () => rotates++,
            onFlip: withFlip ? () => flips++ : null,
            now: () => now,
            // Непрозрачный ребёнок: как доска/слоты руки, он ловит указатель.
            child: const ColoredBox(
              color: Color(0xFF202020),
              child: SizedBox(width: 200, height: 200),
            ),
          ),
        ),
      ),
    );

    Future<void> wheel(WidgetTester tester) => tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.byType(SizedBox)),
        scrollDelta: const Offset(0, 53),
      ),
    );

    setUp(() {
      rotates = 0;
      flips = 0;
      now = Duration.zero;
    });

    testWidgets('колесо: щелчок — шаг; поток тачпада — один шаг', (
      tester,
    ) async {
      await pump(tester);
      await wheel(tester);
      expect(rotates, 1);

      // Отдельные щелчки колеса с человеческими паузами — по шагу на каждый.
      for (int i = 0; i < 3; i++) {
        now += const Duration(milliseconds: 150);
        await wheel(tester);
      }
      expect(rotates, 4);

      // Поток: 40 событий через 8 мс (жест тачпада с инерцией) — один шаг.
      now += const Duration(milliseconds: 500);
      for (int i = 0; i < 40; i++) {
        await wheel(tester);
        now += const Duration(milliseconds: 8);
      }
      expect(rotates, 5, reason: 'поток событий не раскручивает фигуру');

      // Пауза — и следующий жест снова считается.
      now += wheelBurstGap;
      await wheel(tester);
      expect(rotates, 6);
      expect(flips, 0);
    });

    testWidgets(
      'правая кнопка — поворот, средняя — отражение, Shift — отражение',
      (tester) async {
        await pump(tester);
        final at = tester.getCenter(find.byType(SizedBox));
        await tester.tapAt(
          at,
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        expect((rotates, flips), (1, 0));
        await tester.tapAt(
          at,
          buttons: kMiddleMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        expect((rotates, flips), (1, 1));
        // Левая кнопка — не наше дело (ею ставят фигуру).
        await tester.tapAt(at, kind: PointerDeviceKind.mouse);
        expect((rotates, flips), (1, 1));

        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.tapAt(
          at,
          buttons: kSecondaryMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        expect((rotates, flips), (1, 2), reason: 'Shift + правая кнопка');
        now += const Duration(seconds: 1);
        await wheel(tester);
        expect((rotates, flips), (1, 3), reason: 'Shift + колесо');
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      },
    );

    testWidgets('выключено или отражение недоступно — лишнего не делает', (
      tester,
    ) async {
      await pump(tester, enabled: false);
      final at = tester.getCenter(find.byType(SizedBox));
      await wheel(tester);
      await tester.tapAt(
        at,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      expect((rotates, flips), (0, 0), reason: 'фигура не выбрана');

      await pump(tester, withFlip: false);
      await tester.tapAt(
        at,
        buttons: kMiddleMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      expect((rotates, flips), (0, 0), reason: 'отражение запрещено правилами');
      await tester.tapAt(
        at,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      expect((rotates, flips), (1, 0));
    });

    testWidgets('колесо не прокручивает страницу, пока вращает фигуру', (
      tester,
    ) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      Widget app({required bool enabled}) => MaterialApp(
        home: SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [
              PieceMouseShortcuts(
                enabled: enabled,
                onRotate: () => rotates++,
                now: () => now,
                // Непрозрачный ребёнок: как доска/слоты руки, он ловит указатель.
                child: const ColoredBox(
                  color: Color(0xFF202020),
                  child: SizedBox(width: 200, height: 200),
                ),
              ),
              const SizedBox(height: 3000),
            ],
          ),
        ),
      );
      await tester.pumpWidget(app(enabled: true));
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(400, 100),
          scrollDelta: Offset(0, 100),
        ),
      );
      await tester.pump();
      expect(rotates, 1);
      expect(scroll.offset, 0, reason: 'колесо ушло фигуре, не странице');

      // Фигура не выбрана — страница прокручивается как обычно.
      await tester.pumpWidget(app(enabled: false));
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(400, 100),
          scrollDelta: Offset(0, 100),
        ),
      );
      await tester.pump();
      expect(rotates, 1);
      expect(scroll.offset, greaterThan(0));
    });
  });
}
