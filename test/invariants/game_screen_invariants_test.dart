/// game_screen_invariants_test.dart — инварианты игрового экрана (View+ViewModel).
///
/// За что отвечает файл:
///   Сквозные проверки на настоящем экране, через настоящий ввод (тапы,
///   клавиатура, навигация), для багов, которые не видны ни в ядре, ни в
///   ViewModel по отдельности:
///     • партия без таймера после «меню → Продолжить» остаётся без таймера;
///     • на паузе клавиатура не управляет доской;
///     • доска не сдвигается при смене хода (человек ↔ бот);
///     • оверлей результата помещается в любое окно;
///     • «Переподключение…» в онлайне видно только при потере связи.
library;

import 'dart:convert';

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_state.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/game/saved_game.dart';
import 'package:block_duel/online/transport.dart';
import 'package:block_duel/ui/responsive.dart';
import 'package:block_duel/ui/router.dart';
import 'package:block_duel/ui/widgets/board_view.dart';
import 'package:block_duel/ui/widgets/hand_view.dart';
import 'package:block_duel/ui/widgets/turn_timer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_transport.dart';
import '../online/online_samples.dart';
import 'support.dart';

/// Состояние партии, которое сейчас рисует экран.
GameState _state(WidgetTester tester) =>
    tester.widget<BoardView>(find.byType(BoardView)).state;

/// Тап по первой фигуре руки.
Future<void> _tapFirstHandSlot(WidgetTester tester) async {
  await tester.tap(
    find
        .descendant(of: find.byType(HandView), matching: find.byType(InkWell))
        .first,
  );
  await tester.pump();
}

/// Ставит первую фигуру руки в первую допустимую клетку — тапами по экрану.
Future<void> _playOneMoveByTaps(WidgetTester tester) async {
  await tester.ensureVisible(find.byType(HandView));
  await tester.pump();
  await _tapFirstHandSlot(tester);
  final s = _state(tester);
  expect(s.selectedPiece, isNotNull, reason: 'фигура выбрана тапом');
  for (int r = 0; r < boardSize; r++) {
    for (int c = 0; c < boardSize; c++) {
      if (s.canPlaceAt(r, c)) {
        await tester.ensureVisible(find.byType(BoardView));
        await tester.pump();
        await tester.tapAt(
          cellCenter(tester.getRect(find.byType(BoardView)), r, c),
        );
        await tester.pump();
        return;
      }
    }
  }
  fail('нет допустимой клетки для первой фигуры');
}

/// Сохранёнка «за один ход до конца»: у игрока 0 в руке I, на доске ровно
/// одна щель 1×4 и одиночные дырки; у игрока 1 — только O (ставить некуда).
/// После хода игрока 0 партия заканчивается — так тест доходит до оверлея
/// результата обычным вводом, без доступа к приватным виджетам.
String _almostFinishedSave(int seed) {
  final empty = <(int, int)>{
    // по одной изолированной дырке в каждой строке/столбце/боксе —
    // чтобы после хода ничего не очистилось.
    for (int r = 0; r < 9; r++) (r, (r * 2) % 9),
    (1, 7), (4, 4), (8, 2),
    // щель под I.
    (0, 3), (0, 4), (0, 5), (0, 6),
  };
  final board = StringBuffer();
  for (int r = 0; r < 9; r++) {
    for (int c = 0; c < 9; c++) {
      board.write(empty.contains((r, c)) ? '.' : '${(r + c) % 2}');
    }
  }
  final saved = SavedGame(
    mode: MatchMode.hotseat,
    botLevel: BotLevel.medium,
    seed: seed,
    board: board.toString(),
    players: const [
      SavedPlayer(
        score: 120,
        combo: 0,
        name: 'Игрок 1',
        hand: [(id: 'x-i', type: PieceType.i)],
      ),
      SavedPlayer(
        score: 80,
        combo: 0,
        name: 'Игрок 2',
        hand: [(id: 'x-o', type: PieceType.o)],
      ),
    ],
    bags: [BagSnapshot.of(Bag(seed)), BagSnapshot.of(Bag(seed + 1))],
    current: 0,
    round: 9,
    rules: SavedRules.of(
      defaultConfig.copyWith(turnTimerEnabled: false, handSize: 1),
    ),
  );
  return jsonEncode(saved.toJson());
}

