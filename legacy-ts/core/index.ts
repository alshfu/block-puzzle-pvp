/**
 * BlockDuel 9x9 — игровое ядро (чистое, детерминированное, без зависимостей от UI).
 * Демоверсия. Тот же модуль предназначен к переиспользованию на клиенте и сервере.
 */

// ─────────────────────────────────────────────────────────────
// Типы
// ─────────────────────────────────────────────────────────────
export const SIZE = 9;

export type PieceType = "I" | "O" | "T" | "S" | "Z" | "J" | "L";
export type Coord = [number, number]; // [row, col]

export interface Cell {
  filled: boolean;
  owner: number | null; // 0 | 1 — только для подсветки
}

export type Board = Cell[][];

export type TimeoutPolicy = "forcePlace" | "skip";

export interface RuleConfig {
  handSize: number;        // K
  rotationEnabled: boolean;
  flipEnabled: boolean;
  sharedBag: boolean;      // false => у каждого свой мешок
  comboEnabled: boolean;
  comboCap: number;
  comboStep: number;
  perfectClearBonus: number;

  // ─── Расширенная система очков (v1.5+) ─────────────────────────────
  /** Базовые очки за каждый тип очистки (строки/столбцы/боксы 3×3). */
  scoreRowPts: number;
  scoreColPts: number;
  scoreBoxPts: number;
  /** Мультипликатор за multi-clear: за каждый clear сверх первого +N. */
  multiClearStep: number;
  /** Экспоненциальная добавка к combo-мультипликатору: 0.02 * max(0, combo-3)^2 */
  comboExpStep: number;
  /** Speed-бонус: если осталось > 50% времени хода, до +40% за «моментальный» ход. */
  speedBonusMax: number;
  /** Placement-бонус за тип фигуры (даётся даже без очисток). */
  placementBonus: Partial<Record<PieceType, number>>;

  // Blitz-таймер (ТЗ § 2.7.1). Само тиканье — на UI; ядро только хранит параметры
  // и предоставляет forcePlace для постановки на таймауте.
  turnTimerEnabled: boolean;
  turnTimeStart: number;   // секунд на первый ход
  turnTimeDecay: number;   // вычитаем за каждый полный раунд
  turnTimeMin: number;     // нижняя граница
  onTimeout: TimeoutPolicy;
}

export const DEFAULT_CONFIG: RuleConfig = {
  handSize: 3,
  rotationEnabled: true,
  flipEnabled: true,
  sharedBag: false,
  comboEnabled: true,
  comboCap: 10,
  comboStep: 0.1,
  perfectClearBonus: 25,
  scoreRowPts: 10,
  scoreColPts: 10,
  scoreBoxPts: 15,
  multiClearStep: 0.15,
  comboExpStep: 0.02,
  speedBonusMax: 0.4,
  placementBonus: { I: 5, L: 3, J: 3, T: 1, S: 1, Z: 1, O: 0 },
  turnTimerEnabled: true,
  turnTimeStart: 12.0,
  turnTimeDecay: 0.4,
  turnTimeMin: 3.0,
  onTimeout: "forcePlace",
};

/** Время на ход для заданного номера раунда (раунд = пара ходов обоих игроков). */
export function turnTimeForRound(round: number, cfg: RuleConfig): number {
  if (!cfg.turnTimerEnabled) return Infinity;
  const t = cfg.turnTimeStart - cfg.turnTimeDecay * Math.max(0, round);
  return Math.max(cfg.turnTimeMin, t);
}

export interface PieceInstance {
  id: string;       // уникальный id экземпляра в руке
  type: PieceType;
  cells: Coord[];   // нормализованные клетки в текущей ориентации
}

