/**
 * Игровая комната — экземпляр на один матч. Авторитативный gameplay,
 * та же логика что в ядре (src/core).
 *
 * Hardening перед Steam:
 *   - слот определяется по roomToken (id из hello вторичен): проверенные
 *     игроки с серверным id `steam:…`/`fb:…` входят старым hello без правок;
 *   - reconnect с верным токеном ЗАМЕНЯЕТ прежнее соединение слота, даже если
 *     оно ещё выглядит открытым (обрыв без TCP-FIN);
 *   - опустевшая комната с идущим матчем живёт `RECONNECT_GRACE_MS`: вернулся
 *     один — не вернувшийся проигрывает; не вернулся никто — комната
 *     удаляется без результата;
 *   - правила матча задаёт сервер; cfg от клиента принимается только там, где
 *     это разрешено явно (`allowClientCfg`), и делает матч нерейтинговым;
 *   - в отчёт о матче уходит число ходов и флаг rateable — рейтинг решает
 *     лидерборд (анти-фарм), а клиент получает `result.rated`.
 */
import {
  applyClears,
  Bag,
  canPlace,
  cloneBoard,
  DEFAULT_CONFIG,
  emptyBoard,
  findClears,
  hasAnyMove,
  isPerfectClear,
  normalize,
  orientations,
  place,
  scoreMoveDetailed,
  type Board,
  type Coord,
  type PieceInstance,
  type RuleConfig,
} from "../legacy-ts/core";
import type {
  MatchSeed,
  OnlineGameState,
  OnlinePlayerView,
  OnlineProfile,
  RoomClient2Server,
  RoomServer2Client,
} from "../party/protocol";
import { randomInt } from "node:crypto";
import {
  hasReservedIdPrefix,
  isValidMoveInput,
  isValidProfile,
  RateLimiter,
  RECONNECT_GRACE_MS,
} from "./limits";
import type { MatchOutcome, MatchReport, UnratedReason } from "./protocol_ext";
import type { Conn } from "./types";

const TURN_TIME_MS = 60_000;

/** SEC-2: жёсткое требование roomToken в hello (включается на проде после
 *  раскатки клиентов). По умолчанию off — токен валидируется, только если
 *  прислан, чтобы не сломать ещё не обновлённые клиенты. */
const REQUIRE_ROOM_TOKEN = process.env.REQUIRE_ROOM_TOKEN === "1";

type EndReason = "deadlock" | "timeout" | "resign";

export interface RoomOptions {
  /** Разрешить первому hello задать cfg (handSize/rotation/flip). По умолчанию
   *  выключено: правила рейтингового матча задаёт сервер. */
  allowClientCfg?: boolean;
  /** false — матч заведомо нерейтинговый (например, непроверенный игрок). */
  rateable?: boolean;
  unratedReason?: UnratedReason;
  /** Сколько ждать возврата игроков в опустевший начатый матч (мс). */
  graceMs?: number;
  /** Начатый матч брошен обоими и удалён без результата (для журнала). */
  onAbandoned?: (info: { roomId: string; ids: [string, string]; moves: number }) => void;
}

interface ServerPlayer {
  profile: OnlineProfile;
  score: number;
  combo: number;
  hand: PieceInstance[];
  conn?: Conn;
}

interface MatchState {
  matchSeed: number;
  cfg: RuleConfig;
  board: Board;
  players: [ServerPlayer, ServerPlayer];
  bags: [Bag, Bag];
  current: 0 | 1;
  turnCount: number;
  status: "waiting" | "playing" | "over";
  result?: {
    winner: 0 | 1 | -1;
    scores: [number, number];
    reason?: EndReason;
    elos?: [number, number];
    /** Пошёл ли матч в рейтинг (необязательное поле для новых клиентов). */
    rated?: boolean;
    unratedReason?: UnratedReason;
  };
  lastClearedCells: Coord[];
  turnDeadline: number;
  rematchWanted: [boolean, boolean];
  participants: [OnlineProfile, OnlineProfile];
  /** Клиентский cfg изменил правила по умолчанию → матч нерейтинговый. */
  customCfg: boolean;
}