void main() {
  keyboardTests();

  testWidgets(
    'партия без таймера: ход → меню → «Продолжить» → таймера по-прежнему нет',
    (tester) async {
      await pumpApp(
        tester,
        route: '/game/bot?bot=hard&rot=0&flip=0&hand=2&blitz=0&bp=normal',
      );
      expect(_state(tester).turnLimit.isFinite, isFalse);
      await _playOneMoveByTaps(tester);
      await tester.pump(const Duration(seconds: 1)); // ход бота
      final before = gameplayFingerprint(_state(tester));

      // Пауза → в меню (как делает игрок).
      await tester.ensureVisible(find.text('Пауза'));
      await tester.pump();
      await tester.tap(find.text('Пауза'));
      await tester.pump();
      await tester.tap(find.text('В меню'));
      await settle(tester);
      expect(find.text('Продолжить партию'), findsOneWidget);

      await tester.tap(find.byTooltip('Продолжить'));
      await settle(tester);

      final s = _state(tester);
      expect(s.cfg.turnTimerEnabled, isFalse, reason: 'блиц не включился');
      expect(s.turnLimit.isFinite, isFalse);
      expect(s.cfg.rotationEnabled, isFalse);
      expect(s.cfg.handSize, 2);
      expect(gameplayFingerprint(s), before, reason: 'та же партия');

      // Минута бездействия: никакого force-place, на экране нет полосы таймера.
      await tester.pump(const Duration(seconds: 60));
      expect(gameplayFingerprint(_state(tester)), before);
      expect(
        find.descendant(
          of: find.byType(TurnTimer),
          matching: find.byType(LinearProgressIndicator),
        ),
        findsNothing,
      );
      await disposeApp(tester);
    },
  );

  testWidgets('на паузе клавиатура не управляет доской', (tester) async {
    await pumpApp(
      tester,
      route: '/game/hotseat?bot=medium&rot=1&flip=1&hand=3&blitz=1&bp=casual',
    );
    // Выбрали фигуру и поставили курсор клавиатурой — затем пауза.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    expect(_state(tester).selectedPiece, isNotNull, reason: 'клавиши работают');
    await tester.tap(find.text('Пауза'));
    await tester.pump();
    expect(_state(tester).paused, isTrue);
    final frozen = fingerprint(_state(tester));
    final frozenGameplay = gameplayFingerprint(_state(tester));

    for (final key in [
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.numpadEnter,
      LogicalKeyboardKey.tab,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.keyW,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(seconds: 2));
      expect(
        fingerprint(_state(tester)),
        frozen,
        reason: 'клавиша ${key.debugName} изменила партию на паузе',
      );
    }
    // Esc на паузе — «продолжить» (десктопная привычка): сама партия при этом
    // не меняется, снимается только пауза.
    expect(_state(tester).paused, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_state(tester).paused, isFalse, reason: 'Esc снимает паузу');
    expect(gameplayFingerprint(_state(tester)), frozenGameplay);
    await disposeApp(tester);
  });

  for (final size in const [Size(450, 1200), Size(1280, 1000)]) {
    testWidgets(
      'доска не сдвигается при смене хода (${size.width.toInt()}×${size.height.toInt()})',
      (tester) async {
        await pumpApp(
          tester,
          size: size,
          route: '/game/bot?bot=easy&rot=1&flip=0&hand=3&blitz=1&bp=casual',
        );
        // Окна выбраны так, чтобы экран помещался без прокрутки: тогда
        // абсолютное положение доски меняется только из-за появляющихся и
        // исчезающих блоков (таймер, подсказки) — это и ловим.
        Rect boardOffset() => tester.getRect(find.byType(BoardView));
        Size boardSizeNow() => tester.getSize(find.byType(BoardView));
        final onHumanTurn = boardOffset();
        final sizeOnHumanTurn = boardSizeNow();
        for (int round = 0; round < 3; round++) {
          await _playOneMoveByTaps(tester);
          expect(_state(tester).current, 1, reason: 'ход бота');
          expect(
            boardOffset(),
            onHumanTurn,
            reason: 'раунд $round: доска сдвинулась на ходу бота',
          );
          expect(boardSizeNow(), sizeOnHumanTurn);
          await tester.pump(const Duration(seconds: 1));
          expect(_state(tester).current, 0, reason: 'бот отходил');
          expect(
            boardOffset(),
            onHumanTurn,
            reason: 'раунд $round: доска сдвинулась после хода бота',
          );
          expect(boardSizeNow(), sizeOnHumanTurn);
        }
        await disposeApp(tester);
      },
    );
  }

  for (final size in const [
    Size(320, 480),
    Size(390, 844),
    Size(740, 360),
    Size(1440, 900),
  ]) {
    testWidgets(
      'оверлей результата помещается в окно ${size.width.toInt()}×${size.height.toInt()}',
      (tester) async {
        const seed = 4711;
        late Rect card;
        final errors = await collectRenderErrors(() async {
          await pumpApp(
            tester,
            size: size,
            route: '/game/hotseat?resume=1&seed=$seed',
            prefsValues: {'bd_savegame': _almostFinishedSave(seed)},
          );
          expect(_state(tester).gameOver, isFalse);
          await _playOneMoveByTaps(tester);
          await settle(tester);
          expect(_state(tester).gameOver, isTrue, reason: 'тупик → конец');
          final title = find.textContaining('Победил');
          expect(title, findsOneWidget);
          expect(find.text('Реванш'), findsOneWidget);
          // Карточка = ближайший предок заголовка с ограничением ширины.
          card = tester.getRect(
            find
                .ancestor(of: title, matching: find.byType(ConstrainedBox))
                .first,
          );
          // Кнопки достижимы: «Реванш» можно прокрутить в видимую область.
          await tester.ensureVisible(find.text('Реванш'));
          await tester.pump();
          final btn = tester.getRect(find.text('Реванш'));
          expect(btn.bottom, lessThanOrEqualTo(size.height));
          expect(btn.top, greaterThanOrEqualTo(0));
          await disposeApp(tester);
        });
        expect(errors, isEmpty, reason: errors.join('\n'));
        // На большом окне карточка растёт вместе с интерфейсом.
        expect(card.width, lessThanOrEqualTo(380 * desktopScale(size) + 0.01));
        expect(card.left, greaterThanOrEqualTo(0));
        expect(card.right, lessThanOrEqualTo(size.width));
      },
    );
  }

  testWidgets('онлайн: «Переподключение…» видно только при потере связи', (
    tester,
  ) async {
    final transports = <FakeTransport>[];
    await pumpApp(tester, route: '/online/game/room-1', transports: transports);
    expect(transports, isNotEmpty);
    transports.last.emitStatus(TransportStatus.open);
    transports.last.emit({
      'type': 'joined',
      'you': 0,
      'state': sampleStateJson(),
    });
    await settle(tester);
    expect(find.byType(BoardView), findsOneWidget);
    expect(find.text('Переподключение…'), findsNothing);

    transports.last.emitStatus(TransportStatus.closed);
    await settle(tester);
    expect(find.text('Переподключение…'), findsOneWidget);
    await disposeApp(tester);
    appRouter.go('/');
  });
}

