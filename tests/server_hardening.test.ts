/**
 * server_hardening.test.ts — регрессы аудита перед запуском в Steam.
 *
 * Покрывает (номера — пункты аудита):
 *   2: анти-фарм ELO — минимум ходов, лимит рейтинговых матчей на пару,
 *      `result.rated` для клиента;
 *   3: окно ожидания опустевшей комнаты (forfeit / удаление без результата),
 *      close соединения без hello не трогает waiting-комнату;
 *   4: reconnect с верным токеном заменяет «залипшее» соединение;
 *   5: дедупликация лобби по id, id не матчится сам с собой, одинаковый id в
 *      обоих слотах комнаты не даёт дедлок;
 *   6: cfg от клиента игнорируется в матчах лобби;
 *   7: кеш топа, троттлинг снапшотов, компактный JSON, журнал матчей;
 *   8: разбор маршрута, IP клиента за прокси, потолок соединений на IP.
 */
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { ChallengeQueue } from "../server/challenge";
import { defaultMatchLogPath, Leaderboard } from "../server/leaderboard";
import {
  hasReservedIdPrefix,
  LEADERBOARD_BROADCAST_THROTTLE_MS,
  MAX_CONNS_PER_IP,
  MIN_RATED_MOVES,
  PAIR_RATED_LIMIT,
  PAIR_RATED_WINDOW_MS,
  RECONNECT_GRACE_MS,
} from "../server/limits";
import { Lobby, LOBBY_ERR_REPLACED } from "../server/lobby";
import { clientIp, IpConnCap, normalizeIp, parseRoute, parseTrustProxy } from "../server/net";
import type { MatchOutcome, MatchReport } from "../server/protocol_ext";
import { PairRateLimiter } from "../server/rating";
import { Room, type RoomOptions } from "../server/room";

class FakeConn {
  handlers: Record<string, (data: unknown) => void> = {};
  sent: Record<string, unknown>[] = [];
  readyState = 1;
  terminated = false;
  on(event: string, cb: (data: unknown) => void): this {
    this.handlers[event] = cb;
    return this;
  }
  send(data: string): void {
    this.sent.push(JSON.parse(data));
  }
  /** Штатное закрытие: как у ws — состояние меняется и приходит событие close. */
  close(): void {
    if (this.readyState === 3) return;
    this.readyState = 3;
    this.handlers.close?.(undefined);
  }
  terminate(): void {
    this.terminated = true;
    this.close();
  }
  say(msg: unknown): void {
    this.handlers.message?.(JSON.stringify(msg));
  }
  all(type: string): Record<string, unknown>[] {
    return this.sent.filter((m) => m.type === type);
  }
  last(type: string): Record<string, unknown> | undefined {
    return [...this.sent].reverse().find((m) => m.type === type);
  }
}

const p0 = { id: "u0", nick: "Алиса", avatar: "🦊" };
const p1 = { id: "u1", nick: "Боб", avatar: "🐼" };

interface Harness {
  room: Room;
  reports: MatchReport[];
  gone: { count: number };
  abandoned: Array<{ roomId: string; moves: number }>;
  join(slot: 0 | 1, extra?: Record<string, unknown>): FakeConn;
}

function harness(
  opts: RoomOptions = {},
  outcome: (r: MatchReport) => [number, number] | MatchOutcome = () => ({
    elos: [1012, 988],
    rated: true,
    deltas: [12, -12],
  }),
  participants: [typeof p0, typeof p0] = [p0, p1],
): Harness {
  const reports: MatchReport[] = [];
  const gone = { count: 0 };
  const abandoned: Array<{ roomId: string; moves: number }> = [];
  const room = new Room(
    "t",
    { matchSeed: 42, participants },
    ["ta", "tb"],
    (r) => {
      reports.push(r);
      return outcome(r);
    },
    () => {
      gone.count += 1;
    },
    { ...opts, onAbandoned: (i) => abandoned.push(i) },
  );
  const join = (slot: 0 | 1, extra: Record<string, unknown> = {}): FakeConn => {
    const c = new FakeConn();
    room.handleConnection(c as never);
    c.say({ type: "hello", profile: participants[slot], token: slot === 0 ? "ta" : "tb", ...extra });
    return c;
  };
  return { room, reports, gone, abandoned, join };
}