// ─────────────────────────────────────────────────────────────
// PRNG (детерминированный) — mulberry32
// ─────────────────────────────────────────────────────────────
export function makeRng(seed: number): () => number {
  let a = seed >>> 0;
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function shuffle<T>(arr: T[], rng: () => number): T[] {
  const a = arr.slice();
  for (let i = a.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

// ─────────────────────────────────────────────────────────────
// Фигуры (тетромино) — базовые офсеты
// ─────────────────────────────────────────────────────────────
export const BASE_SHAPES: Record<PieceType, Coord[]> = {
  I: [[0, 0], [0, 1], [0, 2], [0, 3]],
  O: [[0, 0], [0, 1], [1, 0], [1, 1]],
  T: [[0, 0], [0, 1], [0, 2], [1, 1]],
  S: [[0, 1], [0, 2], [1, 0], [1, 1]],
  Z: [[0, 0], [0, 1], [1, 1], [1, 2]],
  J: [[0, 0], [1, 0], [1, 1], [1, 2]],
  L: [[0, 2], [1, 0], [1, 1], [1, 2]],
};

export const ALL_TYPES: PieceType[] = ["I", "O", "T", "S", "Z", "J", "L"];

export function normalize(cells: Coord[]): Coord[] {
  const minR = Math.min(...cells.map((c) => c[0]));
  const minC = Math.min(...cells.map((c) => c[1]));
  return cells
    .map(([r, c]) => [r - minR, c - minC] as Coord)
    .sort((a, b) => a[0] - b[0] || a[1] - b[1]);
}

export function rotate90(cells: Coord[]): Coord[] {
  // (r,c) -> (c, -r)
  return normalize(cells.map(([r, c]) => [c, -r] as Coord));
}

export function flipH(cells: Coord[]): Coord[] {
  return normalize(cells.map(([r, c]) => [r, -c] as Coord));
}

function key(cells: Coord[]): string {
  return cells.map(([r, c]) => `${r},${c}`).join("|");
}

/** Все уникальные ориентации фигуры при заданных настройках. */
export function orientations(
  type: PieceType,
  rotationEnabled: boolean,
  flipEnabled: boolean
): Coord[][] {
  const seen = new Set<string>();
  const result: Coord[][] = [];
  let bases = [normalize(BASE_SHAPES[type])];
  if (flipEnabled) bases.push(flipH(BASE_SHAPES[type]));

  for (const base of bases) {
    let cur = base;
    const rots = rotationEnabled ? 4 : 1;
    for (let i = 0; i < rots; i++) {
      const k = key(cur);
      if (!seen.has(k)) {
        seen.add(k);
        result.push(cur);
      }
      cur = rotate90(cur);
    }
  }
  return result;
}

// ─────────────────────────────────────────────────────────────
// Мешок (7-bag)
// ─────────────────────────────────────────────────────────────
export class Bag {
  private queue: PieceType[] = [];
  private rng: () => number;
  private counter = 0;

  constructor(seed: number) {
    this.rng = makeRng(seed);
  }

  next(): PieceType {
    if (this.queue.length === 0) {
      this.queue = shuffle(ALL_TYPES, this.rng);
    }
    return this.queue.shift()!;
  }

  draw(): PieceInstance {
    const type = this.next();
    return this.makePiece(type);
  }

  /**
   * Draw фигуры с предпочтением «уникального типа» — если top of queue совпадает
   * с одним из переданных `avoidTypes`, ищем дальше в очереди и берём первый
   * не-конфликтующий. Если все остатки текущего мешка конфликтуют (бывает в
   * конце 7-bag, когда осталась пара одинаковых после ходов), берём top как
   * есть — повторов всё равно не избежать.
   *
   * Это сохраняет 7-bag fairness (каждая фигура появляется по разу в каждом
   * полном цикле), но локально приоритизирует разнообразие в руке.
   */
  drawAvoiding(avoidTypes: Set<PieceType>): PieceInstance {
    if (this.queue.length === 0) {
      this.queue = shuffle(ALL_TYPES, this.rng);
    }
    const idx = this.queue.findIndex((t) => !avoidTypes.has(t));
    if (idx === -1) {
      // Все в очереди — конфликтующие типы (или avoidTypes покрыл все 7).
      return this.draw();
    }
    const [type] = this.queue.splice(idx, 1);
    return this.makePiece(type);
  }

  private makePiece(type: PieceType): PieceInstance {
    return {
      id: `p${this.counter++}`,
      type,
      cells: normalize(BASE_SHAPES[type]),
    };
  }
}

// ─────────────────────────────────────────────────────────────
// Доска
// ─────────────────────────────────────────────────────────────
export function emptyBoard(): Board {
  return Array.from({ length: SIZE }, () =>
    Array.from({ length: SIZE }, () => ({ filled: false, owner: null }))
  );
}

export function cloneBoard(b: Board): Board {
  return b.map((row) => row.map((c) => ({ ...c })));
}

export function canPlace(board: Board, cells: Coord[], r: number, c: number): boolean {
  for (const [dr, dc] of cells) {
    const rr = r + dr, cc = c + dc;
    if (rr < 0 || rr >= SIZE || cc < 0 || cc >= SIZE) return false;
    if (board[rr][cc].filled) return false;
  }
  return true;
}

export function place(board: Board, cells: Coord[], r: number, c: number, owner: number): void {
  for (const [dr, dc] of cells) {
    board[r + dr][c + dc] = { filled: true, owner };
  }
}

export interface ClearResult {
  count: number;     // число очищенных единиц (строк+столбцов+боксов)
  cleared: Coord[];  // уникальные клетки к очистке
  rows: number[];
  cols: number[];
  boxes: number[];
}

export function findClears(board: Board): ClearResult {
  const rows: number[] = [];
  const cols: number[] = [];
  const boxes: number[] = [];

  for (let r = 0; r < SIZE; r++) {
    if (board[r].every((c) => c.filled)) rows.push(r);
  }
  for (let c = 0; c < SIZE; c++) {
    let full = true;
    for (let r = 0; r < SIZE; r++) if (!board[r][c].filled) { full = false; break; }
    if (full) cols.push(c);
  }
  for (let b = 0; b < SIZE; b++) {
    const br = Math.floor(b / 3) * 3, bc = (b % 3) * 3;
    let full = true;
    for (let r = 0; r < 3 && full; r++)
      for (let c = 0; c < 3; c++)
        if (!board[br + r][bc + c].filled) { full = false; break; }
    if (full) boxes.push(b);
  }

  const set = new Set<string>();
  const add = (r: number, c: number) => set.add(`${r},${c}`);
  for (const r of rows) for (let c = 0; c < SIZE; c++) add(r, c);
  for (const c of cols) for (let r = 0; r < SIZE; r++) add(r, c);
  for (const b of boxes) {
    const br = Math.floor(b / 3) * 3, bc = (b % 3) * 3;
    for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) add(br + r, bc + c);
  }
  const cleared = [...set].map((s) => s.split(",").map(Number) as Coord);
  return { count: rows.length + cols.length + boxes.length, cleared, rows, cols, boxes };
}

export function applyClears(board: Board, cleared: Coord[]): void {
  for (const [r, c] of cleared) board[r][c] = { filled: false, owner: null };
}

export function isPerfectClear(board: Board): boolean {
  for (let r = 0; r < SIZE; r++)
    for (let c = 0; c < SIZE; c++)
      if (board[r][c].filled) return false;
  return true;
}

// ─────────────────────────────────────────────────────────────
// Очки
// ─────────────────────────────────────────────────────────────
/**
 * Базовый scoring API (legacy, без breakdown). Использует расширенную
 * формулу v1.5+: typed-base (rows/cols/boxes раздельно), multi-clear-mult,
 * exp-combo. Бот зовёт эту версию (нет данных про фигуру/таймер).
 *
 * Для UI в реальной игре используется scoreMoveDetailed — даёт breakdown.
 */
export function scoreForMove(
  N: number,
  comboCounter: number,
  perfect: boolean,
  cfg: RuleConfig,
): number {
  if (N === 0 && !perfect) return 0;
  // legacy упрощение: распределяем N на rows/cols равномерно; для бота это
  // достаточно точно — он сравнивает порядки. Box-бонус не учитываем (бот
  // не знает breakdown). Цель — backward-совместимый scoring.
  const base = N * cfg.scoreRowPts;
  const multiClearMult = 1 + Math.max(0, N - 1) * cfg.multiClearStep;
  const comboMult = cfg.comboEnabled
    ? 1 + cfg.comboStep * Math.min(comboCounter, cfg.comboCap)
        + cfg.comboExpStep * Math.max(0, comboCounter - 3) ** 2
    : 1;
  const perfectBonus = perfect ? cfg.perfectClearBonus : 0;
  return Math.round(base * multiClearMult * comboMult) + perfectBonus;
}

export interface ScoreInput {
  rows: number;
  cols: number;
  boxes: number;
  pieceType: PieceType;
  combo: number;
  perfect: boolean;
  /** Доля оставшегося времени хода (0..1). undefined если таймер отключён. */
  timeRatio?: number;
  cfg: RuleConfig;
}

export interface ScoreBreakdown {
  total: number;
  /** «Базовые» очки за очищенные ряды/столбцы/боксы до мультипликаторов. */
  base: number;
  /** Placement-бонус за тип фигуры (даже если ничего не очистил). */
  placement: number;
  /** Мультипликатор за multi-clear (1.0 если очистка одна). */
  multiClearMult: number;
  /** Комбо-мультипликатор (linear + экспоненциальный после 3). */
  comboMult: number;
  /** Speed-мультипликатор (≤ 1 + speedBonusMax при моментальном ходе). */
  speedMult: number;
  /** Фиксированный бонус за perfect clear. */
  perfectBonus: number;
}

/**
 * Полная детализированная формула v1.5+:
 *   base       = rows*scoreRowPts + cols*scoreColPts + boxes*scoreBoxPts
 *   multiClear = 1 + max(0, N-1) * multiClearStep
 *   combo      = 1 + comboStep*min(combo,cap) + comboExpStep*max(0, combo-3)²
 *   speed      = 1 + speedBonusMax * max(0, timeRatio-0.5)*2     (timeRatio>0.5)
 *   total      = round(base * multiClear * combo * speed) + placement + perfectBonus
 *
 * Placement-бонус даётся всегда (placement bonus за активность), даже без очисток.
 */
export function scoreMoveDetailed(input: ScoreInput): ScoreBreakdown {
  const { rows, cols, boxes, pieceType, combo, perfect, timeRatio, cfg } = input;
  const N = rows + cols + boxes;
  const base = rows * cfg.scoreRowPts + cols * cfg.scoreColPts + boxes * cfg.scoreBoxPts;
  const multiClearMult = 1 + Math.max(0, N - 1) * cfg.multiClearStep;
  const comboMult = cfg.comboEnabled
    ? 1 + cfg.comboStep * Math.min(combo, cfg.comboCap)
        + cfg.comboExpStep * Math.max(0, combo - 3) ** 2
    : 1;
  let speedMult = 1;
  if (cfg.turnTimerEnabled && typeof timeRatio === "number" && Number.isFinite(timeRatio)) {
    const r = Math.max(0, Math.min(1, timeRatio));
    if (r > 0.5) speedMult = 1 + cfg.speedBonusMax * (r - 0.5) * 2;
  }
  const placement = cfg.placementBonus[pieceType] ?? 0;
  const perfectBonus = perfect ? cfg.perfectClearBonus : 0;
  const total = Math.round(base * multiClearMult * comboMult * speedMult) + placement + perfectBonus;
  return { total, base, placement, multiClearMult, comboMult, speedMult, perfectBonus };
}

// ─────────────────────────────────────────────────────────────
// Перебор допустимых ходов / проверка тупика
// ─────────────────────────────────────────────────────────────
export interface CandidateMove {
  pieceId: string;
  type: PieceType;
  cells: Coord[];
  r: number;
  c: number;
}

export function enumerateMoves(
  board: Board,
  hand: PieceInstance[],
  cfg: RuleConfig
): CandidateMove[] {
  const moves: CandidateMove[] = [];
  for (const piece of hand) {
    for (const oriented of orientations(piece.type, cfg.rotationEnabled, cfg.flipEnabled)) {
      const maxR = Math.max(...oriented.map((x) => x[0]));
      const maxC = Math.max(...oriented.map((x) => x[1]));
      for (let r = 0; r + maxR < SIZE; r++) {
        for (let c = 0; c + maxC < SIZE; c++) {
          if (canPlace(board, oriented, r, c)) {
            moves.push({ pieceId: piece.id, type: piece.type, cells: oriented, r, c });
          }
        }
      }
    }
  }
  return moves;
}

export function pieceHasMove(board: Board, piece: PieceInstance, cfg: RuleConfig): boolean {
  return hasAnyMove(board, [piece], cfg);
}

export function hasAnyMove(board: Board, hand: PieceInstance[], cfg: RuleConfig): boolean {
  for (const piece of hand) {
    for (const oriented of orientations(piece.type, cfg.rotationEnabled, cfg.flipEnabled)) {
      const maxR = Math.max(...oriented.map((x) => x[0]));
      const maxC = Math.max(...oriented.map((x) => x[1]));
      for (let r = 0; r + maxR < SIZE; r++)
        for (let c = 0; c + maxC < SIZE; c++)
          if (canPlace(board, oriented, r, c)) return true;
    }
  }
  return false;
}

// ─────────────────────────────────────────────────────────────
// Бот (3 уровня)
// ─────────────────────────────────────────────────────────────
export type BotLevel = "easy" | "medium" | "hard";

export interface BotWeights {
  gain: number;       // вес очков, заработанных ходом
  nearLines: number;  // вес «заготовок» (строки/столбцы/боксы, которым не хватает 1–2)
  holes: number;      // штраф за «дырки»
  oppThreat: number;  // штраф за то, что мы дарим сопернику простую очистку (Hard)
  noise: number;      // микрошум для разнообразия
  easyClearProb: number; // вероятность для Easy схватить очевидную очистку
  // ─── Только Hard (поиск с просмотром вперёд). У Easy/Medium не заданы. ───
  /** Сколько лучших по 1-ply оценке кандидатов раскрывать вглубь. */
  searchWidth?: number;
  /** Штраф за очки лучшего ответа соперника (его рука и комбо — открытая информация). */
  oppReply?: number;
  /** Вес очков нашего лучшего следующего хода оставшейся рукой. */
  followUp?: number;
  /** Бонус/штраф за ход, после которого соперник в тупике (партия кончается). */
  deadlock?: number;
}

/**
 * Что бот знает о партии помимо доски и своей руки. Всё это — открытая
 * информация (руки, комбо и счёт обоих игроков видны на экране). Использует
 * только Hard; без контекста Hard считает комбо нулевыми, а ответ соперника
 * не просчитывает.
 */
export interface BotContext {
  /** Текущее комбо бота. */
  combo?: number;
  /** Счёт бота. */
  score?: number;
  /** Рука соперника. */
  oppHand?: PieceInstance[];
  /** Текущее комбо соперника. */
  oppCombo?: number;
  /** Счёт соперника. */
  oppScore?: number;
}

/**
 * Веса откалиброваны bot-vs-bot прогонами (tools/bot-sim.ts), 1000 партий на пару,
 * очки по полной формуле `scoreMoveDetailed` (как в игре и на сервере).
 * Easy/Medium — жадная оценка одного хода (не менялись). Hard — поиск с
 * просмотром вперёд, см. `chooseHardMove`. Все веса Hard — двоично-рациональные
 * (кратны 1/4): арифметика оценки точная, поэтому TS и Dart дают один ход.
 * Результаты калибровки — в шапке `tools/bot-sim.ts`.
 */
export const BOT_WEIGHTS: Record<BotLevel, BotWeights> = {
  easy:   { gain:  6, nearLines: 0.0, holes: 0.0, oppThreat: 0.0, noise: 0,    easyClearProb: 0.30 },
  medium: { gain: 10, nearLines: 1.0, holes: 4.0, oppThreat: 0.0, noise: 0.01, easyClearProb: 0    },
  hard:   {
    gain: 16, nearLines: 1.75, holes: 6.0, oppThreat: 1.25, noise: 0, easyClearProb: 0,
    searchWidth: 24, oppReply: 16, followUp: 8, deadlock: 100000,
  },
};

export function countHoles(board: Board): number {
  let holes = 0;
  for (let r = 0; r < SIZE; r++)
    for (let c = 0; c < SIZE; c++) {
      if (board[r][c].filled) continue;
      const blocked =
        (r === 0 || board[r - 1][c].filled) &&
        (r === SIZE - 1 || board[r + 1][c].filled) &&
        (c === 0 || board[r][c - 1].filled) &&
        (c === SIZE - 1 || board[r][c + 1].filled);
      if (blocked) holes++;
    }
  return holes;
}

export function nearLines(board: Board): number {
  let score = 0;
  const credit = (missing: number) => (missing === 1 ? 3 : missing === 2 ? 1 : 0);
  for (let r = 0; r < SIZE; r++) {
    let filled = 0;
    for (let c = 0; c < SIZE; c++) if (board[r][c].filled) filled++;
    score += credit(SIZE - filled);
  }
  for (let c = 0; c < SIZE; c++) {
    let filled = 0;
    for (let r = 0; r < SIZE; r++) if (board[r][c].filled) filled++;
    score += credit(SIZE - filled);
  }
  for (let b = 0; b < SIZE; b++) {
    const br = Math.floor(b / 3) * 3, bc = (b % 3) * 3;
    let filled = 0;
    for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) if (board[br + r][bc + c].filled) filled++;
    score += credit(9 - filled);
  }
  return score;
}

/** Симулирует ход и возвращает {board, clears, perfect}. */
export function simulate(board: Board, move: CandidateMove, owner: number) {
  const b = cloneBoard(board);
  place(b, move.cells, move.r, move.c, owner);
  const clears = findClears(b);
  applyClears(b, clears.cleared);
  return { board: b, clears, perfect: isPerfectClear(b) };
}

/**
 * Дешёвая эвристика угрозы: число строк/столбцов/боксов, которым осталось ровно
 * одна пустая клетка. На таких линиях соперник почти наверняка возьмёт очистку
 * любой подходящей фигурой. Используется как штраф «не дари сопернику почти-готовое».
 */
export function opponentThreatGain(board: Board): number {
  let n = 0;
  for (let r = 0; r < SIZE; r++) {
    let filled = 0;
    for (let c = 0; c < SIZE; c++) if (board[r][c].filled) filled++;
    if (filled === SIZE - 1) n++;
  }
  for (let c = 0; c < SIZE; c++) {
    let filled = 0;
    for (let r = 0; r < SIZE; r++) if (board[r][c].filled) filled++;
    if (filled === SIZE - 1) n++;
  }
  for (let b = 0; b < SIZE; b++) {
    const br = Math.floor(b / 3) * 3, bc = (b % 3) * 3;
    let filled = 0;
    for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) if (board[br + r][bc + c].filled) filled++;
    if (filled === 8) n++;
  }
  return n;
}

