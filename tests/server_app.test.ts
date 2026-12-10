/**
 * server_app.test.ts — сквозные тесты собранного сервера (server/app.ts).
 *
 * Сервер поднимается на случайном порту 127.0.0.1 и проверяется настоящим
 * ws-клиентом — только локальный трафик, наружу ничего не уходит. Покрывает
 * пункт 8 аудита (кривой путь в upgrade, потолок соединений на IP за
 * доверенным прокси, `/metrics`, уведомление клиентов при остановке) и
 * совместимость со старым клиентом: полный путь lobby → room → результат
 * сообщениями БЕЗ новых полей.
 */
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { request } from "node:http";
import type { AddressInfo } from "node:net";
import { connect } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { WebSocket } from "ws";

import { createApp, SHUTDOWN_REASON, type App, type AppOptions } from "../server/app";

let dir: string;
let app: App | null = null;
let port = 0;
const sockets: WebSocket[] = [];

beforeEach(() => {
  dir = mkdtempSync(join(tmpdir(), "bd-app-"));
});
afterEach(async () => {
  for (const s of sockets.splice(0)) s.terminate();
  await app?.shutdown();
  app = null;
  rmSync(dir, { recursive: true, force: true });
});

async function start(opts: Partial<AppOptions> = {}): Promise<App> {
  app = createApp({ leaderboardFile: join(dir, "leaderboard.json"), ...opts });
  await new Promise<void>((resolve) => app!.httpServer.listen(0, "127.0.0.1", resolve));
  port = (app.httpServer.address() as AddressInfo).port;
  return app;
}

type Msg = Record<string, unknown>;

/** ws-клиент с очередью входящих сообщений. */
class Client {
  readonly ws: WebSocket;
  private inbox: Msg[] = [];
  private waiters: Array<() => void> = [];
  closed: Promise<{ code: number; reason: string }>;

  constructor(path: string, headers: Record<string, string> = {}) {
    this.ws = new WebSocket(`ws://127.0.0.1:${port}${path}`, { headers });
    sockets.push(this.ws);
    this.ws.on("message", (d) => {
      this.inbox.push(JSON.parse(String(d)) as Msg);
      this.waiters.splice(0).forEach((w) => w());
    });
    this.closed = new Promise((resolve) =>
      this.ws.on("close", (code, reason) => resolve({ code, reason: String(reason) })),
    );
    this.ws.on("error", () => {});
  }

  /** Итог рукопожатия: `open` либо HTTP-статус отказа. */
  opened(): Promise<"open" | number> {
    return new Promise((resolve) => {
      this.ws.once("open", () => resolve("open"));
      this.ws.once("unexpected-response", (_req, res) => resolve(res.statusCode ?? 0));
      this.ws.once("error", () => resolve(0));
    });
  }

  send(msg: unknown): void {
    this.ws.send(JSON.stringify(msg));
  }

  /** Ждёт первое сообщение, подходящее под предикат (уже пришедшие тоже). */
  async next(pred: (m: Msg) => boolean, timeoutMs = 3000): Promise<Msg> {
    const deadline = Date.now() + timeoutMs;
    for (;;) {
      const i = this.inbox.findIndex(pred);
      if (i !== -1) return this.inbox.splice(i, 1)[0];
      const left = deadline - Date.now();
      if (left <= 0) throw new Error("timeout waiting for message");
      await new Promise<void>((resolve) => {
        const t = setTimeout(resolve, left);
        this.waiters.push(() => {
          clearTimeout(t);
          resolve();
        });
      });
    }
  }
}

function httpGet(path: string, headers: Record<string, string> = {}): Promise<{ status: number; body: string }> {
  return new Promise((resolve, reject) => {
    const req = request({ host: "127.0.0.1", port, path, headers }, (res) => {
      let body = "";
      res.on("data", (c) => (body += c));
      res.on("end", () => resolve({ status: res.statusCode ?? 0, body }));
    });
    req.on("error", reject);
    req.end();
  });
}

const A = { id: "11111111-aaaa", nick: "Алиса", avatar: "🦊" };
const B = { id: "22222222-bbbb", nick: "Боб", avatar: "🐼" };