// ─── п.3: жизнь комнаты ──────────────────────────────────────────────────────

describe("Room — окно ожидания опустевшей комнаты (п.3)", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("close соединения, не приславшего hello, не удаляет waiting-комнату", () => {
    const h = harness();
    const stranger = new FakeConn();
    h.room.handleConnection(stranger as never);
    stranger.close();
    expect(h.gone.count).toBe(0);
    // Игроки после этого спокойно входят и матч стартует.
    h.join(0);
    h.join(1);
    expect(h.room.state.status).toBe("playing");
  });

  it("оба ушли посреди матча и никто не вернулся → комната удалена без результата", () => {
    const h = harness();
    const c0 = h.join(0);
    const c1 = h.join(1);
    c0.close();
    c1.close();
    expect(h.gone.count).toBe(0); // не мгновенно
    vi.advanceTimersByTime(RECONNECT_GRACE_MS - 1);
    expect(h.gone.count).toBe(0);
    vi.advanceTimersByTime(2);
    expect(h.gone.count).toBe(1);
    expect(h.reports).toHaveLength(0); // результата нет, ELO не тронут
    expect(h.room.state.result).toBeUndefined();
    expect(h.abandoned).toEqual([{ roomId: "t", ids: ["u0", "u1"], moves: 0 }]);
  });

  it("пока комната пуста, таймер хода заморожен (таймаут не «выигрывает» матч)", () => {
    const h = harness({ graceMs: 300_000 });
    const c0 = h.join(0);
    const c1 = h.join(1);
    vi.advanceTimersByTime(20_000);
    c0.close();
    c1.close();
    vi.advanceTimersByTime(120_000); // дольше хода (60с), но комната пуста
    expect(h.room.state.status).toBe("playing");
    expect(h.reports).toHaveLength(0);
    // Вернулся игрок — остаток хода восстановлен (~40с), а не сгорел.
    const back = h.join(0);
    const joined = back.last("joined") as { state: { turnTimeRemainingMs: number } };
    expect(joined.state.turnTimeRemainingMs).toBeGreaterThan(35_000);
    expect(joined.state.turnTimeRemainingMs).toBeLessThanOrEqual(40_000);
  });

  it("вернулся один → не вернувшийся проигрывает по истечении окна", () => {
    const h = harness();
    const c0 = h.join(0);
    const c1 = h.join(1);
    c0.close();
    c1.close();
    vi.advanceTimersByTime(10_000);
    const back = h.join(1); // вернулся игрок 1
    expect(h.room.state.status).toBe("playing");
    vi.advanceTimersByTime(RECONNECT_GRACE_MS - 10_000 + 1);
    expect(h.room.state.status).toBe("over");
    expect(h.room.state.result?.winner).toBe(1);
    expect(h.reports).toHaveLength(1);
    expect(h.reports[0]).toMatchObject({ winner: 1, moves: 0, reason: "timeout" });
    expect((back.last("state") as { state: { status: string } }).state.status).toBe("over");
    expect(h.gone.count).toBe(0); // вернувшийся ещё в комнате
    back.close();
    expect(h.gone.count).toBe(1); // матч доигран → удаляем сразу
  });

  it("вернулись оба → окно отменено, матч продолжается", () => {
    const h = harness();
    const c0 = h.join(0);
    const c1 = h.join(1);
    c0.close();
    c1.close();
    vi.advanceTimersByTime(5_000);
    h.join(0);
    h.join(1);
    vi.advanceTimersByTime(RECONNECT_GRACE_MS);
    expect(h.room.state.status).toBe("playing");
    expect(h.reports).toHaveLength(0);
    expect(h.gone.count).toBe(0);
  });

  it("оба ушли после конца матча → комната удаляется сразу", () => {
    const h = harness();
    const c0 = h.join(0);
    const c1 = h.join(1);
    c0.say({ type: "resign" });
    c0.close();
    expect(h.gone.count).toBe(0);
    c1.close();
    expect(h.gone.count).toBe(1);
  });

  it("ушедший игрок теряет заявку на реванш — реванш без него не стартует", () => {
    const h = harness();
    const c0 = h.join(0);
    const c1 = h.join(1);
    c0.say({ type: "resign" });
    c0.say({ type: "rematch_request" });
    c0.close();
    expect(c1.last("rematch_status")).toMatchObject({ theirs: false });
    c1.say({ type: "rematch_request" });
    expect(h.room.state.status).toBe("over");
  });
});