export function chooseBotMove(
  board: Board,
  hand: PieceInstance[],
  level: BotLevel,
  cfg: RuleConfig,
  rng: () => number,
  weightsOverride?: BotWeights,
  ctx?: BotContext,
): CandidateMove | null {
  const w = weightsOverride ?? BOT_WEIGHTS[level];
  if (level === "hard") return chooseHardMove(board, hand, cfg, w, ctx);

  const moves = enumerateMoves(board, hand, cfg);
  if (moves.length === 0) return null;

  if (level === "easy") {
    if (rng() < w.easyClearProb) {
      const scoring = moves.filter((m) => simulate(board, m, 1).clears.count > 0);
      if (scoring.length) return scoring[Math.floor(rng() * scoring.length)];
    }
    return moves[Math.floor(rng() * moves.length)];
  }

  let best: CandidateMove | null = null;
  let bestScore = -Infinity;
  for (const m of moves) {
    const sim = simulate(board, m, 1);
    const gain = scoreForMove(sim.clears.count, 0, sim.perfect, cfg);
    let s =
      w.gain * gain +
      w.nearLines * nearLines(sim.board) -
      w.holes * countHoles(sim.board);
    if (w.oppThreat > 0) {
      s -= w.oppThreat * opponentThreatGain(sim.board);
    }
    if (w.noise > 0) s += (rng() - 0.5) * w.noise;
    if (s > bestScore) { bestScore = s; best = m; }
  }
  return best;
}