export class Room {
  state: MatchState;
  private timer: NodeJS.Timeout | null = null;
  private limiter = new RateLimiter();
  /** Таймер ожидания возврата игроков в опустевший начатый матч. */
  private graceTimer: NodeJS.Timeout | null = null;
  /** Остаток времени хода, замороженный на время, пока в комнате никого нет. */
  private frozenTurnMs: number | null = null;
  private gone = false;
  private readonly opts: RoomOptions;

  constructor(
    public readonly id: string,
    seed: MatchSeed,
    private tokens: [string, string],
    private onMatchOver: (report: MatchReport) => [number, number] | MatchOutcome,
    private onAllGone: () => void,
    opts: RoomOptions = {},
  ) {
    this.opts = opts;
    this.state = this.init(seed);
  }

  /** Останавливает все таймеры комнаты (при удалении из реестра). */
  dispose(): void {
    this.stopTimer();
    this.clearGrace();
  }

  private init(seed: MatchSeed): MatchState {
    const cfg: RuleConfig = { ...DEFAULT_CONFIG, turnTimerEnabled: false };
    const bags: [Bag, Bag] = [new Bag(seed.matchSeed + 11), new Bag(seed.matchSeed + 99)];
    const fillHand = (bag: Bag, size: number): PieceInstance[] => {
      const out: PieceInstance[] = [];
      while (out.length < size) {
        out.push(bag.drawAvoiding(new Set(out.map((p) => p.type))));
      }
      return out;
    };
    const makeP = (p: OnlineProfile, bag: Bag): ServerPlayer => ({
      profile: p,
      score: 0,
      combo: 0,
      hand: fillHand(bag, cfg.handSize),
    });
    return {
      matchSeed: seed.matchSeed,
      cfg,
      board: emptyBoard(),
      players: [makeP(seed.participants[0], bags[0]), makeP(seed.participants[1], bags[1])],
      bags,
      current: 0,
      turnCount: 0,
      status: "waiting",
      lastClearedCells: [],
      turnDeadline: Date.now() + TURN_TIME_MS,
      rematchWanted: [false, false],
      participants: [seed.participants[0], seed.participants[1]],
      customCfg: false,
    };
  }

  handleConnection(conn: Conn): void {
    conn.on("message", (data) => {
      if (!this.limiter.allow(conn)) return; // H4: дропаем флуд
      let msg: RoomClient2Server;
      try {
        msg = JSON.parse(String(data));
      } catch {
        return;
      }
      this.onMessage(conn, msg);
    });
    conn.on("close", () => {
      const slot = this.state.players.findIndex((p) => p.conn === conn);
      // Соединение так и не заняло слот (не прислало hello) либо уже заменено
      // новым — на комнату оно не влияет. Раньше такой close удалял
      // waiting-комнату из-под игроков, которые ещё только подключались.
      if (slot === -1) return;
      this.state.players[slot].conn = undefined;
      this.dropRematchWish(slot as 0 | 1);
      this.notifyOpponentLeft(slot);
      if (this.state.players.every((p) => !p.conn)) this.onEmpty();
    });
  }

  /** В комнате не осталось ни одного соединения. */
  private onEmpty(): void {
    const status = this.state.status;
    if (status === "over") {
      // Матч доигран, результат учтён — комната больше не нужна.
      this.leave();
      return;
    }
    // waiting: матч ещё не стартовал — комнату приберёт TTL (app.ts).
    if (status !== "playing") return;
    // Матч идёт: не удаляем сразу (иначе результат пропадал при одновременном
    // обрыве). Замораживаем ход и ждём возврата хотя бы одного игрока.
    if (this.frozenTurnMs === null) {
      this.frozenTurnMs = Math.max(0, this.state.turnDeadline - Date.now());
    }
    this.stopTimer();
    this.startGrace();
  }