// ─── п.4: reconnect ──────────────────────────────────────────────────────────

describe("Room — reconnect поверх «залипшего» соединения (п.4)", () => {
  it("верный токен заменяет старое OPEN-соединение (terminate), матч продолжается", () => {
    const h = harness();
    const stale = h.join(0);
    const c1 = h.join(1);
    expect(stale.readyState).toBe(1); // сервер считает его живым
    const fresh = h.join(0);
    expect(fresh.last("joined")).toMatchObject({ you: 0 });
    expect(fresh.all("error")).toHaveLength(0);
    expect(stale.terminated).toBe(true);
    expect(h.room.state.players[0].conn).toBe(fresh);
    // close старого сокета не выкидывает нового и не роняет комнату.
    expect(h.room.state.status).toBe("playing");
    expect(h.gone.count).toBe(0);
    expect(c1.all("opponent_left")).toHaveLength(0);
    expect(c1.last("opponent_reconnected")).toBeDefined();
    // Сообщения старого сокета больше не действуют.
    stale.say({ type: "resign" });
    expect(h.room.state.status).toBe("playing");
  });

  it("токен определяет слот, даже если id в hello другой (серверный id игрока)", () => {
    const steam = { id: "steam:76561198000000001", nick: "S", avatar: "🦊" };
    const h = harness({}, undefined, [steam, p1]);
    const c = new FakeConn();
    h.room.handleConnection(c as never);
    // Старый клиент шлёт свой локальный UUID — слот находится по токену.
    c.say({ type: "hello", profile: { id: "local-uuid", nick: "S", avatar: "🦊" }, token: "ta" });
    expect(c.last("joined")).toMatchObject({ you: 0 });
  });

  it("слот с серверным id без токена не отдаётся (даже без REQUIRE_ROOM_TOKEN)", () => {
    const steam = { id: "steam:76561198000000001", nick: "S", avatar: "🦊" };
    const h = harness({}, undefined, [steam, p1]);
    const c = new FakeConn();
    h.room.handleConnection(c as never);
    c.say({ type: "hello", profile: steam });
    expect(c.last("error")).toMatchObject({ reason: "auth required" });
    expect(h.room.state.players[0].conn).toBeUndefined();
  });

  it("одно соединение не может занять оба слота", () => {
    const h = harness();
    const c = h.join(0);
    c.say({ type: "hello", profile: p1, token: "tb" });
    expect(c.last("error")).toMatchObject({ reason: "already joined" });
    expect(h.room.state.status).toBe("waiting");
  });
});

// ─── п.5: один id дважды ─────────────────────────────────────────────────────

