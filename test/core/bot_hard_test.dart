/// bot_hard_test.dart — unit-тесты бота Hard (зеркало `tests/bot_hard.test.ts`).
///
/// За что отвечает файл:
///   Проверяет качество решений Hard на сконструированных позициях: не дарит
///   сопернику двойную очистку, ценит бокс выше строки, держит комбо, запирает
///   соперника только при перевесе в счёте. Плюс равенство битовых эвристик
///   обычным и детерминизм без обращения к rng. Паритет с TS по целым партиям —
///   в `test/golden/bot_hard_golden_test.dart`.
///
/// Ключевые помощники:
///   [_piece] — фигура с заданным id; [_fill] — занять клетку;
///   [_trapBoard] — позиция-ловушка; [_bestReply] — лучший ответ руки по
///   полной формуле очков; [_greedyWeights] — прежний жадный Hard.
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

final RuleConfig _cfg = defaultConfig.copyWith(turnTimerEnabled: false);

/// Фигура типа [type] с id [id] в базовой ориентации.
PieceInstance _piece(String id, PieceType type) =>
    PieceInstance(id: id, type: type, cells: normalize(baseShapes[type]!));

/// Занимает клетку `(r, c)`.
void _fill(Board board, int r, int c) {
  board[r][c] = Cell(filled: true, owner: 0);
}

/// Ловушка: строки 0 и 1 заполнены в столбцах 0..4, под ними — часть строки 2.
/// Квадрат в (0,5) оставляет в обеих строках по две пустые клетки под квадрат
/// соперника.
Board _trapBoard() {
  final board = emptyBoard();
  for (int r = 0; r < 2; r++) {
    for (int c = 0; c < 5; c++) {
      _fill(board, r, c);
    }
  }
  for (final c in [0, 2, 3, 4]) {
    _fill(board, 2, c);
  }
  return board;
}

/// Лучший ответ руки [hand]: `(очки по полной формуле, число очисток)`.
(int, int) _bestReply(Board board, List<PieceInstance> hand, int combo) {
  var gain = -1;
  var clears = 0;
  for (final m in enumerateMoves(board, hand, _cfg)) {
    final sim = simulate(board, m, 0);
    final g = scoreMoveDetailed(
      ScoreInput(
        rows: sim.clears.rows.length,
        cols: sim.clears.cols.length,
        boxes: sim.clears.boxes.length,
        pieceType: m.type,
        combo: combo,
        perfect: sim.perfect,
        cfg: _cfg,
      ),
    ).total;
    if (g > gain) {
      gain = g;
      clears = sim.clears.count;
    }
  }
  return (gain, clears);
}

/// Прежний Hard: жадная оценка одного хода, без просмотра вперёд.
final BotWeights _greedyWeights = () {
  final w = botWeights[BotLevel.hard]!;
  return BotWeights(
    gain: w.gain,
    nearLines: w.nearLines,
    holes: w.holes,
    oppThreat: w.oppThreat,
    noise: w.noise,
    easyClearProb: w.easyClearProb,
  );
}();

/// Доска для сценария тупика: заполнена, кроме дыры 2×2 (под квадрат), щели
/// 1×4 (под палку) и одиночных клеток, из-за которых ни одна линия не
/// закрывается.
Board _deadlockBoard() {
  const empties = [
    [0, 0], [0, 1], [1, 0], [1, 1], //
    [8, 5], [8, 6], [8, 7], [8, 8], //
    [2, 2], [4, 4], [0, 5], [1, 7], [5, 0], [7, 1], [8, 0], [3, 6], [0, 8],
    [6, 3], [6, 7],
  ];
  final b = emptyBoard();
  for (int r = 0; r < boardSize; r++) {
    for (int c = 0; c < boardSize; c++) {
      _fill(b, r, c);
    }
  }
  for (final e in empties) {
    b[e[0]][e[1]] = Cell();
  }
  return b;
}