  private startGrace(): void {
    if (this.graceTimer) return; // окно ожидания уже идёт — не продлеваем
    this.graceTimer = setTimeout(() => {
      this.graceTimer = null;
      this.onGraceExpired();
    }, this.opts.graceMs ?? RECONNECT_GRACE_MS);
  }

  private clearGrace(): void {
    if (this.graceTimer) {
      clearTimeout(this.graceTimer);
      this.graceTimer = null;
    }
  }

  /** Окно ожидания истекло: никого → удаляем без результата; один → второй проиграл. */
  private onGraceExpired(): void {
    const s = this.state;
    if (s.status !== "playing") return;
    const here: [boolean, boolean] = [!!s.players[0].conn, !!s.players[1].conn];
    if (!here[0] && !here[1]) {
      try {
        this.opts.onAbandoned?.({
          roomId: this.id,
          ids: [s.participants[0].id, s.participants[1].id],
          moves: s.turnCount,
        });
      } catch {
        /* ignore */
      }
      this.leave();
      return;
    }
    if (here[0] && here[1]) return;
    // Вернулся ровно один — не вернувшийся проигрывает (как по таймауту).
    this.finish(here[0] ? 0 : 1, "timeout");
    this.broadcastState();
  }

  /** Сообщает реестру, что комнату можно удалить (один раз). */
  private leave(): void {
    this.dispose();
    if (this.gone) return;
    this.gone = true;
    this.onAllGone();
  }

  /** Ушедший игрок больше не «хочет реванш» — иначе реванш мог стартовать без него. */
  private dropRematchWish(slot: 0 | 1): void {
    if (!this.state.rematchWanted[slot]) return;
    this.state.rematchWanted[slot] = false;
    const other = this.state.players[(1 - slot) as 0 | 1].conn;
    if (other && this.state.status === "over") {
      this.send(other, {
        type: "rematch_status",
        yours: this.state.rematchWanted[(1 - slot) as 0 | 1],
        theirs: false,
      });
    }
  }

  private onMessage(conn: Conn, msg: RoomClient2Server): void {
    // H-A: `JSON.parse("null")` возвращает валидный null; `null.type` уронил бы
    // весь процесс (исключение из message-listener'а = uncaughtException).
    // Отбрасываем не-объекты до доступа к полям.
    if (msg === null || typeof msg !== "object") return;
    if (msg.type === "hello") {
      this.handleHello(conn, msg.profile, msg.cfg, msg.token);
      return;
    }
    if (msg.type === "move") {
      this.handleMove(conn, msg.pieceId, msg.cells, msg.r, msg.c);
      return;
    }
    if (msg.type === "resign") {
      this.endMatch(conn, "resign");
      return;
    }
    if (msg.type === "rematch_request" || msg.type === "rematch_cancel") {
      this.handleRematch(conn, msg.type === "rematch_request");
      return;
    }
  }

  /**
   * Определяет слот для hello. Токен слота — первичный признак: он уникален и
   * выдан сервером, поэтому id из профиля при верном токене не важен (у
   * проверенного игрока серверный id отличается от клиентского). Без токена —
   * прежнее правило: слот по id профиля.
   */
  private resolveSlot(
    profile: OnlineProfile,
    token: unknown,
  ): { idx: 0 | 1 } | { error: string; close: boolean } {
    const players = this.state.players;
    if (token !== undefined) {
      const byToken = typeof token === "string" ? this.tokens.indexOf(token) : -1;
      if (byToken !== -1) return { idx: byToken as 0 | 1 };
      return players.some((p) => p.profile.id === profile.id)
        ? { error: "invalid token", close: true }
        : { error: "not a participant", close: false };
    }
    const matches = ([0, 1] as const).filter((i) => players[i].profile.id === profile.id);
    if (matches.length === 0) return { error: "not a participant", close: false };
    // Если id совпал с обоими слотами — берём свободный, а не всегда первый.
    const idx = matches.find((i) => players[i].conn?.readyState !== 1) ?? matches[0];
    // SEC-2: без токена отказываем в жёстком режиме (REQUIRE_ROOM_TOKEN) и
    // всегда — для слота с проверенной личностью (серверный id): такой клиент
    // заведомо новый и токен из `matched` у него есть.
    if (REQUIRE_ROOM_TOKEN || hasReservedIdPrefix(players[idx].profile.id)) {
      return { error: "auth required", close: true };
    }
    return { idx };
  }