// ─────────────────────────────────────────────────────────────
// Hard: поиск с просмотром вперёд на битовой доске
// ─────────────────────────────────────────────────────────────
//
// Доска для поиска — 9 чисел по 9 бит (бит c строки r = клетка занята).
// Все операции целочисленные и помещаются в 32 бита, поэтому одинаковы в
// JS, Dart VM и dart2js. Порядок перебора ходов совпадает с enumerateMoves
// (фигура → ориентация → строка → столбец): от него зависит выбор при равных
// оценках.

/** Маска полной строки (9 бит). */
const FULL_ROW = 511;

/** Число единичных бит для каждого 9-битного числа. */
const POP9: number[] = (() => {
  const t: number[] = [];
  for (let i = 0; i < 512; i++) {
    let n = 0;
    for (let b = 0; b < SIZE; b++) if ((i >> b) & 1) n++;
    t.push(n);
  }
  return t;
})();

/** Доска → битовые строки. */
export function boardToBits(board: Board): number[] {
  const rows: number[] = [];
  for (let r = 0; r < SIZE; r++) {
    let m = 0;
    for (let c = 0; c < SIZE; c++) if (board[r][c].filled) m |= 1 << c;
    rows.push(m);
  }
  return rows;
}

/** Ориентация фигуры в битовом виде. */
interface BitShape {
  piece: PieceInstance;
  cells: Coord[];
  /** Маска каждой строки фигуры (бит dc). */
  masks: number[];
  /** Высота и ширина. */
  h: number;
  w: number;
}