/** Доводит двух игроков через лобби до идущего матча (как сегодняшний клиент). */
async function matchUp(): Promise<{ ra: Client; rb: Client; roomId: string; ta: string; tb: string }> {
  const la = new Client("/parties/lobby/main");
  const lb = new Client("/parties/lobby/main");
  await Promise.all([la.opened(), lb.opened()]);
  la.send({ type: "queue", profile: A });
  await la.next((m) => m.type === "queued");
  lb.send({ type: "queue", profile: B });
  const ma = await la.next((m) => m.type === "matched");
  const mb = await lb.next((m) => m.type === "matched");
  const roomId = ma.roomId as string;
  const ra = new Client(`/parties/room/${roomId}`);
  const rb = new Client(`/parties/room/${roomId}`);
  await Promise.all([ra.opened(), rb.opened()]);
  ra.send({ type: "hello", profile: A, token: ma.token, cfg: { handSize: 1, rotationEnabled: false } });
  await ra.next((m) => m.type === "joined");
  rb.send({ type: "hello", profile: B, token: mb.token });
  await rb.next((m) => m.type === "joined");
  la.ws.close();
  lb.ws.close();
  return { ra, rb, roomId, ta: ma.token as string, tb: mb.token as string };
}

describe("app — upgrade и HTTP (п.8)", () => {
  it("кривой percent-escape в пути → 404, сокет закрыт, сервер жив", async () => {
    await start();
    const raw = connect(port, "127.0.0.1");
    const reply = await new Promise<string>((resolve) => {
      let buf = "";
      raw.on("data", (d) => (buf += d));
      raw.on("close", () => resolve(buf)); // сервер сам рвёт соединение
      raw.write(
        "GET /parties/room/%E0%A4%A HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" +
          "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n",
      );
    });
    expect(reply.startsWith("HTTP/1.1 404")).toBe(true);
    expect((await httpGet("/healthz")).body).toBe("ok");
    expect(app!.metrics.rejectedRoute).toBe(1);
  });

  it("/metrics отдаёт JSON-счётчики без данных игроков", async () => {
    await start();
    const { ra } = await matchUp();
    ra.send({ type: "resign" });
    await ra.next((m) => m.type === "state" && (m.state as Msg).status === "over");
    const res = await httpGet("/metrics");
    expect(res.status).toBe(200);
    const m = JSON.parse(res.body);
    expect(m).toMatchObject({
      connections: { total: 4, rejectedIpCap: 0 },
      rooms: { current: 1, created: 1 },
      queue: { lobby: 0, challenge: 0 },
      matches: { finished: 1, rated: 0, unrated: 1, abandoned: 0 },
      auth: { mode: "off", verified: 0, rejected: 0 },
    });
    expect(typeof m.uptimeSec).toBe("number");
    for (const secret of [A.id, B.id, A.nick, B.nick, "127.0.0.1"]) {
      expect(res.body).not.toContain(secret);
    }
  });

  it("/metrics с METRICS_TOKEN требует Bearer-токен", async () => {
    await start({ metricsToken: "s3cret" });
    expect((await httpGet("/metrics")).status).toBe(401);
    expect((await httpGet("/metrics", { authorization: "Bearer wrong" })).status).toBe(401);
    expect((await httpGet("/metrics", { authorization: "Bearer s3cret" })).status).toBe(200);
  });

  it("потолок соединений на IP за доверенным прокси (X-Real-IP)", async () => {
    await start({ trustProxy: "x-real-ip", maxConnsPerIp: 2 });
    const from = (ip: string): Client => new Client("/parties/leaderboard/main", { "x-real-ip": ip });
    const c1 = from("203.0.113.7");
    const c2 = from("203.0.113.7");
    expect(await c1.opened()).toBe("open");
    expect(await c2.opened()).toBe("open");
    expect(await from("203.0.113.7").opened()).toBe(429);
    expect(await from("203.0.113.8").opened()).toBe("open"); // другой IP проходит
    expect(app!.metrics.rejectedIpCap).toBe(1);
    // Соединение закрылось — место освободилось.
    c1.ws.close();
    await c1.closed;
    await new Promise((r) => setTimeout(r, 20));
    expect(await from("203.0.113.7").opened()).toBe("open");
  });

  it("без TRUST_PROXY заголовок от клиента игнорируется (подделкой не заблокировать чужой IP)", async () => {
    await start({ maxConnsPerIp: 1 });
    const from = (): Client => new Client("/parties/leaderboard/main", { "x-real-ip": "203.0.113.7" });
    expect(await from().opened()).toBe("open");
    expect(await from().opened()).toBe("open"); // loopback не ограничен
    expect(app!.metrics.rejectedIpCap).toBe(0);
  });

  it("остановка: клиенты получают error с причиной и штатный close 1001", async () => {
    await start();
    const lobby = new Client("/parties/lobby/main");
    const board = new Client("/parties/leaderboard/main");
    await Promise.all([lobby.opened(), board.opened()]);
    lobby.send({ type: "queue", profile: A });
    await lobby.next((m) => m.type === "queued");
    board.send({ type: "subscribe", myId: null });
    await board.next((m) => m.type === "snapshot");
    const stopping = app!.shutdown();
    expect(await lobby.next((m) => m.type === "error")).toEqual({ type: "error", reason: SHUTDOWN_REASON });
    expect((await lobby.closed).code).toBe(1001);
    expect((await board.closed).code).toBe(1001);
    await stopping;
    // Лидерборду чужой тип сообщения не шлём.
    await expect(board.next((m) => m.type === "error", 50)).rejects.toThrow();
  });
});