void main() {
  group('Hard: битовые эвристики равны обычным', () {
    test('nearLines / countHoles / opponentThreatGain на случайных досках', () {
      final rng = makeRng(2024);
      for (int n = 0; n < 200; n++) {
        final density = 0.1 + 0.8 * rng();
        final b = emptyBoard();
        for (int r = 0; r < boardSize; r++) {
          for (int c = 0; c < boardSize; c++) {
            if (rng() < density) _fill(b, r, c);
          }
        }
        final bits = boardToBits(b);
        expect(nearLinesBits(bits), nearLines(b));
        expect(holesBits(bits), countHoles(b));
        expect(threatBits(bits), opponentThreatGain(b));
      }
    });
  });

  group('Hard: качество решений', () {
    test('не дарит сопернику двойную очистку, которую берёт жадный ход', () {
      final board = _trapBoard();
      final hand = [_piece('a0', PieceType.o)];
      final oppHand = [_piece('b0', PieceType.o)];
      final ctx = BotContext(oppHand: oppHand);

      final greedy = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        makeRng(1),
        weightsOverride: _greedyWeights,
        context: ctx,
      )!;
      final afterGreedy = _bestReply(
        simulate(board, greedy, 1).board,
        oppHand,
        0,
      );
      expect(afterGreedy.$2, 2);

      final smart = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        makeRng(1),
        context: ctx,
      )!;
      final afterSmart = _bestReply(
        simulate(board, smart, 1).board,
        oppHand,
        0,
      );
      expect(afterSmart.$2, 0);
      expect(afterSmart.$1, lessThan(afterGreedy.$1));
    });

    test('без руки соперника в контексте ответ не просчитывается', () {
      final board = _trapBoard();
      final hand = [_piece('a0', PieceType.o)];
      final greedy = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        makeRng(1),
        weightsOverride: _greedyWeights,
      )!;
      final noCtx = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        makeRng(1),
      )!;
      expect([noCtx.r, noCtx.c], [greedy.r, greedy.c]);
    });

    test('бокс (15) ценнее строки (10)', () {
      final board = emptyBoard();
      for (int r = 1; r < 3; r++) {
        for (int c = 0; c < 3; c++) {
          _fill(board, r, c);
        }
      }
      for (int c = 4; c < boardSize; c++) {
        _fill(board, 8, c);
      }
      final move = chooseBotMove(
        board,
        [_piece('a0', PieceType.i)],
        BotLevel.hard,
        _cfg,
        makeRng(1),
      )!;
      final sim = simulate(board, move, 1);
      expect(sim.clears.boxes, [0]);
      expect(sim.clears.rows, isEmpty);
    });

    test('держит комбо: берёт очистку, а не placement-бонус палки', () {
      final board = emptyBoard();
      for (int c = 3; c < 6; c++) {
        _fill(board, 5, c);
      }
      _fill(board, 3, 5);
      _fill(board, 4, 5);
      final hand = [_piece('a0', PieceType.i), _piece('a1', PieceType.o)];
      final move = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        makeRng(1),
        context: const BotContext(combo: 5),
      )!;
      expect(move.type, PieceType.o);
      expect(simulate(board, move, 1).clears.boxes, [4]);
    });

    group('тупик соперника', () {
      final hand = [_piece('a0', PieceType.o), _piece('a1', PieceType.i)];
      final oppHand = [_piece('b0', PieceType.o)];

      test('позиция построена верно: два хода, очисток нет', () {
        final moves = enumerateMoves(_deadlockBoard(), hand, _cfg);
        expect(moves.map((m) => m.type).toSet(), {PieceType.o, PieceType.i});
        expect(moves, hasLength(2));
        for (final m in moves) {
          expect(simulate(_deadlockBoard(), m, 1).clears.count, 0);
        }
      });

      test('ведя в счёте, запирает соперника', () {
        final move = chooseBotMove(
          _deadlockBoard(),
          hand,
          BotLevel.hard,
          _cfg,
          makeRng(1),
          context: BotContext(score: 100, oppHand: oppHand),
        )!;
        expect(move.type, PieceType.o);
        final after = simulate(_deadlockBoard(), move, 1).board;
        expect(hasAnyMove(after, oppHand, _cfg), isFalse);
      });

      test('проигрывая, партию не заканчивает', () {
        final move = chooseBotMove(
          _deadlockBoard(),
          hand,
          BotLevel.hard,
          _cfg,
          makeRng(1),
          context: BotContext(oppScore: 100, oppHand: oppHand),
        )!;
        expect(move.type, PieceType.i);
      });
    });

    test('детерминирован и не трогает rng', () {
      final board = emptyBoard();
      for (int i = 0; i < 30; i++) {
        _fill(board, i % boardSize, (i * 3) % boardSize);
      }
      final hand = [
        _piece('a0', PieceType.l),
        _piece('a1', PieceType.s),
        _piece('a2', PieceType.t),
      ];
      final ctx = BotContext(
        combo: 2,
        score: 40,
        oppHand: [
          _piece('b0', PieceType.j),
          _piece('b1', PieceType.i),
          _piece('b2', PieceType.z),
        ],
        oppCombo: 1,
        oppScore: 55,
      );
      var calls = 0;
      double counting() {
        calls++;
        return 0.5;
      }

      final a = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        counting,
        context: ctx,
      )!;
      final b = chooseBotMove(
        board,
        hand,
        BotLevel.hard,
        _cfg,
        makeRng(777),
        context: ctx,
      )!;
      expect(calls, 0);
      expect([a.pieceId, a.r, a.c, a.cells], [b.pieceId, b.r, b.c, b.cells]);
    });
  });

  group('Hard: скорость', () {
    test('ход на пустой и на средней доске укладывается в бюджет', () {
      final hand = [
        _piece('a0', PieceType.l),
        _piece('a1', PieceType.j),
        _piece('a2', PieceType.t),
      ];
      final ctx = BotContext(
        oppHand: [
          _piece('b0', PieceType.l),
          _piece('b1', PieceType.j),
          _piece('b2', PieceType.s),
        ],
      );
      final mid = emptyBoard();
      for (int i = 0; i < 30; i++) {
        _fill(mid, i % boardSize, (i * 3) % boardSize);
      }
      for (final board in [emptyBoard(), mid]) {
        // Прогрев, затем замер: бюджет 150 мс на JS, в VM с большим запасом.
        chooseBotMove(
          board,
          hand,
          BotLevel.hard,
          _cfg,
          makeRng(1),
          context: ctx,
        );
        final sw = Stopwatch()..start();
        chooseBotMove(
          board,
          hand,
          BotLevel.hard,
          _cfg,
          makeRng(1),
          context: ctx,
        );
        expect(sw.elapsedMilliseconds, lessThan(150));
      }
    });
  });
}