/** Все ориентации руки в порядке enumerateMoves. */
function handShapes(hand: PieceInstance[], cfg: RuleConfig): BitShape[] {
  const out: BitShape[] = [];
  for (const piece of hand) {
    for (const cells of orientations(piece.type, cfg.rotationEnabled, cfg.flipEnabled)) {
      let maxR = 0;
      let maxC = 0;
      for (const [dr, dc] of cells) {
        if (dr > maxR) maxR = dr;
        if (dc > maxC) maxC = dc;
      }
      const masks: number[] = [];
      for (let i = 0; i <= maxR; i++) masks.push(0);
      for (const [dr, dc] of cells) masks[dr] |= 1 << dc;
      out.push({ piece, cells, masks, h: maxR + 1, w: maxC + 1 });
    }
  }
  return out;
}

/** Встаёт ли фигура якорем в (r, c). Границы проверяет вызывающий. */
function fitsBits(rows: number[], masks: number[], r: number, c: number): boolean {
  for (let i = 0; i < masks.length; i++) {
    if ((rows[r + i] & (masks[i] << c)) !== 0) return false;
  }
  return true;
}

/**
 * Ставит фигуру и применяет очистки; результат пишет в `out` (9 чисел).
 * Возвращает упакованный итог: строки | столбцы << 4 | боксы << 8 |
 * perfect << 12. Ноль — очисток не было.
 */