describe("Один и тот же id дважды (п.5)", () => {
  it("комната с одинаковым id в обоих слотах не дедлочится (слоты по токену)", () => {
    const h = harness({}, undefined, [p0, p0]);
    h.join(0);
    h.join(1);
    expect(h.room.state.status).toBe("playing");
    expect(h.room.state.players[0].conn).not.toBe(h.room.state.players[1].conn);
  });

  it("…и без токенов: второй hello с тем же id занимает свободный слот", () => {
    const h = harness({}, undefined, [p0, p0]);
    const a = new FakeConn();
    const b = new FakeConn();
    h.room.handleConnection(a as never);
    h.room.handleConnection(b as never);
    a.say({ type: "hello", profile: p0 });
    b.say({ type: "hello", profile: p0 });
    expect(h.room.state.status).toBe("playing");
  });

  describe("лобби", () => {
    beforeEach(() => vi.useFakeTimers());
    afterEach(() => vi.useRealTimers());

    function lobby() {
      const created: Array<[string, string]> = [];
      const l = new Lobby((a, b) => {
        created.push([a.id, b.id]);
        return `room-${created.length}`;
      });
      const connect = (): FakeConn => {
        const c = new FakeConn();
        l.handleConnection(c as never);
        return c;
      };
      return { l, created, connect };
    }

    it("тот же id из второй вкладки вытесняет первую и не матчится сам с собой", () => {
      const { l, created, connect } = lobby();
      const tab1 = connect();
      const tab2 = connect();
      tab1.say({ type: "queue", profile: p0 });
      tab2.say({ type: "queue", profile: p0 });
      expect(created).toHaveLength(0);
      expect(l.size).toBe(1);
      expect(tab1.last("error")).toMatchObject({ reason: LOBBY_ERR_REPLACED });
      expect(tab2.last("queued")).toMatchObject({ position: 1 });
      // Приходит другой игрок — матчится с НОВОЙ вкладкой.
      const other = connect();
      other.say({ type: "queue", profile: p1 });
      expect(created).toEqual([["u0", "u1"]]);
      expect(tab2.last("matched")).toBeDefined();
      expect(tab1.last("matched")).toBeUndefined();
    });

    it("сбой создания комнаты оставляет обоих в очереди на местах", () => {
      let fail = true;
      const l = new Lobby(() => {
        if (fail) throw new Error("room cap reached");
        return "room-ok";
      });
      const a = new FakeConn();
      const b = new FakeConn();
      l.handleConnection(a as never);
      l.handleConnection(b as never);
      const spy = vi.spyOn(console, "error").mockImplementation(() => {});
      a.say({ type: "queue", profile: p0 });
      b.say({ type: "queue", profile: p1 });
      spy.mockRestore();
      expect(l.size).toBe(2);
      expect(a.last("queued")).toMatchObject({ position: 1 });
      fail = false;
      const c = new FakeConn();
      l.handleConnection(c as never);
      c.say({ type: "queue", profile: { id: "u2", nick: "В", avatar: "🐸" } });
      expect(a.last("matched")).toMatchObject({ roomId: "room-ok" });
      expect(b.last("matched")).toMatchObject({ roomId: "room-ok" });
      c.close();
    });
  });

  it("challenge: зритель под id самого хоста не получает матч", () => {
    const created: string[][] = [];
    const q = new ChallengeQueue("key", (a, b) => {
      created.push([a.id, b.id]);
      return "room-1";
    });
    const host = new FakeConn();
    const fake = new FakeConn();
    const real = new FakeConn();
    for (const c of [host, fake, real]) q.handleConnection(c as never);
    host.say({ type: "host", profile: p0, key: "key" });
    fake.say({ type: "queue", profile: p0 });
    real.say({ type: "queue", profile: p1 });
    host.say({ type: "next" });
    expect(created).toEqual([["u0", "u1"]]);
    expect(fake.last("error")).toMatchObject({ reason: "cannot challenge yourself" });
    for (const c of [host, fake, real]) c.close();
  });

  it("challenge: зарезервированный id отклоняется", () => {
    const q = new ChallengeQueue("key", () => "room-1");
    const c = new FakeConn();
    q.handleConnection(c as never);
    c.say({ type: "queue", profile: { ...p0, id: "fb:someone" } });
    expect(c.last("error")).toMatchObject({ reason: "reserved id" });
    expect(q.size).toBe(0);
  });
});

// ─── п.6: правила матча ──────────────────────────────────────────────────────

describe("Room — cfg от клиента (п.6)", () => {
  it("по умолчанию (матч лобби) cfg из hello игнорируется", () => {
    const h = harness();
    const c0 = h.join(0, { cfg: { handSize: 1, rotationEnabled: false, flipEnabled: true } });
    const joined = c0.last("joined") as {
      state: { cfg: { handSize: number; rotationEnabled: boolean }; players: Array<{ hand: unknown[] }> };
    };
    const fresh = harness();
    const def = (fresh.join(0).last("joined") as typeof joined).state;
    expect(joined.state.cfg).toEqual(def.cfg);
    expect(joined.state.players[0].hand).toHaveLength(def.players[0].hand.length);
  });

  it("allowClientCfg: cfg применяется, но матч становится нерейтинговым", () => {
    const h = harness({ allowClientCfg: true });
    const c0 = h.join(0, { cfg: { handSize: 1 } });
    h.join(1);
    expect(h.room.state.cfg.handSize).toBe(1);
    c0.say({ type: "resign" });
    expect(h.reports[0]).toMatchObject({ rateable: false, unratedReason: "custom_config" });
  });

  it("allowClientCfg: cfg, совпадающий с дефолтом, рейтинг не отключает", () => {
    const h = harness({ allowClientCfg: true });
    const def = h.room.state.cfg;
    const c0 = h.join(0, { cfg: { handSize: def.handSize, rotationEnabled: def.rotationEnabled } });
    h.join(1);
    c0.say({ type: "resign" });
    expect(h.reports[0].rateable).toBe(true);
  });
});