  private handleHello(conn: Conn, profile: OnlineProfile, requestedCfg?: { handSize?: number; rotationEnabled?: boolean; flipEnabled?: boolean }, token?: string): void {
    // H-A: `hello` без валидного profile ронял процесс на profile.id.
    if (!isValidProfile(profile)) {
      this.send(conn, { type: "error", reason: "invalid profile" });
      return;
    }
    const slot = this.resolveSlot(profile, token);
    if ("error" in slot) {
      this.send(conn, { type: "error", reason: slot.error });
      if (slot.close) {
        try { conn.close(); } catch { /* ignore */ }
      }
      return;
    }
    const idx = slot.idx;
    // Одно соединение — один слот.
    if (this.state.players[(1 - idx) as 0 | 1].conn === conn) {
      this.send(conn, { type: "error", reason: "already joined" });
      return;
    }
    const existing = this.state.players[idx].conn;
    if (existing && existing !== conn) {
      // H3: без токена занятый ЖИВЫМ соединением слот не отдаём (угон по id).
      if (token === undefined && existing.readyState === 1 /* OPEN */) {
        this.send(conn, { type: "error", reason: "slot already connected" });
        try {
          conn.close();
        } catch {
          /* ignore */
        }
        return;
      }
      // Верный токен: это тот же игрок. Прежний сокет мог «залипнуть» открытым
      // (обрыв без TCP-FIN) — заменяем его, а не отказываем в reconnect.
      // Сначала переписываем слот, потом рвём старый сокет: его close тогда
      // уже не найдёт себя в слоте и комнату не тронет.
      this.state.players[idx].conn = conn;
      dropConn(existing);
    }
    this.state.players[idx].conn = conn;

    // Первый hello в waiting-комнате может задать cfg (handSize / rotation / flip).
    // Игнорируем cfg-запросы после начала матча и от второго клиента (cfg уже зафиксирован).
    const isFirstHello = this.state.status === "waiting" && this.state.turnCount === 0
      && this.state.players.filter((p) => p.conn).length === 1;
    if (this.opts.allowClientCfg && isFirstHello && requestedCfg && typeof requestedCfg === "object") {
      this.applyRequestedCfg(requestedCfg);
    }

    // Матч уже шёл ДО этого hello? Тогда это реконнект (а не первый вход).
    const wasPlaying = this.state.status === "playing";
    const bothIn = this.state.players.every((p) => p.conn);
    if (wasPlaying && this.frozenTurnMs !== null) {
      // Комната пустовала: возвращаем замороженный остаток хода и снова тикаем.
      this.state.turnDeadline = Date.now() + this.frozenTurnMs;
      this.frozenTurnMs = null;
      this.startTimer();
    }
    if (bothIn) this.clearGrace(); // оба на месте — ждать больше некого
    if (this.state.status === "waiting" && bothIn) {
      this.state.status = "playing";
      this.resetDeadline();
      this.startTimer();
    }
    // Reconnect посреди матча: снимаем у соперника «залипший» баннер
    // «соперник вышел» (иначе он висел бы до конца партии). Только при настоящем
    // реконнекте (матч уже шёл), не на первом входе второго игрока.
    if (wasPlaying) {
      const other = this.state.players[(1 - idx) as 0 | 1].conn;
      if (other && other !== conn) {
        this.send(other, { type: "opponent_reconnected" });
      }
    }
    this.send(conn, { type: "joined", you: idx as 0 | 1, state: this.publicState() });
    if (bothIn) this.broadcastState();
  }

