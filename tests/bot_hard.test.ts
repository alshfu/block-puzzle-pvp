import { readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  BASE_SHAPES,
  BOT_WEIGHTS,
  boardToBits,
  chooseBotMove,
  countHoles,
  DEFAULT_CONFIG,
  emptyBoard,
  enumerateMoves,
  holesBits,
  makeRng,
  nearLines,
  nearLinesBits,
  normalize,
  opponentThreatGain,
  scoreMoveDetailed,
  simulate,
  SIZE,
  threatBits,
  type Board,
  type BotWeights,
  type CandidateMove,
  type PieceInstance,
  type PieceType,
} from "../legacy-ts/core";
import { botGoldenRuns, playBotGame } from "../tools/bot-golden-harness";

const cfg = { ...DEFAULT_CONFIG, turnTimerEnabled: false };

function piece(id: string, type: PieceType): PieceInstance {
  return { id, type, cells: normalize(BASE_SHAPES[type]) };
}

function fill(board: Board, r: number, c: number): void {
  board[r][c] = { filled: true, owner: 0 };
}

/** Лучший ответ руки `hand` на доске: очки по полной формуле и число очисток. */
function bestReply(board: Board, hand: PieceInstance[], combo: number) {
  let gain = -1;
  let clears = 0;
  for (const m of enumerateMoves(board, hand, cfg)) {
    const sim = simulate(board, m, 0);
    const g = scoreMoveDetailed({
      rows: sim.clears.rows.length,
      cols: sim.clears.cols.length,
      boxes: sim.clears.boxes.length,
      pieceType: m.type,
      combo,
      perfect: sim.perfect,
      cfg,
    }).total;
    if (g > gain) { gain = g; clears = sim.clears.count; }
  }
  return { gain, clears };
}

/**
 * Ловушка: строки 0 и 1 заполнены в столбцах 0..4, под ними — часть строки 2.
 * Квадрат в (0,5) оставляет в обеих строках по две пустые клетки под квадрат
 * соперника.
 */
function trapBoard(): Board {
  const board = emptyBoard();
  for (let r = 0; r < 2; r++) for (let c = 0; c < 5; c++) fill(board, r, c);
  for (const c of [0, 2, 3, 4]) fill(board, 2, c);
  return board;
}

/** Прежний Hard: жадная оценка одного хода, без просмотра вперёд. */
const greedyWeights: BotWeights = { ...BOT_WEIGHTS.hard, searchWidth: 1, oppReply: 0, followUp: 0 };

describe("Hard: паритет с эталоном ходов", () => {
  const here = dirname(fileURLToPath(import.meta.url));
  const golden = JSON.parse(
    readFileSync(resolve(here, "../test/golden/bot_hard_moves.json"), "utf8"),
  ) as { games: Array<{ seed: number; moves: string[]; finalBoard: string; scores: number[] }> };

  it("эталон покрывает все партии харнесса", () => {
    expect(golden.games.length).toBe(botGoldenRuns.length);
  });

  botGoldenRuns.forEach((run, i) => {
    it(`${run.levels.join(" vs ")} seed ${run.seed}: ходы совпадают с эталоном`, () => {
      const got = playBotGame(run);
      expect(got.moves).toEqual(golden.games[i].moves);
      expect(got.finalBoard).toBe(golden.games[i].finalBoard);
      expect(got.scores).toEqual(golden.games[i].scores);
    });
  });
});

describe("Hard: битовые эвристики равны обычным", () => {
  it("nearLines / countHoles / opponentThreatGain на случайных досках", () => {
    const rng = makeRng(2024);
    for (let n = 0; n < 200; n++) {
      const density = 0.1 + 0.8 * rng();
      const b = emptyBoard();
      for (let r = 0; r < SIZE; r++)
        for (let c = 0; c < SIZE; c++) if (rng() < density) fill(b, r, c);
      const bits = boardToBits(b);
      expect(nearLinesBits(bits)).toBe(nearLines(b));
      expect(holesBits(bits)).toBe(countHoles(b));
      expect(threatBits(bits)).toBe(opponentThreatGain(b));
    }
  });
});