/// Клавиатурное управление: отдельная группа, т.к. баг «клавиши не доходят до
/// экрана» не виден ни в одном юнит-тесте (обработчик есть и корректен —
/// просто фокус и события забирал Flame-виджет доски).
void keyboardTests() {
  testWidgets('клавиатура: выбор, поворот, курсор, постановка, снятие', (
    tester,
  ) async {
    await pumpApp(
      tester,
      route: '/game/hotseat?bot=medium&rot=1&flip=0&hand=3&blitz=0&bp=normal',
    );
    final hand = _state(tester).currentPlayer.hand;

    await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
    await tester.pump();
    expect(_state(tester).selectedPieceId, hand[1].id, reason: 'клавиша 2');

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(_state(tester).selectedPieceId, hand[2].id, reason: 'Tab');

    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    expect(_state(tester).orientIndex, 1, reason: 'R поворачивает');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(_state(tester).selectedPieceId, isNull, reason: 'Esc снимает выбор');

    // Постановка: выбрать, подвигать курсор, Enter.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final s = _state(tester);
    expect(s.current, 1, reason: 'Enter поставил фигуру — ход перешёл');
    expect(encodeBoard(s.board).contains('0'), isTrue);
    await disposeApp(tester);
  });

  testWidgets('клавиатура работает и после тапа по доске (фокус не теряется)', (
    tester,
  ) async {
    await pumpApp(
      tester,
      route: '/game/hotseat?bot=medium&rot=1&flip=0&hand=3&blitz=0&bp=normal',
    );
    await _playOneMoveByTaps(tester);
    expect(_state(tester).current, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.pump();
    expect(
      _state(tester).selectedPieceId,
      _state(tester).currentPlayer.hand.first.id,
    );
    await disposeApp(tester);
  });
}