describe("app — совместимость со старым клиентом и правила матча", () => {
  it("lobby → room → resign сообщениями без новых полей; cfg из hello игнорируется", async () => {
    await start();
    const { ra, rb } = await matchUp();
    const st = (await rb.next((m) => m.type === "state")).state as {
      status: string;
      cfg: { handSize: number; rotationEnabled: boolean };
      players: Array<{ id: string; hand: unknown[] }>;
    };
    expect(st.status).toBe("playing");
    // Первый hello просил handSize=1 без поворотов — правила остались серверными.
    expect(st.cfg.handSize).toBe(3);
    expect(st.cfg.rotationEnabled).toBe(true);
    expect(st.players[0].hand).toHaveLength(3);
    expect(st.players.map((p) => p.id)).toEqual([A.id, B.id]); // id клиента сохранён (AUTH_MODE=off)
    rb.send({ type: "resign" });
    const over = (await ra.next((m) => m.type === "state" && (m.state as Msg).status === "over")).state as {
      result: Msg;
    };
    // Старые поля на месте, новые — необязательная добавка.
    expect(over.result).toMatchObject({ winner: 0, reason: "resign", elos: [1000, 1000] });
    expect(over.result).toMatchObject({ rated: false, unratedReason: "too_short" });
  });

  it("соединение без hello закрылось — waiting-комната жива, игроки входят", async () => {
    await start();
    const la = new Client("/parties/lobby/main");
    const lb = new Client("/parties/lobby/main");
    await Promise.all([la.opened(), lb.opened()]);
    la.send({ type: "queue", profile: A });
    await la.next((m) => m.type === "queued");
    lb.send({ type: "queue", profile: B });
    const ma = await la.next((m) => m.type === "matched");
    const path = `/parties/room/${ma.roomId as string}`;
    const stray = new Client(path);
    await stray.opened();
    stray.ws.close();
    await stray.closed;
    await new Promise((r) => setTimeout(r, 20));
    const ra = new Client(path);
    await ra.opened();
    ra.send({ type: "hello", profile: A, token: ma.token });
    expect((await ra.next((m) => m.type === "joined" || m.type === "error")).type).toBe("joined");
  });

  it("оба оборвались и никто не вернулся: комната удалена, в журнале — abandoned", async () => {
    await start({ graceMs: 60 });
    const { ra, rb, roomId } = await matchUp();
    ra.ws.terminate();
    rb.ws.terminate();
    await new Promise((r) => setTimeout(r, 30));
    expect((app!.metricsSnapshot().rooms as Msg).current).toBe(1); // ещё ждём возврата
    await new Promise((r) => setTimeout(r, 120));
    const snap = app!.metricsSnapshot();
    expect((snap.rooms as Msg).current).toBe(0);
    expect(snap.matches).toMatchObject({ finished: 0, abandoned: 1 });
    await app!.shutdown();
    const line = JSON.parse(readFileSync(join(dir, "matches.jsonl"), "utf8").trim());
    expect(line).toMatchObject({ room: roomId, winner: null, reason: "abandoned", rated: false });
  });

  it("reconnect с токеном поверх ещё открытого соединения проходит", async () => {
    await start();
    const { ra, rb, roomId, ta } = await matchUp();
    const again = new Client(`/parties/room/${roomId}`);
    await again.opened();
    again.send({ type: "hello", profile: A, token: ta });
    expect((await again.next((m) => m.type === "joined" || m.type === "error")).type).toBe("joined");
    await ra.closed; // старое соединение сервер разорвал сам
    expect((await rb.next((m) => m.type === "opponent_reconnected")).type).toBe("opponent_reconnected");
  });
});