function simBits(rows: number[], masks: number[], r: number, c: number, out: number[]): number {
  for (let i = 0; i < SIZE; i++) out[i] = rows[i];
  for (let i = 0; i < masks.length; i++) out[r + i] |= masks[i] << c;

  let rowFull = 0;
  let nRows = 0;
  let colFull = FULL_ROW;
  for (let i = 0; i < SIZE; i++) {
    const v = out[i];
    if (v === FULL_ROW) { rowFull |= 1 << i; nRows++; }
    colFull &= v;
  }
  let boxFull = 0;
  let nBoxes = 0;
  for (let k = 0; k < 3; k++) {
    const a = out[k * 3] & out[k * 3 + 1] & out[k * 3 + 2];
    if (a === 0) continue;
    for (let j = 0; j < 3; j++) {
      if (((a >> (j * 3)) & 7) === 7) { boxFull |= 1 << (k * 3 + j); nBoxes++; }
    }
  }
  const nCols = POP9[colFull];
  if (nRows + nCols + nBoxes === 0) return 0;

  const keep = FULL_ROW ^ colFull;
  for (let i = 0; i < SIZE; i++) {
    out[i] = ((rowFull >> i) & 1) === 1 ? 0 : out[i] & keep;
  }
  for (let b = 0; b < SIZE; b++) {
    if (((boxFull >> b) & 1) === 0) continue;
    const br = Math.floor(b / 3) * 3;
    const boxKeep = FULL_ROW ^ (7 << ((b % 3) * 3));
    for (let i = 0; i < 3; i++) out[br + i] &= boxKeep;
  }
  let any = 0;
  for (let i = 0; i < SIZE; i++) any |= out[i];
  return nRows | (nCols << 4) | (nBoxes << 8) | (any === 0 ? 1 << 12 : 0);
}