  /** Применяет cfg от первого подключившегося клиента и пересоздаёт руки под новый handSize. */
  private applyRequestedCfg(req: { handSize?: number; rotationEnabled?: boolean; flipEnabled?: boolean }): void {
    const cfg = this.state.cfg;
    const before = `${cfg.handSize}|${cfg.rotationEnabled}|${cfg.flipEnabled}`;
    if (typeof req.handSize === "number" && req.handSize >= 1 && req.handSize <= 3 && req.handSize !== cfg.handSize) {
      cfg.handSize = req.handSize;
      // Пересоздаём руки обоих игроков; bag-state перематывается на 0.
      this.state.bags = [new Bag(this.state.matchSeed + 11), new Bag(this.state.matchSeed + 99)];
      for (let i = 0; i < 2; i++) {
        const hand: PieceInstance[] = [];
        while (hand.length < cfg.handSize) {
          hand.push(this.state.bags[i].drawAvoiding(new Set(hand.map((p) => p.type))));
        }
        this.state.players[i].hand = hand;
      }
    }
    if (typeof req.rotationEnabled === "boolean") cfg.rotationEnabled = req.rotationEnabled;
    if (typeof req.flipEnabled === "boolean") cfg.flipEnabled = req.flipEnabled;
    // Нестандартные правила → матч нерейтинговый (иначе первый вошедший
    // выбирал бы себе удобные правила рейтинговой игры).
    if (before !== `${cfg.handSize}|${cfg.rotationEnabled}|${cfg.flipEnabled}`) {
      this.state.customCfg = true;
    }
  }

  private handleMove(conn: Conn, pieceId: string, cells: Coord[], r: number, c: number): void {
    const s = this.state;
    if (s.status !== "playing") {
      this.send(conn, { type: "move_rejected", reason: "match not active" });
      return;
    }
    // M1: строгая валидация формы/диапазона ДО игровой логики (анти-DoS на
    // гигантских/кривых cells; защита normalize/canPlace от мусора).
    if (typeof pieceId !== "string" || pieceId.length > 64 || !isValidMoveInput(cells, r, c)) {
      this.send(conn, { type: "move_rejected", reason: "malformed move" });
      return;
    }
    const idx = s.players.findIndex((p) => p.conn === conn);
    if (idx === -1) return;
    if (idx !== s.current) {
      this.send(conn, { type: "move_rejected", reason: "not your turn" });
      return;
    }
    const player = s.players[idx];
    const piece = player.hand.find((p) => p.id === pieceId);
    if (!piece) {
      this.send(conn, { type: "move_rejected", reason: "piece not in hand" });
      return;
    }
    if (!canPlace(s.board, cells, r, c)) {
      this.send(conn, { type: "move_rejected", reason: "cannot place" });
      return;
    }
    // Анти-чит: cells должны быть валидной ориентацией piece.type
    const wanted = JSON.stringify(normalize(cells));
    const valid = orientations(piece.type, s.cfg.rotationEnabled, s.cfg.flipEnabled);
    const ok = valid.some((o) => JSON.stringify(o) === wanted);
    if (!ok) {
      this.send(conn, { type: "move_rejected", reason: "invalid orientation" });
      return;
    }

    const newBoard = cloneBoard(s.board);
    place(newBoard, cells, r, c, idx);
    const clears = findClears(newBoard);
    let perfect = false;
    let gained = 0;
    // Speed-bonus: пропорция оставшегося времени хода (0..1).
    const timeRatio = TURN_TIME_MS > 0
      ? Math.max(0, Math.min(1, (s.turnDeadline - Date.now()) / TURN_TIME_MS))
      : undefined;
    if (clears.count > 0) {
      const probe = cloneBoard(newBoard);
      applyClears(probe, clears.cleared);
      perfect = isPerfectClear(probe);
      gained = scoreMoveDetailed({
        rows: clears.rows.length,
        cols: clears.cols.length,
        boxes: clears.boxes.length,
        pieceType: piece.type,
        combo: player.combo,
        perfect,
        timeRatio,
        cfg: s.cfg,
      }).total;
      player.score += gained;
      player.combo += 1;
      applyClears(newBoard, clears.cleared);
    } else {
      // Placement-бонус за тип фигуры даже без очистки.
      const placement = s.cfg.placementBonus[piece.type] ?? 0;
      gained = placement;
      player.score += placement;
      player.combo = 0;
    }
    s.board = newBoard;
    s.lastClearedCells = clears.cleared;
    player.hand = player.hand.filter((p) => p.id !== pieceId);
    while (player.hand.length < s.cfg.handSize) {
      player.hand.push(s.bags[idx].drawAvoiding(new Set(player.hand.map((p) => p.type))));
    }

    const next: 0 | 1 = (1 - idx) as 0 | 1;
    s.current = next;
    s.turnCount += 1;

    if (!hasAnyMove(s.board, s.players[next].hand, s.cfg)) {
      const scores: [number, number] = [s.players[0].score, s.players[1].score];
      const winner: 0 | 1 | -1 = scores[0] > scores[1] ? 0 : scores[1] > scores[0] ? 1 : -1;
      this.finish(winner, "deadlock");
    } else {
      this.resetDeadline();
    }

    this.broadcastState(idx as 0 | 1, gained, perfect);
  }

