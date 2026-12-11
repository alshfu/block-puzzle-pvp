/// desktop_input_test.dart — инварианты десктопного ввода партии 9×9.
///
/// За что отвечает файл:
///   Сквозные проверки «как на настоящем десктопе» (мышь + клавиатура) на
///   офлайн- и онлайн-экранах, через настоящие события указателя и клавиш:
///     • фигура ставится на ОТПУСКАНИИ кнопки, а не на нажатии;
///     • нажал и увёл за край доски → ничего не поставлено;
///     • призрак и Enter согласованы: побеждает последнее устройство ввода,
///       уход указателя с доски сбрасывает наведение;
///     • колесо и правая кнопка поворачивают, средняя кнопка / F — отражают;
///     • фигуру можно перетащить из руки (схваченная клетка — под указателем);
///     • Esc: снять выбор → пауза → продолжить; P — пауза; Tab/Shift+Tab;
///     • онлайн: та же раскладка (без паузы), подтверждение «Сдаться»/«Меню»,
///       доска не прыгает при смене хода, настройки призрака/скинов учтены;
///     • потеря фокуса приложения ставит офлайн-партию на паузу;
///     • подсказка по клавишам в оверлее паузы — только на десктопе, с переводом.
library;

import 'dart:convert';
import 'dart:ui' show AppLifecycleState, PointerDeviceKind;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_state.dart';
import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/online/transport.dart';
import 'package:block_duel/shop/skins.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/game/board_game.dart';
import 'package:block_duel/ui/input/key_hints.dart';
import 'package:block_duel/ui/input/piece_mouse_shortcuts.dart';
import 'package:block_duel/ui/router.dart';
import 'package:block_duel/ui/widgets/board_view.dart';
import 'package:block_duel/ui/widgets/hand_view.dart';
import 'package:block_duel/ui/widgets/turn_timer.dart';
import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_transport.dart';
import '../online/online_samples.dart';
import 'support.dart';

/// Маршрут офлайн-партии на двоих без таймера (ничто не ходит само).
const String _hotseat =
    '/game/hotseat?bot=medium&rot=1&flip=1&hand=3&blitz=0&bp=normal';

/// Широкое окно: экран помещается без прокрутки.
const Size _desktop = Size(1280, 1000);

GameState _state(WidgetTester tester) =>
    tester.widget<BoardView>(find.byType(BoardView)).state;

Rect _boardRect(WidgetTester tester) => tester.getRect(find.byType(BoardView));

/// Что сейчас рисует доска (призрак и т.п.).
BoardRender _render(WidgetTester tester) => tester
    .widget<GameWidget<BoardGame>>(find.byType(GameWidget<BoardGame>))
    .game!
    .data!;

/// Клетки призрака как множество «r,c».
Set<String> _ghost(WidgetTester tester) => {
  for (final c in _render(tester).preview) '${c.r},${c.c}',
};

/// Занятые клетки доски как множество «r,c».
Set<String> _filled(GameState s) => {
  for (int r = 0; r < boardSize; r++)
    for (int c = 0; c < boardSize; c++)
      if (s.board[r][c].filled) '$r,$c',
};

/// Клетки фигуры [cells] при якоре `(r, c)` как множество «r,c».
Set<String> _at(List<Coord> cells, int r, int c) => {
  for (final cell in cells) '${r + cell.r},${c + cell.c}',
};

/// Слоты руки (кликабельные области фигур).
Finder _slots() =>
    find.descendant(of: find.byType(HandView), matching: find.byType(InkWell));

/// Указатель-мышь, уже «подключённый» в точке [at].
Future<TestGesture> _mouse(WidgetTester tester, Offset at) async {
  final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await g.addPointer(location: at);
  addTearDown(g.removePointer);
  await tester.pump();
  return g;
}

/// Один щелчок колеса в точке [at].
Future<void> _wheel(WidgetTester tester, Offset at) async {
  await tester.sendEventToBinding(
    PointerScrollEvent(
      position: at,
      kind: PointerDeviceKind.mouse,
      scrollDelta: const Offset(0, 100),
    ),
  );
  await tester.pump();
}

