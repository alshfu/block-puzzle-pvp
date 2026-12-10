/// bot_hard_golden_test.dart — паритет бота Hard между Dart- и TS-ядром.
///
/// За что отвечает файл:
///   Проигрывает те же партии бот-против-бота, что и TS-харнесс
///   `tools/bot-golden-harness.ts`, и сверяет каждый выбранный ход, финальную
///   доску и счёт с эталоном `test/golden/bot_hard_moves.json` (его пишет
///   `tools/dump-bot-golden.ts` из TS-ядра). Расхождение значит, что поиск
///   Hard в `lib/core/bot.dart` и `legacy-ts/core/index.ts` разошёлся: порядок
///   перебора, арифметика оценки или разрешение равенств.
///
/// Ключевые функции:
///   [_playBotGame] — харнесс партии, шаг в шаг как TS `playBotGame`.
///   [_encodeMove] / [_encodeBoard] — кодировки, как в TS.
library;

import 'dart:convert';
import 'dart:io';

import 'package:block_duel/core/core.dart';
import 'package:flutter_test/flutter_test.dart';

/// Кодирует доску: 81 символ, row-major, '.'=пусто, '0'/'1'=владелец.
String _encodeBoard(Board board) {
  final sb = StringBuffer();
  for (int r = 0; r < boardSize; r++) {
    for (int c = 0; c < boardSize; c++) {
      final cell = board[r][c];
      sb.write(cell.filled ? '${cell.owner ?? 0}' : '.');
    }
  }
  return sb.toString();
}

/// Кодирует ход: 'pieceId@r,c=dr.dc|dr.dc|...'.
String _encodeMove(CandidateMove m) =>
    '${m.pieceId}@${m.r},${m.c}='
    '${m.cells.map((cell) => '${cell.r}.${cell.c}').join('|')}';

/// Результат партии харнесса.
class _BotGame {
  final List<String> moves;
  final String finalBoard;
  final List<int> scores;

  _BotGame(this.moves, this.finalBoard, this.scores);
}

/// Играет партию по правилам `tools/bot-golden-harness.ts`.
_BotGame _playBotGame(int seed, List<BotLevel> levels, int turns) {
  final cfg = defaultConfig.copyWith(turnTimerEnabled: false);
  final bags = [Bag(seed + 11), Bag(seed + 99)];
  final rngs = [makeRng(seed + 100), makeRng(seed + 200)];
  final board = emptyBoard();
  final hands = <List<PieceInstance>>[
    [bags[0].draw(), bags[0].draw(), bags[0].draw()],
    [bags[1].draw(), bags[1].draw(), bags[1].draw()],
  ];
  final scores = [0, 0];
  final combos = [0, 0];
  final moves = <String>[];

  for (int t = 0; t < turns; t++) {
    final p = t % 2;
    final o = 1 - p;
    final m = chooseBotMove(
      board,
      hands[p],
      levels[p],
      cfg,
      rngs[p],
      context: BotContext(
        combo: combos[p],
        score: scores[p],
        oppHand: hands[o],
        oppCombo: combos[o],
        oppScore: scores[o],
      ),
    );
    if (m == null) break;
    moves.add(_encodeMove(m));

    place(board, m.cells, m.r, m.c, p);
    final clears = findClears(board);
    applyClears(board, clears.cleared);
    final perfect = clears.count > 0 && isPerfectClear(board);
    scores[p] += scoreMoveDetailed(
      ScoreInput(
        rows: clears.rows.length,
        cols: clears.cols.length,
        boxes: clears.boxes.length,
        pieceType: m.type,
        combo: combos[p],
        perfect: perfect,
        cfg: cfg,
      ),
    ).total;
    combos[p] = clears.count > 0 ? combos[p] + 1 : 0;

    hands[p].removeAt(hands[p].indexWhere((x) => x.id == m.pieceId));
    hands[p].add(bags[p].draw());
  }

  return _BotGame(moves, _encodeBoard(board), scores);
}

void main() {
  final golden =
      jsonDecode(File('test/golden/bot_hard_moves.json').readAsStringSync())
          as Map<String, dynamic>;
  final games = (golden['games'] as List).cast<Map<String, dynamic>>();

  group('Hard: паритет с TS-ядром (bot_hard_moves.json)', () {
    test('эталон не пуст и содержит партии Hard', () {
      expect(games, isNotEmpty);
      for (final g in games) {
        expect(g['levels'], contains('hard'));
        expect(g['moves'], isNotEmpty);
      }
    });

    for (final g in games) {
      final seed = g['seed'] as int;
      final levelNames = (g['levels'] as List).cast<String>();
      test('${levelNames.join(' vs ')} seed $seed — те же ходы', () {
        final levels = [for (final n in levelNames) BotLevel.values.byName(n)];
        final run = _playBotGame(seed, levels, g['turns'] as int);
        expect(run.moves, (g['moves'] as List).cast<String>());
        expect(run.finalBoard, g['finalBoard']);
        expect(run.scores, (g['scores'] as List).cast<int>());
      });
    }
  });
}