  private endMatch(conn: Conn, reason: "resign" | "timeout"): void {
    const s = this.state;
    // M-A: завершать можно только идущий матч. Раньше resign в статусе `waiting`
    // (оппонент ещё не вошёл) засчитывал ему победу и менял ELO обоих —
    // инструмент грифинга. timeout в waiting не срабатывает (таймер не запущен).
    if (s.status !== "playing") return;
    const idx = s.players.findIndex((p) => p.conn === conn);
    if (idx === -1) return;
    this.finish((1 - idx) as 0 | 1, reason);
    this.broadcastState();
  }

  /** Единая точка завершения матча: статус, результат, таймеры, отчёт. */
  private finish(winner: 0 | 1 | -1, reason: EndReason): void {
    const s = this.state;
    s.status = "over";
    s.result = { winner, scores: [s.players[0].score, s.players[1].score], reason };
    this.frozenTurnMs = null;
    this.stopTimer();
    this.clearGrace();
    this.reportToLeaderboard(winner, reason);
  }

  private handleRematch(conn: Conn, wanted: boolean): void {
    if (this.state.status !== "over") return;
    const idx = this.state.players.findIndex((p) => p.conn === conn);
    if (idx === -1) return;
    this.state.rematchWanted[idx as 0 | 1] = wanted;
    // ack обоим
    this.state.players.forEach((p, i) => {
      if (!p.conn) return;
      this.send(p.conn, {
        type: "rematch_status",
        yours: this.state.rematchWanted[i as 0 | 1],
        theirs: this.state.rematchWanted[(1 - i) as 0 | 1],
      });
    });
    if (this.state.rematchWanted[0] && this.state.rematchWanted[1]) {
      const newSeed = randomInt(0, 0x1_0000_0000); // L2: crypto-seed реванша
      const conns: [Conn | undefined, Conn | undefined] = [
        this.state.players[0].conn,
        this.state.players[1].conn,
      ];
      this.state = this.init({
        matchSeed: newSeed,
        participants: [this.state.participants[0], this.state.participants[1]],
      });
      this.state.players[0].conn = conns[0];
      this.state.players[1].conn = conns[1];
      if (conns[0] && conns[1]) {
        this.state.status = "playing";
        this.resetDeadline();
        this.startTimer();
      }
      this.broadcastState();
    }
  }

  // ─── timer ─────────────────────────────────────────────────────────────
  private startTimer(): void {
    if (this.timer) return;
    this.timer = setInterval(() => this.tick(), 1000);
  }
  private stopTimer(): void {
    if (this.timer) {
      clearInterval(this.timer);
      this.timer = null;
    }
  }
  private resetDeadline(): void {
    this.state.turnDeadline = Date.now() + TURN_TIME_MS;
  }
  private tick(): void {
    const s = this.state;
    if (s.status !== "playing") {
      this.stopTimer();
      return;
    }
    const now = Date.now();
    if (now >= s.turnDeadline) {
      this.finish((1 - s.current) as 0 | 1, "timeout");
      this.broadcastState();
      return;
    }
    if (Math.floor((s.turnDeadline - now) / 1000) % 5 === 0) this.broadcastState();
  }