/// Запускает онлайн-экран и «подключает» матч (наш ход, если [current] == 0).
Future<FakeTransport> _pumpOnline(
  WidgetTester tester, {
  Size size = _desktop,
  Map<String, Object> prefsValues = const {},
  int current = 0,
}) async {
  final transports = <FakeTransport>[];
  await pumpApp(
    tester,
    route: '/online/game/room-1',
    size: size,
    transports: transports,
    prefsValues: prefsValues,
  );
  final t = transports.last;
  t.emitStatus(TransportStatus.open);
  t.emit({
    'type': 'joined',
    'you': 0,
    'state': sampleStateJson(current: current),
  });
  await settle(tester);
  return t;
}

Future<void> _closeOnline(WidgetTester tester) async {
  await disposeApp(tester);
  appRouter.go('/');
}

List<Map<String, dynamic>> _sentOf(FakeTransport t, String type) => [
  for (final m in t.sent)
    if (m['type'] == type) m,
];

void main() {
  tearDown(() {
    debugWheelClockOverride = null;
    currentLanguage = AppLanguage.ru;
  });

  group('мышь: постановка', () {
    testWidgets('фигура ставится на отпускании, а не на нажатии', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      final cells = _state(tester).activeCells!;
      final at = cellCenter(_boardRect(tester), 3, 3);

      final g = await _mouse(tester, at);
      await g.down(at);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_filled(_state(tester)), isEmpty, reason: 'нажатие не ставит');
      expect(_state(tester).current, 0);
      expect(_ghost(tester), _at(cells, 3, 3), reason: 'призрак под курсором');

      await g.up();
      await tester.pump();
      expect(_filled(_state(tester)), _at(cells, 3, 3));
      expect(_state(tester).current, 1, reason: 'ход перешёл');
      await disposeApp(tester);
    });

    testWidgets('нажал и увёл за край доски → ничего не поставлено', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      final board = _boardRect(tester);
      final at = cellCenter(board, 4, 4);
      // Фигуру выбираем мышью: курсора клавиатуры нет, призрак — только мышь.
      final slot = tester.getCenter(_slots().first);
      final g = await _mouse(tester, slot);
      await g.down(slot);
      await g.up();
      await tester.pump();

      await g.moveTo(at);
      await g.down(at);
      await tester.pump();
      expect(_ghost(tester), isNotEmpty);
      await g.moveTo(cellCenter(board, 4, 2));
      await tester.pump();
      await g.moveTo(Offset(board.left - 12, board.center.dy));
      await tester.pump();
      expect(_ghost(tester), isEmpty, reason: 'за краем призрака нет');
      await g.up();
      await tester.pump();

      expect(_filled(_state(tester)), isEmpty, reason: 'промах отменён');
      expect(_state(tester).current, 0);
      expect(_state(tester).selectedPiece, isNotNull, reason: 'выбор цел');
      await disposeApp(tester);
    });

    testWidgets('нажал, протащил и отпустил — ставится в клетке отпускания', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      final cells = _state(tester).activeCells!;
      final board = _boardRect(tester);

      final g = await _mouse(tester, cellCenter(board, 1, 1));
      await g.down(cellCenter(board, 1, 1));
      await tester.pump();
      await g.moveTo(cellCenter(board, 3, 2));
      await tester.pump();
      await g.moveTo(cellCenter(board, 5, 4));
      await tester.pump();
      expect(_ghost(tester), _at(cells, 5, 4));
      await g.up();
      await tester.pump();

      expect(_filled(_state(tester)), _at(cells, 5, 4));
      await disposeApp(tester);
    });
  });

  group('единая цель: мышь и клавиатура', () {
    testWidgets(
      'побеждает последнее устройство; Enter ставит там, где призрак',
      (tester) async {
        await pumpApp(tester, route: _hotseat, size: _desktop);
        await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
        await tester.pump();
        final cells = _state(tester).activeCells!;
        final board = _boardRect(tester);
        // Выбор с клавиатуры заводит курсор в центре.
        expect(_ghost(tester), _at(cells, 4, 4));

        // Мышь навели на (2,2) — призрак там.
        final g = await _mouse(tester, board.topLeft - const Offset(40, 0));
        await g.moveTo(cellCenter(board, 2, 2));
        await tester.pump();
        expect(
          _ghost(tester),
          _at(cells, 2, 2),
          reason: 'мышь перехватила цель',
        );

        // Стрелка продолжает ОТ призрака, а не от невидимого старого курсора.
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(
          _ghost(tester),
          _at(cells, 2, 3),
          reason: 'клавиатура от призрака',
        );

        // Enter ставит ровно туда, где нарисован призрак.
        final shown = _ghost(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(_filled(_state(tester)), shown);
        await disposeApp(tester);
      },
    );

    testWidgets('указатель ушёл с доски — наведение сброшено', (tester) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      final board = _boardRect(tester);
      // Фигуру выбираем мышью (клавиатурного курсора нет).
      final slot = tester.getCenter(_slots().first);
      final g = await _mouse(tester, slot);
      await g.down(slot);
      await g.up();
      await tester.pump();
      final cells = _state(tester).activeCells!;
      expect(
        _ghost(tester),
        isEmpty,
        reason: 'курсор над рукой, не над доской',
      );

      await g.moveTo(cellCenter(board, 6, 1));
      await tester.pump();
      expect(_ghost(tester), _at(cells, 6, 1));

      await g.moveTo(board.topLeft - const Offset(30, 30));
      await tester.pump();
      expect(_ghost(tester), isEmpty, reason: 'ушёл с доски — призрака нет');

      // Enter без цели ничего не ставит (а не ставит в «старую» клетку).
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_filled(_state(tester)), isEmpty);

      // Стрелки заводят видимый курсор — и Enter ставит по нему.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      final shown = _ghost(tester);
      expect(shown, _at(cells, 4, 3));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_filled(_state(tester)), shown);
      await disposeApp(tester);
    });

    testWidgets('после касания пальцем призрак не «залипает» под ним', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      await tester.tapAt(cellCenter(_boardRect(tester), 0, 0));
      await tester.pump();
      expect(_state(tester).current, 1, reason: 'касание поставило фигуру');
      // Следующий игрок выбрал фигуру с клавиатуры: призрак — в центре, а не в
      // клетке прошлого касания.
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      expect(_ghost(tester), _at(_state(tester).activeCells!, 4, 4));
      await disposeApp(tester);
    });
  });

  group('мышь: поворот и отражение', () {
    testWidgets('колесо: щелчок — один поворот, поток событий — тоже один', (
      tester,
    ) async {
      var now = Duration.zero;
      debugWheelClockOverride = () => now;
      await pumpApp(tester, route: _hotseat, size: _desktop);
      final at = cellCenter(_boardRect(tester), 4, 4);

      // Без выбранной фигуры колесо ничего не делает.
      await _wheel(tester, at);
      expect(_state(tester).orientIndex, 0);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      now += const Duration(seconds: 1);
      await _wheel(tester, at);
      expect(_state(tester).orientIndex, 1, reason: 'щелчок колеса над доской');

      // Поток тачпада: события каждые 10 мс — это один жест, один поворот.
      now += const Duration(seconds: 1);
      for (int i = 0; i < 12; i++) {
        await _wheel(tester, at);
        now += const Duration(milliseconds: 10);
      }
      expect(_state(tester).orientIndex, 2, reason: 'поток = один шаг');

      // Колесо над рукой тоже поворачивает.
      now += const Duration(seconds: 1);
      await _wheel(tester, tester.getCenter(_slots().first));
      expect(_state(tester).orientIndex, 3, reason: 'щелчок над рукой');
      await disposeApp(tester);
    });

    testWidgets('правая кнопка поворачивает, средняя и F — отражают', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      final at = cellCenter(_boardRect(tester), 4, 4);
      // Берём несимметричную фигуру: у неё отражение — другая ориентация.
      final hand = _state(tester).currentPlayer.hand;
      final idx = hand.indexWhere(
        (p) => const {
          PieceType.l,
          PieceType.j,
          PieceType.s,
          PieceType.z,
        }.contains(p.type),
      );
      if (idx < 0) {
        // В руке нет хиральной фигуры — проверяем только поворот.
        await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      } else {
        await tester.sendKeyEvent(
          [
            LogicalKeyboardKey.digit1,
            LogicalKeyboardKey.digit2,
            LogicalKeyboardKey.digit3,
          ][idx],
        );
      }
      await tester.pump();

      await tester.tapAt(
        at,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(_state(tester).orientIndex, 1, reason: 'правая кнопка — поворот');
      expect(_filled(_state(tester)), isEmpty, reason: 'и ничего не ставит');

      if (idx >= 0) {
        final before = _state(tester).activeCells!;
        await tester.tapAt(
          at,
          buttons: kMiddleMouseButton,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        final flipped = _state(tester).activeCells!;
        expect(_at(flipped, 0, 0), _at(flipH(before), 0, 0), reason: 'СКМ');
        expect(_filled(_state(tester)), isEmpty);

        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.pump();
        expect(
          _at(_state(tester).activeCells!, 0, 0),
          _at(before, 0, 0),
          reason: 'F отражает обратно',
        );
      }
      await disposeApp(tester);
    });
  });

  group('перетаскивание из руки', () {
    testWidgets(
      'потянул фигуру на доску — встала, схваченная клетка под курсором',
      (tester) async {
        await pumpApp(tester, route: _hotseat, size: _desktop);
        final hand = _state(tester).currentPlayer.hand;
        final slot = tester.getRect(_slots().at(1));
        final board = _boardRect(tester);
        // Хватаем фигуру за её правый нижний угол слота-рисунка (центр слота +
        // сдвиг): так смещение захвата заведомо не нулевое хотя бы по одной оси.
        final press = slot.center + const Offset(10, 10);
        // Слот на экране крупнее базовых 84 px (масштаб окна и руки).
        final grab = grabbedCell(
          hand[1].cells,
          press - slot.topLeft,
          scale: slot.width / 84,
        );

        final g = await _mouse(tester, press);
        await g.down(press);
        await tester.pump();
        await g.moveTo(press + const Offset(0, -30));
        await tester.pump();
        expect(
          _state(tester).selectedPieceId,
          hand[1].id,
          reason: 'взяли в руку',
        );
        expect(
          find.byKey(const Key('hand-drag-avatar')),
          findsOneWidget,
          reason: 'между рукой и доской фигура едет под курсором',
        );

        await g.moveTo(cellCenter(board, 5, 5));
        await tester.pump();
        final cells = _state(tester).activeCells!;
        expect(_ghost(tester), {
          for (final k in _at(cells, 5 - grab.r, 5 - grab.c))
            // Призрак рисуется только в пределах доски — фигура влезает целиком.
            k,
        });
        expect(find.byKey(const Key('hand-drag-avatar')), findsNothing);

        await g.up();
        await tester.pump();
        final s = _state(tester);
        expect(_filled(s), _at(cells, 5 - grab.r, 5 - grab.c));
        expect(s.current, 1);
        await disposeApp(tester);
      },
    );

    testWidgets(
      'отпустил мимо доски — не поставлено, фигура осталась выбранной',
      (tester) async {
        await pumpApp(tester, route: _hotseat, size: _desktop);
        final hand = _state(tester).currentPlayer.hand;
        final press = tester.getCenter(_slots().first);
        final board = _boardRect(tester);

        final g = await _mouse(tester, press);
        await g.down(press);
        await tester.pump();
        await g.moveTo(cellCenter(board, 4, 4));
        await tester.pump();
        expect(_ghost(tester), isNotEmpty);
        await g.moveTo(Offset(board.left + 40, board.bottom + 30));
        await tester.pump();
        expect(_ghost(tester), isEmpty);
        await g.up();
        await tester.pump();

        final s = _state(tester);
        expect(_filled(s), isEmpty);
        expect(s.current, 0);
        expect(s.selectedPieceId, hand.first.id);
        expect(find.byKey(const Key('hand-drag-avatar')), findsNothing);
        await disposeApp(tester);
      },
    );

    testWidgets('клик по руке, затем клик по доске — работает как раньше', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      final hand = _state(tester).currentPlayer.hand;
      final slot = tester.getCenter(_slots().first);
      final g = await _mouse(tester, slot);
      await g.down(slot);
      await g.up();
      await tester.pump();
      expect(_state(tester).selectedPieceId, hand.first.id);
      // Повторный клик по выбранной — поворот (прежнее поведение руки).
      await g.down(slot);
      await g.up();
      await tester.pump();
      expect(_state(tester).orientIndex, 1);

      final cells = _state(tester).activeCells!;
      final at = cellCenter(_boardRect(tester), 2, 5);
      await g.moveTo(at);
      await g.down(at);
      await g.up();
      await tester.pump();
      expect(_filled(_state(tester)), _at(cells, 2, 5));
      await disposeApp(tester);
    });
  });

  group('клавиатура офлайн', () {
    testWidgets('Esc: снять выбор → пауза → продолжить; P — пауза', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      expect(_state(tester).selectedPiece, isNotNull);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_state(tester).selectedPiece, isNull, reason: 'Esc №1 — выбор');
      expect(_state(tester).paused, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_state(tester).paused, isTrue, reason: 'Esc №2 — пауза');
      expect(find.text('Продолжить'), findsOneWidget, reason: 'оверлей паузы');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_state(tester).paused, isFalse, reason: 'Esc №3 — продолжить');

      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(_state(tester).paused, isTrue, reason: 'P ставит паузу');
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(_state(tester).paused, isFalse, reason: 'P снимает паузу');
      await disposeApp(tester);
    });

    testWidgets('Tab / Shift+Tab листают руку по кругу; WASD двигают цель', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      final hand = _state(tester).currentPlayer.hand;
      String? sel() => _state(tester).selectedPieceId;

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(sel(), hand[0].id, reason: 'Tab без выбора — первая');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(sel(), hand[1].id);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(sel(), hand[0].id, reason: 'Shift+Tab — назад');
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(sel(), hand[2].id, reason: 'Shift+Tab по кругу');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      final cells = _state(tester).activeCells!;
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.pump();
      expect(_ghost(tester), _at(cells, 3, 3), reason: 'W и A двигают цель');
      await disposeApp(tester);
    });

    testWidgets('подсказка по клавишам на паузе — только на десктопе', (
      tester,
    ) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(_state(tester).paused, isTrue);
      final desktop =
          debugDefaultTargetPlatformOverride == TargetPlatform.linux;
      expect(
        find.byType(KeyHintPanel),
        desktop ? findsOneWidget : findsNothing,
      );
      if (desktop) {
        expect(find.text('Управление'), findsOneWidget);
        expect(find.text('пауза / продолжить'), findsOneWidget);
        // Подсказка не лежит на карточке паузы.
        final hint = tester.getRect(find.byType(KeyHintPanel));
        final resume = tester.getRect(find.text('В меню'));
        expect(hint.top, greaterThan(resume.bottom));
      }
      await disposeApp(tester);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

    testWidgets('на телефоне подсказки по клавишам нет', (tester) async {
      await pumpApp(tester, route: _hotseat, size: _desktop);
      await tester.tap(find.text('Пауза'));
      await tester.pump();
      expect(_state(tester).paused, isTrue);
      expect(find.byType(KeyHintPanel), findsNothing);
      await disposeApp(tester);
    });

    test('подсказка переводится на английский целиком', () {
      currentLanguage = AppLanguage.en;
      final cyr = RegExp('[А-Яа-яЁё]');
      for (final row in keyHintRows(flip: true)) {
        expect(cyr.hasMatch(row.keys), isFalse, reason: row.keys);
        expect(cyr.hasMatch(row.action), isFalse, reason: row.action);
      }
      expect(tr('Управление'), 'Controls');
    });
  });

  group('потеря фокуса', () {
    testWidgets(
      'офлайн: приложение неактивно → партия на паузе, таймер стоит',
      (tester) async {
        await pumpApp(
          tester,
          size: _desktop,
          route:
              '/game/hotseat?bot=medium&rot=1&flip=0&hand=3&blitz=1&bp=casual',
        );
        await tester.pump(const Duration(seconds: 1));
        expect(_state(tester).paused, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pump();
        expect(_state(tester).paused, isTrue, reason: 'alt-tab → пауза');
        final left = _state(tester).turnRemaining;

        // Игрок отсутствует минуту: время не идёт, force-place не случается.
        await tester.pump(const Duration(seconds: 60));
        expect(_state(tester).turnRemaining, left);
        expect(_state(tester).moveSeq, 0);

        // Возврат фокуса сам паузу не снимает — продолжает игрок.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(_state(tester).paused, isTrue);
        expect(find.text('Продолжить'), findsOneWidget);
        await disposeApp(tester);
      },
    );

    testWidgets('онлайн: потеря фокуса матч не трогает (часы у сервера)', (
      tester,
    ) async {
      final t = await _pumpOnline(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(_state(tester).paused, isFalse);
      expect(find.text('Продолжить'), findsNothing, reason: 'паузы нет');
      // Управление живо: ход можно сделать.
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_sentOf(t, 'move'), hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _closeOnline(tester);
    });
  });

  group('онлайн-экран', () {
    testWidgets('клавиатура: выбор, поворот, Tab, курсор, Enter, Esc', (
      tester,
    ) async {
      final t = await _pumpOnline(tester);
      final hand = _state(tester).currentPlayer.hand;

      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pump();
      expect(_state(tester).selectedPieceId, hand[1].id, reason: 'клавиша 2');

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        _state(tester).selectedPieceId,
        hand[0].id,
        reason: 'Tab по кругу',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.pump();
      expect(_state(tester).orientIndex, 1, reason: 'R');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(_state(tester).selectedPieceId, isNull, reason: 'Esc снимает');

      // Esc без выбора и P в онлайне ничего не делают: паузы нет.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
      await tester.pump();
      expect(_state(tester).paused, isFalse);
      expect(find.text('Продолжить'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final shown = _ghost(tester);
      expect(shown, _at(_state(tester).activeCells!, 5, 3));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      final moves = _sentOf(t, 'move');
      expect(moves, hasLength(1), reason: 'Enter отправил ход');
      expect(moves.single['pieceId'], hand[0].id);
      expect(moves.single['r'], 5);
      expect(moves.single['c'], 3);
      await _closeOnline(tester);
    });

    testWidgets('мышь: ход на отпускании, правая кнопка — поворот', (
      tester,
    ) async {
      final t = await _pumpOnline(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      final at = cellCenter(_boardRect(tester), 2, 2);
      await tester.tapAt(
        at,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(_state(tester).orientIndex, 1);

      final g = await tester.startGesture(at, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(_sentOf(t, 'move'), isEmpty, reason: 'нажатие ход не шлёт');
      await g.up();
      await tester.pump();
      final moves = _sentOf(t, 'move');
      expect(moves, hasLength(1));
      expect(moves.single['r'], 2);
      expect(moves.single['c'], 2);
      await _closeOnline(tester);
    });

    testWidgets('«Сдаться» спрашивает подтверждение (мышью и с клавиатуры)', (
      tester,
    ) async {
      final t = await _pumpOnline(tester);
      await tester.tap(find.text('Сдаться'));
      await settle(tester);
      expect(find.text('Сдаться в этом матче?'), findsOneWidget);
      expect(_sentOf(t, 'resign'), isEmpty, reason: 'один клик не сдаёт');

      // Enter по умолчанию — на безопасной кнопке «остаться».
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Сдаться в этом матче?'), findsNothing);
      expect(_sentOf(t, 'resign'), isEmpty);

      // Esc тоже закрывает диалог без сдачи.
      await tester.tap(find.text('Сдаться'));
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.text('Сдаться в этом матче?'), findsNothing);
      expect(_sentOf(t, 'resign'), isEmpty);

      // Tab на «Да, сдаться» + Enter — подтверждение с клавиатуры.
      await tester.tap(find.text('Сдаться'));
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(_sentOf(t, 'resign'), hasLength(1), reason: 'подтверждено');

      // После диалога клавиши партии снова работают (фокус вернулся экрану).
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      expect(_state(tester).selectedPiece, isNotNull);
      await _closeOnline(tester);
    });

    testWidgets('«Меню» во время матча спрашивает подтверждение', (
      tester,
    ) async {
      await _pumpOnline(tester);
      await tester.tap(find.text('Меню'));
      await settle(tester);
      expect(find.text('Выйти из матча?'), findsOneWidget);
      await tester.tap(find.text('Остаться в игре'));
      await settle(tester);
      expect(find.byType(BoardView), findsOneWidget, reason: 'остались');

      await tester.tap(find.text('Меню'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('online-confirm-leave')));
      await settle(tester, 10);
      expect(find.byType(BoardView), findsNothing, reason: 'вышли из матча');
      await _closeOnline(tester);
    });

    for (final size in const [Size(450, 1200), _desktop]) {
      testWidgets(
        'доска не прыгает при смене хода (${size.width.toInt()}×${size.height.toInt()})',
        (tester) async {
          final t = await _pumpOnline(tester, size: size);
          final mine = _boardRect(tester);
          expect(
            find.descendant(
              of: find.byType(TurnTimer),
              matching: find.byType(LinearProgressIndicator),
            ),
            findsOneWidget,
            reason: 'на своём ходу таймер виден',
          );

          t.emit({
            'type': 'state',
            'state': sampleStateJson(current: 1),
            'lastMoveOwner': 0,
          });
          await settle(tester);
          expect(_state(tester).current, 1);
          expect(_boardRect(tester), mine, reason: 'ход соперника');
          expect(
            find
                .descendant(
                  of: find.byType(TurnTimer),
                  matching: find.byType(LinearProgressIndicator),
                )
                .hitTestable(),
            findsNothing,
            reason: 'на ходу соперника таймер скрыт (место сохранено)',
          );

          t.emit({
            'type': 'state',
            'state': sampleStateJson(current: 0),
            'lastMoveOwner': 1,
          });
          await settle(tester);
          expect(_boardRect(tester), mine, reason: 'снова свой ход');
          await _closeOnline(tester);
        },
      );
    }

    testWidgets('настройки учтены: призрак выключен, нейтральные клетки', (
      tester,
    ) async {
      await _pumpOnline(
        tester,
        prefsValues: {
          PrefKeys.settings: jsonEncode({
            ...jsonDecode(quietSettings) as Map<String, dynamic>,
            'ghostEnabled': false,
            'accessibilityNeutralSkins': true,
          }),
          PrefKeys.skins: jsonEncode({
            'unlocked': ['default', 'gem'],
            'equipped': 'gem',
          }),
        },
      );
      final board = tester.widget<BoardView>(find.byType(BoardView));
      expect(board.showGhost, isFalse, reason: 'ghostEnabled = false');
      expect(board.skin, SkinStyle.plain, reason: 'нейтральные клетки');
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.pump();
      expect(_ghost(tester), isEmpty, reason: 'призрак не рисуется');
      await _closeOnline(tester);
    });

    testWidgets('без «нейтральных клеток» онлайн показывает надетый скин', (
      tester,
    ) async {
      await _pumpOnline(
        tester,
        prefsValues: {
          PrefKeys.skins: jsonEncode({
            'unlocked': ['default', 'gem'],
            'equipped': 'gem',
          }),
        },
      );
      final board = tester.widget<BoardView>(find.byType(BoardView));
      expect(board.showGhost, isTrue);
      expect(board.skin, SkinStyle.gem);
      await _closeOnline(tester);
    });
  });
}