describe("Hard: качество решений", () => {
  it("не дарит сопернику двойную очистку, которую берёт жадный ход", () => {
    // У бота и у соперника по квадрату. Жадный ход ставит квадрат вплотную
    // (0,5) ради «заготовок» — соперник своим квадратом закрывает обе строки.
    const board = trapBoard();
    const hand = [piece("a0", "O")];
    const oppHand = [piece("b0", "O")];
    const ctx = { combo: 0, score: 0, oppHand, oppCombo: 0, oppScore: 0 };

    const greedy = chooseBotMove(board, hand, "hard", cfg, makeRng(1), greedyWeights, ctx)!;
    const afterGreedy = bestReply(simulate(board, greedy, 1).board, oppHand, 0);
    expect(afterGreedy.clears).toBe(2);

    const smart = chooseBotMove(board, hand, "hard", cfg, makeRng(1), undefined, ctx)!;
    const afterSmart = bestReply(simulate(board, smart, 1).board, oppHand, 0);
    expect(afterSmart.clears).toBe(0);
    expect(afterSmart.gain).toBeLessThan(afterGreedy.gain);
  });

  it("без руки соперника в контексте ответ не просчитывается (ход как у жадного)", () => {
    const board = trapBoard();
    const hand = [piece("a0", "O")];
    const greedy = chooseBotMove(board, hand, "hard", cfg, makeRng(1), greedyWeights)!;
    const noCtx = chooseBotMove(board, hand, "hard", cfg, makeRng(1))!;
    expect([noCtx.r, noCtx.c]).toEqual([greedy.r, greedy.c]);
  });

  it("бокс (15) ценнее строки (10)", () => {
    // Палка закрывает либо бокс 0 (не хватает (0,0..2)), либо строку 8
    // (не хватает (8,0..3)).
    const board = emptyBoard();
    for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) if (r !== 0) fill(board, r, c);
    for (let c = 4; c < SIZE; c++) fill(board, 8, c);
    const move = chooseBotMove(board, [piece("a0", "I")], "hard", cfg, makeRng(1))!;
    const sim = simulate(board, move, 1);
    expect(sim.clears.boxes).toEqual([0]);
    expect(sim.clears.rows).toEqual([]);
  });

  it("держит комбо: при высоком комбо берёт очистку, а не placement-бонус", () => {
    // Квадрат закрывает бокс 4; палке очищать нечего. При комбо 0 и при
    // комбо 5 очистка выгоднее, и очки за неё считаются с текущим комбо.
    const board = emptyBoard();
    for (let r = 3; r < 6; r++)
      for (let c = 3; c < 6; c++) if (r === 5) fill(board, r, c);
    fill(board, 3, 5);
    fill(board, 4, 5);
    const hand = [piece("a0", "I"), piece("a1", "O")];
    const move = chooseBotMove(board, hand, "hard", cfg, makeRng(1), undefined, { combo: 5 })!;
    expect(move.type).toBe("O");
    expect(simulate(board, move, 1).clears.boxes).toEqual([4]);
  });

  describe("тупик соперника", () => {
    // Доска заполнена, кроме дыры 2×2 (под квадрат), щели 1×4 (под палку) и
    // одиночных клеток, из-за которых ни одна линия не закрывается. У бота
    // квадрат и палка, у соперника квадрат: квадрат бота в дыру оставляет
    // соперника без хода — партия кончается.
    const empties: Array<[number, number]> = [
      [0, 0], [0, 1], [1, 0], [1, 1],
      [8, 5], [8, 6], [8, 7], [8, 8],
      [2, 2], [4, 4], [0, 5], [1, 7], [5, 0], [7, 1], [8, 0], [3, 6], [0, 8], [6, 3], [6, 7],
    ];
    const build = (): Board => {
      const b = emptyBoard();
      for (let r = 0; r < SIZE; r++) for (let c = 0; c < SIZE; c++) fill(b, r, c);
      for (const [r, c] of empties) b[r][c] = { filled: false, owner: null };
      return b;
    };
    const hand = [piece("a0", "O"), piece("a1", "I")];
    const oppHand = [piece("b0", "O")];

    it("позиция построена верно: у бота ровно два хода, очисток нет", () => {
      const moves: CandidateMove[] = enumerateMoves(build(), hand, cfg);
      expect(moves.map((m) => m.type).sort()).toEqual(["I", "O"]);
      for (const m of moves) expect(simulate(build(), m, 1).clears.count).toBe(0);
    });

    it("ведя в счёте, запирает соперника", () => {
      const move = chooseBotMove(build(), hand, "hard", cfg, makeRng(1), undefined, {
        score: 100, oppScore: 0, oppHand,
      })!;
      expect(move.type).toBe("O");
      expect(enumerateMoves(simulate(build(), move, 1).board, oppHand, cfg).length).toBe(0);
    });

    it("проигрывая, партию не заканчивает", () => {
      const move = chooseBotMove(build(), hand, "hard", cfg, makeRng(1), undefined, {
        score: 0, oppScore: 100, oppHand,
      })!;
      expect(move.type).toBe("I");
    });
  });

  it("детерминирован и не трогает rng", () => {
    const board = emptyBoard();
    for (let i = 0; i < 30; i++) fill(board, i % SIZE, (i * 3) % SIZE);
    const hand = [piece("a0", "L"), piece("a1", "S"), piece("a2", "T")];
    const oppHand = [piece("b0", "J"), piece("b1", "I"), piece("b2", "Z")];
    const ctx = { combo: 2, score: 40, oppHand, oppCombo: 1, oppScore: 55 };
    let calls = 0;
    const counting = () => { calls++; return 0.5; };
    const a = chooseBotMove(board, hand, "hard", cfg, counting, undefined, ctx);
    const b = chooseBotMove(board, hand, "hard", cfg, makeRng(777), undefined, ctx);
    expect(calls).toBe(0);
    expect(a).toEqual(b);
  });
});