  // ─── helpers ───────────────────────────────────────────────────────────
  private reportToLeaderboard(winner: 0 | 1 | -1, reason: EndReason): void {
    const s = this.state;
    // Рейтинг невозможен, если так решено при создании комнаты (непроверенный
    // игрок) либо партия шла по клиентским правилам.
    const roomRateable = this.opts.rateable !== false;
    const rateable = roomRateable && !s.customCfg;
    const unratedReason: UnratedReason | undefined = rateable
      ? undefined
      : !roomRateable
        ? (this.opts.unratedReason ?? "unverified")
        : "custom_config";
    let raw: [number, number] | MatchOutcome;
    try {
      raw = this.onMatchOver({
        participants: [s.participants[0], s.participants[1]],
        winner,
        moves: s.turnCount,
        reason,
        roomId: this.id,
        rateable,
        unratedReason,
      });
    } catch (err) {
      // Сбой учёта не должен ломать завершение матча у игроков.
      console.error("[room] onMatchOver failed:", err);
      return;
    }
    if (!s.result) return;
    if (Array.isArray(raw)) {
      // Прокидываем новые рейтинги в финальный result (для ELO-ачивок клиента).
      s.result.elos = raw;
      return;
    }
    s.result.elos = raw.elos;
    s.result.rated = raw.rated;
    if (!raw.rated) s.result.unratedReason = raw.unratedReason;
  }

  private notifyOpponentLeft(slot: number): void {
    if (slot === -1) return;
    // L-B: не слать ложное «соперник вышел» после конца матча; и сообщать
    // реальный тайм-бюджет хода (TURN_TIME_MS), а не рассинхронные 30с.
    if (this.state.status !== "playing") return;
    const other = this.state.players[(1 - slot) as 0 | 1];
    if (other?.conn) {
      this.send(other.conn, { type: "opponent_left", willTimeoutMs: TURN_TIME_MS });
    }
  }

  private publicState(): OnlineGameState {
    const s = this.state;
    const view = (p: ServerPlayer): OnlinePlayerView => ({
      id: p.profile.id,
      nick: p.profile.nick,
      avatar: p.profile.avatar,
      score: p.score,
      combo: p.combo,
      hand: p.hand,
    });
    return {
      matchId: this.id,
      board: s.board,
      players: [view(s.players[0]), view(s.players[1])],
      current: s.current,
      turnCount: s.turnCount,
      status: s.status === "over" ? "over" : "playing",
      result: s.result,
      lastClearedCells: s.lastClearedCells.length > 0 ? s.lastClearedCells : undefined,
      turnTimeRemainingMs: Math.max(0, s.turnDeadline - Date.now()),
      turnTimeBaseMs: TURN_TIME_MS,
      cfg: s.cfg,
    };
  }

  private broadcastState(lastMoveOwner?: 0 | 1, gained?: number, perfect?: boolean): void {
    const text = JSON.stringify({
      type: "state",
      state: this.publicState(),
      lastMoveOwner,
      gained,
      perfect,
    } as RoomServer2Client);
    for (const p of this.state.players) {
      if (p.conn) safeSend(p.conn, text);
    }
  }

  private send(conn: Conn, msg: RoomServer2Client): void {
    safeSend(conn, JSON.stringify(msg));
  }
}

/** Жёстко рвёт заменённое соединение (terminate, если есть; иначе close). */
function dropConn(conn: Conn): void {
  try {
    if (typeof conn.terminate === "function") conn.terminate();
    else conn.close();
  } catch {
    /* ignore */
  }
}

function safeSend(conn: Conn, text: string): void {
  try {
    if (conn.readyState === 1) conn.send(text);
  } catch {
    /* ignore */
  }
}