/**
 * Очки за ход по настоящей формуле игры (`scoreMoveDetailed`): типы линий,
 * multi-clear, текущее комбо, placement-бонус, perfect. Speed-бонус не
 * учитывается (он от таймера, а не от позиции). `packed` — итог simBits.
 */
function hardGain(packed: number, type: PieceType, combo: number, cfg: RuleConfig): number {
  if (packed === 0) return cfg.placementBonus[type] ?? 0;
  return scoreMoveDetailed({
    rows: packed & 15,
    cols: (packed >> 4) & 15,
    boxes: (packed >> 8) & 15,
    pieceType: type,
    combo,
    perfect: ((packed >> 12) & 1) === 1,
    cfg,
  }).total;
}

/** Сколько пустых клеток в линии k: 0..8 строки, 9..17 столбцы, 18..26 боксы. */
function missingInLine(rows: number[], k: number): number {
  if (k < SIZE) return SIZE - POP9[rows[k]];
  if (k < 2 * SIZE) {
    const c = k - SIZE;
    let filled = 0;
    for (let r = 0; r < SIZE; r++) filled += (rows[r] >> c) & 1;
    return SIZE - filled;
  }
  const b = k - 2 * SIZE;
  const br = Math.floor(b / 3) * 3;
  const bc = (b % 3) * 3;
  let filled = 0;
  for (let i = 0; i < 3; i++) filled += POP9[(rows[br + i] >> bc) & 7];
  return SIZE - filled;
}

/** `nearLines` на битовой доске (то же значение). */
export function nearLinesBits(rows: number[]): number {
  let score = 0;
  for (let k = 0; k < 3 * SIZE; k++) {
    const missing = missingInLine(rows, k);
    if (missing === 1) score += 3;
    else if (missing === 2) score += 1;
  }
  return score;
}

/** `opponentThreatGain` на битовой доске (то же значение). */
export function threatBits(rows: number[]): number {
  let n = 0;
  for (let k = 0; k < 3 * SIZE; k++) if (missingInLine(rows, k) === 1) n++;
  return n;
}

/** `countHoles` на битовой доске (то же значение). */
export function holesBits(rows: number[]): number {
  let holes = 0;
  for (let r = 0; r < SIZE; r++) {
    const v = rows[r];
    const up = r === 0 ? FULL_ROW : rows[r - 1];
    const down = r === SIZE - 1 ? FULL_ROW : rows[r + 1];
    const left = ((v << 1) | 1) & FULL_ROW;
    const right = (v >> 1) | (1 << (SIZE - 1));
    holes += POP9[(FULL_ROW ^ v) & up & down & left & right];
  }
  return holes;
}

/**
 * Лучший по очкам ход набора фигур на доске `rows` при комбо `combo`.
 * Возвращает очки (−1, если ходов нет). При равенстве берётся первый по
 * порядку перебора; доска после него копируется в `outBoard`.
 */
function bestGainBits(
  rows: number[],
  shapes: BitShape[],
  skipPieceId: string | null,
  combo: number,
  cfg: RuleConfig,
  scratch: number[],
  outBoard: number[],
): number {
  let best = -1;
  for (const sh of shapes) {
    if (skipPieceId !== null && sh.piece.id === skipPieceId) continue;
    for (let r = 0; r + sh.h <= SIZE; r++) {
      for (let c = 0; c + sh.w <= SIZE; c++) {
        if (!fitsBits(rows, sh.masks, r, c)) continue;
        const packed = simBits(rows, sh.masks, r, c, scratch);
        const g = hardGain(packed, sh.piece.type, combo, cfg);
        if (g > best) {
          best = g;
          for (let i = 0; i < SIZE; i++) outBoard[i] = scratch[i];
        }
      }
    }
  }
  return best;
}

/**
 * Ход уровня Hard. Два этапа:
 *
 * 1. Все ходы оцениваются на один ход вперёд:
 *      gain·очки + nearLines·заготовки − holes·дырки − oppThreat·угрозы,
 *    где очки — по настоящей формуле с текущим комбо бота.
 * 2. `searchWidth` лучших раскрываются вглубь:
 *      − oppReply · очки лучшего ответа соперника (его рука, его комбо);
 *      + followUp · очки нашего лучшего следующего хода оставшейся рукой на
 *        доске после этого ответа (комбо +1, если ход очищал, иначе 0);
 *      ± deadlock, если соперник после хода в тупике: партия кончается, и
 *        бот выигрывает или проигрывает по счёту.
 *
 * Rng не используется: ход полностью определён входами. Равные оценки
 * разрешает порядок перебора (раньше — лучше).
 */