// ─── п.2: анти-фарм ──────────────────────────────────────────────────────────

describe("Анти-фарм ELO (п.2)", () => {
  let dir: string;
  let path: string;
  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), "bd-hard-"));
    path = join(dir, "leaderboard.json");
  });
  afterEach(() => rmSync(dir, { recursive: true, force: true }));

  const A = { id: "a", nick: "Алиса", avatar: "🦊" };
  const B = { id: "b", nick: "Боб", avatar: "🐼" };
  const C = { id: "c", nick: "Вера", avatar: "🐸" };

  it("комната сообщает число ходов; resign на 0-м ходу → клиенту rated=false", () => {
    const lb = new Leaderboard(path, { matchLogPath: null });
    const h = harness({}, (r) => lb.recordMatch(r));
    const c0 = h.join(0);
    const c1 = h.join(1);
    c0.say({ type: "resign" });
    expect(h.reports[0]).toMatchObject({ moves: 0, reason: "resign", roomId: "t", rateable: true });
    const result = (c1.last("state") as { state: { status: string; result: Record<string, unknown> } }).state;
    expect(result.status).toBe("over"); // матч завершился штатно
    expect(result.result).toMatchObject({ winner: 1, rated: false, unratedReason: "too_short", elos: [1000, 1000] });
    const sub = new FakeConn();
    lb.subscribe(sub as never, "u1");
    expect(sub.last("snapshot")?.totalPlayers).toBe(0); // записи не созданы
  });

  it("комната считает сделанные ходы", () => {
    const h = harness();
    const c0 = h.join(0);
    const c1 = h.join(1);
    const hand = (c0.last("joined") as {
      state: { players: Array<{ hand: Array<{ id: string; cells: number[][] }> }> };
    }).state.players[0].hand;
    c0.say({ type: "move", pieceId: hand[0].id, cells: hand[0].cells, r: 0, c: 0 });
    expect(h.room.state.turnCount).toBe(1);
    c1.say({ type: "resign" });
    expect(h.reports[0]).toMatchObject({ moves: 1, winner: 0 });
  });

  it("рейтинг двигается только с MIN_RATED_MOVES ходов", () => {
    const lb = new Leaderboard(path, { matchLogPath: null });
    const short = lb.recordMatch({ participants: [A, B], winner: 0, moves: MIN_RATED_MOVES - 1 });
    expect(short).toEqual({ elos: [1000, 1000], rated: false, unratedReason: "too_short", deltas: [0, 0] });
    const full = lb.recordMatch({ participants: [A, B], winner: 0, moves: MIN_RATED_MOVES });
    expect(full).toEqual({ elos: [1012, 988], rated: true, deltas: [12, -12] });
  });

  it("лимит рейтинговых матчей на пару в скользящем окне", () => {
    let now = 1_000_000;
    const lb = new Leaderboard(path, { matchLogPath: null, now: () => now });
    const play = (x = A, y = B): MatchOutcome =>
      lb.recordMatch({ participants: [x, y], winner: 0, moves: 20 });
    for (let i = 0; i < PAIR_RATED_LIMIT; i++) expect(play().rated).toBe(true);
    const over = play();
    expect(over.rated).toBe(false);
    expect(over.unratedReason).toBe("pair_limit");
    expect(over.deltas).toEqual([0, 0]);
    // Порядок игроков в паре не важен.
    expect(play(B, A).rated).toBe(false);
    // Другая пара не затронута.
    expect(play(A, C).rated).toBe(true);
    // Окно сдвинулось — снова рейтинговый.
    now += PAIR_RATED_WINDOW_MS + 1;
    expect(play().rated).toBe(true);
  });

  it("короткие и нерейтинговые матчи квоту пары не тратят", () => {
    const lb = new Leaderboard(path, { matchLogPath: null });
    for (let i = 0; i < 10; i++) {
      lb.recordMatch({ participants: [A, B], winner: 0, moves: 0 });
      lb.recordMatch({ participants: [A, B], winner: 0, moves: 30, rateable: false });
    }
    expect(lb.recordMatch({ participants: [A, B], winner: 0, moves: 30 }).rated).toBe(true);
  });

  it("rateable=false от комнаты → нерейтинговый с причиной", () => {
    const lb = new Leaderboard(path, { matchLogPath: null });
    const o = lb.recordMatch({ participants: [A, B], winner: 0, moves: 30, rateable: false, unratedReason: "unverified" });
    expect(o).toMatchObject({ rated: false, unratedReason: "unverified", elos: [1000, 1000] });
  });

  it("PairRateLimiter не растёт безгранично", () => {
    let now = 0;
    const lim = new PairRateLimiter(3, 1000, () => now, 50);
    for (let i = 0; i < 500; i++) {
      now += 1;
      lim.tryConsume(`x${i}`, `y${i}`);
    }
    expect(lim.size).toBeLessThanOrEqual(51);
  });
});

