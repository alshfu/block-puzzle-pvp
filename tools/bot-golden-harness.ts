/**
 * bot-golden-harness.ts — детерминированная партия бот-против-бота для эталона
 * ходов Hard (`test/golden/bot_hard_moves.json`).
 *
 * За что отвечает файл:
 *   Один харнесс на генератор (`tools/dump-bot-golden.ts`) и на Vitest
 *   (`tests/bot_hard.test.ts`). Dart-тест
 *   `test/golden/bot_hard_golden_test.dart` повторяет его шаг в шаг — менять
 *   только вместе.
 *
 * Правила харнесса:
 *   - у игрока p свой Bag(seed + 11 + p·88) и свой rng makeRng(seed + 100 + p·100);
 *   - рука — 3 фигуры через draw(), пополнение через draw();
 *   - ход выбирает chooseBotMove(уровень игрока) с полным контекстом (комбо,
 *     счёт, рука соперника);
 *   - очки — scoreMoveDetailed без таймера; комбо +1 при очистке, иначе 0;
 *   - партия идёт до тупика ходящего или до `turns` полу-ходов.
 */

import {
  applyClears,
  Bag,
  chooseBotMove,
  DEFAULT_CONFIG,
  emptyBoard,
  findClears,
  isPerfectClear,
  makeRng,
  place,
  scoreMoveDetailed,
  SIZE,
  type Board,
  type BotLevel,
  type CandidateMove,
  type PieceInstance,
} from "../legacy-ts/core";

export interface BotGoldenRun {
  seed: number;
  levels: [BotLevel, BotLevel];
  turns: number;
}

/**
 * Партии эталона. Hard против Hard — плотная борьба и тупики; Hard против
 * Easy — захламлённая доска и мало ходов; Hard против Medium — длинные партии
 * с высокими комбо.
 */
export const botGoldenRuns: BotGoldenRun[] = [
  { seed: 1, levels: ["hard", "hard"], turns: 80 },
  { seed: 1337, levels: ["hard", "hard"], turns: 80 },
  { seed: 4242, levels: ["hard", "hard"], turns: 80 },
  { seed: 7, levels: ["hard", "easy"], turns: 120 },
  { seed: 99, levels: ["easy", "hard"], turns: 120 },
  { seed: 2026, levels: ["easy", "hard"], turns: 120 },
  { seed: 5, levels: ["medium", "hard"], turns: 120 },
  { seed: 314, levels: ["hard", "medium"], turns: 120 },
];

/** Кодирует доску: 81 символ, row-major, '.'=пусто, '0'/'1'=владелец. */
export function encodeBoard(board: Board): string {
  let out = "";
  for (let r = 0; r < SIZE; r++) {
    for (let c = 0; c < SIZE; c++) {
      const cell = board[r][c];
      out += cell.filled ? String(cell.owner ?? 0) : ".";
    }
  }
  return out;
}

/** Кодирует ход: 'pieceId@r,c=dr.dc|dr.dc|...'. */
export function encodeMove(m: CandidateMove): string {
  return `${m.pieceId}@${m.r},${m.c}=${m.cells.map(([dr, dc]) => `${dr}.${dc}`).join("|")}`;
}

/** Играет партию и возвращает ходы, финальную доску и счёт. */
export function playBotGame(run: BotGoldenRun): {
  moves: string[];
  finalBoard: string;
  scores: [number, number];
} {
  const cfg = { ...DEFAULT_CONFIG, turnTimerEnabled: false };
  const bags = [new Bag(run.seed + 11), new Bag(run.seed + 99)];
  const rngs = [makeRng(run.seed + 100), makeRng(run.seed + 200)];
  const board = emptyBoard();
  const hands: PieceInstance[][] = [
    [bags[0].draw(), bags[0].draw(), bags[0].draw()],
    [bags[1].draw(), bags[1].draw(), bags[1].draw()],
  ];
  const scores: [number, number] = [0, 0];
  const combos = [0, 0];
  const moves: string[] = [];

  for (let t = 0; t < run.turns; t++) {
    const p = t % 2;
    const o = 1 - p;
    const m = chooseBotMove(board, hands[p], run.levels[p], cfg, rngs[p], undefined, {
      combo: combos[p],
      score: scores[p],
      oppHand: hands[o],
      oppCombo: combos[o],
      oppScore: scores[o],
    });
    if (!m) break;
    moves.push(encodeMove(m));

    place(board, m.cells, m.r, m.c, p);
    const clears = findClears(board);
    applyClears(board, clears.cleared);
    const perfect = clears.count > 0 && isPerfectClear(board);
    scores[p] += scoreMoveDetailed({
      rows: clears.rows.length,
      cols: clears.cols.length,
      boxes: clears.boxes.length,
      pieceType: m.type,
      combo: combos[p],
      perfect,
      cfg,
    }).total;
    combos[p] = clears.count > 0 ? combos[p] + 1 : 0;

    const idx = hands[p].findIndex((x) => x.id === m.pieceId);
    hands[p].splice(idx, 1);
    hands[p].push(bags[p].draw());
  }

  return { moves, finalBoard: encodeBoard(board), scores };
}