function chooseHardMove(
  board: Board,
  hand: PieceInstance[],
  cfg: RuleConfig,
  w: BotWeights,
  ctx?: BotContext,
): CandidateMove | null {
  const rows = boardToBits(board);
  const myCombo = ctx?.combo ?? 0;
  const oppCombo = ctx?.oppCombo ?? 0;
  const myShapes = handShapes(hand, cfg);
  const oppShapes = handShapes(ctx?.oppHand ?? [], cfg);
  const b1: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0];
  const b2: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0];
  const b3: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0];
  const scratch: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 0];

  // Этап 1. Параллельные массивы: кандидат i = (shape, r, c, оценка, очки, очищал).
  const cShape: number[] = [];
  const cR: number[] = [];
  const cC: number[] = [];
  const cScore: number[] = [];
  const cGain: number[] = [];
  const cCleared: boolean[] = [];
  for (let si = 0; si < myShapes.length; si++) {
    const sh = myShapes[si];
    for (let r = 0; r + sh.h <= SIZE; r++) {
      for (let c = 0; c + sh.w <= SIZE; c++) {
        if (!fitsBits(rows, sh.masks, r, c)) continue;
        const packed = simBits(rows, sh.masks, r, c, b1);
        const gain = hardGain(packed, sh.piece.type, myCombo, cfg);
        let s =
          w.gain * gain +
          w.nearLines * nearLinesBits(b1) -
          w.holes * holesBits(b1);
        s -= w.oppThreat * threatBits(b1);
        cShape.push(si);
        cR.push(r);
        cC.push(c);
        cScore.push(s);
        cGain.push(gain);
        cCleared.push(packed !== 0);
      }
    }
  }
  const n = cScore.length;
  if (n === 0) return null;

  // Отбор лучших: по оценке, при равенстве — по порядку перебора. Компаратор
  // полный (без равных элементов), так что стабильность сортировки не важна.
  const order: number[] = [];
  for (let i = 0; i < n; i++) order.push(i);
  order.sort((a, b) => (cScore[a] !== cScore[b] ? (cScore[a] > cScore[b] ? -1 : 1) : a - b));
  const width = Math.min(n, Math.max(1, w.searchWidth ?? 1));

  // Этап 2.
  const wOpp = w.oppReply ?? 0;
  const wFollow = w.followUp ?? 0;
  const wDeadlock = w.deadlock ?? 0;
  const haveOpp = oppShapes.length > 0;
  let best = -1;
  let bestScore = -Infinity;
  for (let k = 0; k < width; k++) {
    const i = order[k];
    const sh = myShapes[cShape[i]];
    simBits(rows, sh.masks, cR[i], cC[i], b1);
    let s = cScore[i];

    // Ответ соперника. b2 — доска после него (или b1, если отвечать нечем).
    for (let j = 0; j < SIZE; j++) b2[j] = b1[j];
    let deadlocked = false;
    if (haveOpp) {
      const oppGain = bestGainBits(b1, oppShapes, null, oppCombo, cfg, scratch, b2);
      if (oppGain < 0) {
        deadlocked = true;
        const diff = (ctx?.score ?? 0) + cGain[i] - (ctx?.oppScore ?? 0);
        if (diff > 0) s += wDeadlock;
        else if (diff < 0) s -= wDeadlock;
      } else {
        s -= wOpp * oppGain;
      }
    }

    // Наш следующий ход оставшейся рукой.
    if (!deadlocked && wFollow !== 0) {
      const nextCombo = cCleared[i] ? myCombo + 1 : 0;
      const follow = bestGainBits(b2, myShapes, sh.piece.id, nextCombo, cfg, scratch, b3);
      if (follow > 0) s += wFollow * follow;
    }

    if (s > bestScore || (s === bestScore && i < best)) {
      bestScore = s;
      best = i;
    }
  }

  const sh = myShapes[cShape[best]];
  return { pieceId: sh.piece.id, type: sh.piece.type, cells: sh.cells, r: cR[best], c: cC[best] };
}

// ─────────────────────────────────────────────────────────────
// Force-place на таймауте (ТЗ § 2.7.1)
// ─────────────────────────────────────────────────────────────
/**
 * Возвращает случайный валидный ход из руки. Если preferredPieceId задан и эта
 * фигура ещё может встать — выбирается её случайная валидная позиция; иначе —
 * случайная валидная пара (фигура, позиция) из всей руки. `null` => тупик.
 */
export function forcePlace(
  board: Board,
  hand: PieceInstance[],
  cfg: RuleConfig,
  rng: () => number,
  preferredPieceId?: string
): CandidateMove | null {
  const all = enumerateMoves(board, hand, cfg);
  if (all.length === 0) return null;
  if (preferredPieceId) {
    const subset = all.filter((m) => m.pieceId === preferredPieceId);
    if (subset.length > 0) return subset[Math.floor(rng() * subset.length)];
  }
  return all[Math.floor(rng() * all.length)];
}