// ─── п.7: лидерборд ──────────────────────────────────────────────────────────

describe("Leaderboard — производительность и журнал (п.7)", () => {
  let dir: string;
  let path: string;
  beforeEach(() => {
    dir = mkdtempSync(join(tmpdir(), "bd-hard-"));
    path = join(dir, "leaderboard.json");
  });
  afterEach(() => {
    vi.useRealTimers();
    rmSync(dir, { recursive: true, force: true });
  });

  const prof = (i: number) => ({ id: `p${i}`, nick: `N${i}`, avatar: "🦊" });
  /** Матч уникальной пары (лимит пары не мешает). */
  const play = (lb: Leaderboard, i: number): MatchOutcome =>
    lb.recordMatch({ participants: [prof(i * 2), prof(i * 2 + 1)], winner: 0, moves: 20 });

  it("снапшоты подписчикам троттлятся: пачка матчей → 1 сразу + 1 отложенный", () => {
    vi.useFakeTimers();
    const lb = new Leaderboard(path, { matchLogPath: null });
    const sub = new FakeConn();
    lb.subscribe(sub as never, null);
    expect(sub.all("snapshot")).toHaveLength(1); // при подписке
    for (let i = 0; i < 25; i++) play(lb, i);
    expect(sub.all("snapshot")).toHaveLength(2); // первый матч — сразу
    vi.advanceTimersByTime(LEADERBOARD_BROADCAST_THROTTLE_MS + 1);
    expect(sub.all("snapshot")).toHaveLength(3); // остальные — одной пачкой
    expect(sub.last("snapshot")?.totalPlayers).toBe(50); // и она актуальна
    vi.advanceTimersByTime(10_000);
    expect(sub.all("snapshot")).toHaveLength(3);
    lb.dispose();
  });

  it("топ сортируется один раз на изменение, а не на каждого подписчика", () => {
    vi.useFakeTimers();
    const lb = new Leaderboard(path, { matchLogPath: null });
    for (let i = 0; i < 20; i++) play(lb, i);
    const subs = Array.from({ length: 30 }, () => new FakeConn());
    const sortSpy = vi.spyOn(Array.prototype, "sort");
    subs.forEach((s, i) => lb.subscribe(s as never, `p${i}`));
    const afterSubscribe = sortSpy.mock.calls.length;
    vi.advanceTimersByTime(LEADERBOARD_BROADCAST_THROTTLE_MS + 1);
    play(lb, 100); // одно изменение → одна рассылка всем 30
    const afterBroadcast = sortSpy.mock.calls.length;
    sortSpy.mockRestore();
    expect(afterSubscribe).toBe(1);
    expect(afterBroadcast - afterSubscribe).toBe(1);
    expect(subs.every((s) => s.all("snapshot").length === 2)).toBe(true);
    lb.dispose();
  });

  it("ранг и топ корректны: топ-100, ранг вне топа, ничьи по рейтингу", () => {
    const entries = Array.from({ length: 150 }, (_, i) => ({
      id: `e${i}`, nick: `N${i}`, avatar: "🦊", elo: 2000 - i, wins: 0, losses: 0, draws: 0, updatedAt: 1,
    }));
    entries.push({ ...entries[0], id: "tie", elo: 2000 - 120 }); // делит рейтинг с e120
    writeFileSync(path, JSON.stringify(entries));
    const log = vi.spyOn(console, "log").mockImplementation(() => {});
    const lb = new Leaderboard(path, { matchLogPath: null });
    log.mockRestore();
    const snap = (id: string | null): Record<string, unknown> => {
      const c = new FakeConn();
      lb.subscribe(c as never, id);
      return c.last("snapshot")!;
    };
    const top = snap(null);
    expect(top.top as unknown[]).toHaveLength(100);
    expect((top.top as Array<{ id: string }>)[0].id).toBe("e0");
    expect(top.totalPlayers).toBe(151);
    expect(top.you).toBeUndefined();
    expect(snap("e4")).toMatchObject({ yourRank: 5, you: { id: "e4" } });
    expect(snap("e120")).toMatchObject({ yourRank: 121 });
    expect(snap("tie")).toMatchObject({ yourRank: 121 }); // выше — ровно 120 игроков
    expect(snap("e149")).toMatchObject({ yourRank: 151 });
    expect(snap("nobody").you).toBeUndefined();
  });

  it("файл пишется компактным JSON и читается обратно (в т.ч. большой, по частям)", async () => {
    const lb = new Leaderboard(path, { matchLogPath: null });
    for (let i = 0; i < 2_600; i++) play(lb, i); // > SERIALIZE_CHUNK записей
    await lb.flushNow();
    const raw = readFileSync(path, "utf8");
    expect(raw.includes("\n")).toBe(false);
    const parsed = JSON.parse(raw) as Array<{ id: string; elo: number }>;
    expect(parsed).toHaveLength(5_200);
    expect(parsed[0]).toMatchObject({ id: "p0", elo: 1012 });
    expect(parsed[5_199]).toMatchObject({ id: "p5199", elo: 988 });
    lb.dispose();
  });

  it("журнал матчей: JSONL рядом с лидербордом, рейтинговые и нерейтинговые", async () => {
    expect(defaultMatchLogPath(path)).toBe(join(dir, "matches.jsonl"));
    const lb = new Leaderboard(path, {
      matchLogPath: defaultMatchLogPath(path),
      now: () => 1_700_000_000_000,
    });
    lb.recordMatch({ participants: [prof(0), prof(1)], winner: 0, moves: 20, reason: "deadlock", roomId: "m_1" });
    lb.recordMatch({ participants: [prof(0), prof(1)], winner: 1, moves: 2, reason: "resign", roomId: "m_2" });
    lb.recordAbandoned({ roomId: "m_3", ids: ["p0", "p1"], moves: 4 });
    await lb.flushNow();
    const lines = readFileSync(join(dir, "matches.jsonl"), "utf8").trim().split("\n").map((l) => JSON.parse(l));
    expect(lines).toEqual([
      { ts: 1_700_000_000_000, room: "m_1", ids: ["p0", "p1"], winner: 0, reason: "deadlock", rated: true, moves: 20, elos: [1012, 988], deltas: [12, -12] },
      { ts: 1_700_000_000_000, room: "m_2", ids: ["p0", "p1"], winner: 1, reason: "resign", rated: false, unratedReason: "too_short", moves: 2, elos: [1012, 988], deltas: [0, 0] },
      { ts: 1_700_000_000_000, room: "m_3", ids: ["p0", "p1"], winner: null, reason: "abandoned", rated: false, moves: 4 },
    ]);
    // Журнал дописывается, а не перезаписывается; ников в нём нет.
    lb.recordMatch({ participants: [prof(2), prof(3)], winner: -1, moves: 20 });
    await lb.flushNow();
    const raw = readFileSync(join(dir, "matches.jsonl"), "utf8");
    expect(raw.trim().split("\n")).toHaveLength(4);
    expect(raw).not.toContain("N0");
    lb.dispose();
  });

  it("путь журнала настраивается; сбой записи журнала не роняет и не мешает рейтингу", async () => {
    const custom = join(dir, "audit", "log.jsonl");
    const ok = new Leaderboard(path, { matchLogPath: custom });
    play(ok, 0);
    await ok.flushNow();
    expect(existsSync(custom)).toBe(true);
    expect(existsSync(join(dir, "matches.jsonl"))).toBe(false);
    ok.dispose();

    // Путь журнала лежит «внутри файла» — записать туда невозможно.
    writeFileSync(join(dir, "blocker"), "x");
    const warn = vi.spyOn(console, "warn").mockImplementation(() => {});
    const bad = new Leaderboard(join(dir, "lb2.json"), { matchLogPath: join(dir, "blocker", "log.jsonl") });
    expect(play(bad, 1).rated).toBe(true);
    expect(play(bad, 2).rated).toBe(true);
    await expect(bad.flushNow()).resolves.toBeUndefined();
    expect(warn).toHaveBeenCalledTimes(1); // одно предупреждение на серию сбоев
    warn.mockRestore();
    expect(existsSync(join(dir, "lb2.json"))).toBe(true); // лидерборд сохранён
    bad.dispose();
  });
});

// ─── п.8: сеть ───────────────────────────────────────────────────────────────

describe("net — маршруты, IP, потолок соединений (п.8)", () => {
  it("parseRoute: кривой percent-escape не бросает, а даёт null", () => {
    expect(() => parseRoute("/parties/room/%E0%A4%A")).not.toThrow();
    expect(parseRoute("/parties/room/%E0%A4%A")).toBeNull();
    expect(parseRoute("/parties/room/%")).toBeNull();
    expect(parseRoute("/parties/room/m_abc?x=1")).toEqual({ party: "room", roomId: "m_abc" });
    expect(parseRoute("/parties/lobby/main")).toEqual({ party: "lobby", roomId: "main" });
    expect(parseRoute("/parties/room/a%20b")).toEqual({ party: "room", roomId: "a b" });
    expect(parseRoute("/parties/unknown/main")).toBeNull();
    expect(parseRoute(undefined)).toBeNull();
    expect(parseRoute(`/parties/room/${"x".repeat(500)}`)).toBeNull();
  });

  it("clientIp: заголовкам прокси верим только при явном TRUST_PROXY", () => {
    const req = {
      headers: { "x-real-ip": "203.0.113.7", "x-forwarded-for": "6.6.6.6, 198.51.100.9" },
      socket: { remoteAddress: "::ffff:127.0.0.1" },
    };
    expect(clientIp(req, "off")).toBe("127.0.0.1"); // подделанные заголовки игнорируются
    expect(clientIp(req, "x-real-ip")).toBe("203.0.113.7");
    // Крайний справа — тот, что дописал доверенный прокси; левый шлёт клиент.
    expect(clientIp(req, "x-forwarded-for")).toBe("198.51.100.9");
    expect(clientIp({ headers: {}, socket: { remoteAddress: "10.0.0.5" } }, "x-real-ip")).toBe("10.0.0.5");
    expect(normalizeIp("::FFFF:1.2.3.4")).toBe("1.2.3.4");
  });

  it("parseTrustProxy", () => {
    expect(parseTrustProxy(undefined)).toBe("off");
    expect(parseTrustProxy("0")).toBe("off");
    expect(parseTrustProxy("1")).toBe("x-real-ip");
    expect(parseTrustProxy("X-Forwarded-For")).toBe("x-forwarded-for");
  });

  it("IpConnCap: лимит на IP, освобождение, loopback не ограничен", () => {
    const cap = new IpConnCap(3);
    for (let i = 0; i < 3; i++) {
      expect(cap.isFull("1.2.3.4")).toBe(false);
      cap.acquire("1.2.3.4");
    }
    expect(cap.isFull("1.2.3.4")).toBe(true);
    expect(cap.isFull("5.6.7.8")).toBe(false); // другой IP не страдает
    cap.release("1.2.3.4");
    expect(cap.isFull("1.2.3.4")).toBe(false);
    cap.release("1.2.3.4");
    cap.release("1.2.3.4");
    cap.release("1.2.3.4"); // лишний release не уводит счётчик в минус
    expect(cap.size).toBe(0);
    for (let i = 0; i < 100; i++) cap.acquire("127.0.0.1");
    expect(cap.isFull("127.0.0.1")).toBe(false);
    expect(MAX_CONNS_PER_IP).toBeGreaterThanOrEqual(20);
  });

  it("hasReservedIdPrefix", () => {
    expect(hasReservedIdPrefix("steam:1")).toBe(true);
    expect(hasReservedIdPrefix(" FB:x")).toBe(true);
    expect(hasReservedIdPrefix("3f2b8c1e-uuid")).toBe(false);
    expect(hasReservedIdPrefix("steamer")).toBe(false);
  });
});
