/**
 * app.ts — сборка PvP-сервера (HTTP + WebSocket) без привязки к process/env.
 *
 * `createApp(options)` поднимает все «партии» (lobby / room / leaderboard /
 * challenge), HTTP-эндпоинты `/healthz` и `/metrics`, heartbeat и автосейв, и
 * возвращает объект с `httpServer` и `shutdown()`. Чтение переменных окружения,
 * `listen` и обработчики сигналов живут в index.ts — так сервер можно поднять в
 * тесте на случайном порту localhost.
 *
 * URL: ws://host/parties/<party>/<roomId> (совместимо с PartySocket)
 *   - /parties/lobby/main         — singleton-лобби (matchmaking)
 *   - /parties/room/<roomId>      — отдельная комната-матч
 *   - /parties/leaderboard/main   — глобальный ELO-лидерборд
 *   - /parties/challenge/main     — очередь зрителей эфира против ИИ
 *
 * Hardening перед Steam: потолок соединений на IP, безопасный разбор пути,
 * уведомление клиентов при остановке, счётчики `/metrics` (без данных игроков).
 */
import { randomInt, randomUUID, timingSafeEqual } from "node:crypto";
import { createServer, type IncomingMessage, type Server } from "node:http";
import { WebSocketServer, type WebSocket } from "ws";
import type { OnlineProfile } from "../party/protocol";
import { Authenticator } from "./auth";
import { ChallengeQueue } from "./challenge";
import { defaultMatchLogPath, Leaderboard } from "./leaderboard";
import { MAX_CONNS_PER_IP, RateLimiter } from "./limits";
import { Lobby } from "./lobby";
import { clientIp, IpConnCap, parseRoute, type Route, type TrustProxy } from "./net";
import type { MatchMeta } from "./protocol_ext";
import { Room } from "./room";

/** M2: потолок числа одновременных комнат (анти-флуд созданием матчей). */
const MAX_ROOMS = 2_000;

/** M2: TTL пустой waiting-комнаты — удаляем, если матч так и не начался. */
const WAITING_ROOM_TTL_MS = 120_000;

/** M-B: период heartbeat-пингов. */
const HEARTBEAT_MS = 30_000;

/** Период авто-флаша лидерборда. */
const AUTOSAVE_MS = 60_000;

/** Причина, которую получают клиенты при остановке сервера. */
export const SHUTDOWN_REASON = "server restarting";

export interface AppOptions {
  /** Путь к persistent JSON лидерборда. */
  leaderboardFile: string;
  /** Журнал матчей (JSONL): путь, `null` — выключен, не задан — рядом с лидербордом. */
  matchLogFile?: string | null;
  /** Ключ ведущего эфира (пусто — регистрация хоста выключена). */
  challengeHostKey?: string;
  /** M5: allow-list Origin. Пусто → разрешаем все. */
  allowedOrigins?: string[];
  /** Политика личности (по умолчанию `off`). */
  auth?: Authenticator;
  /** Какому заголовку прокси верить при определении IP. */
  trustProxy?: TrustProxy;
  /** Потолок соединений на IP (0 — выключен). */
  maxConnsPerIp?: number;
  /** Если задан — `/metrics` требует `Authorization: Bearer <token>`. */
  metricsToken?: string;
  /** Окно ожидания возврата игроков (мс) — для тестов. */
  graceMs?: number;
}

export interface Metrics {
  connectionsTotal: number;
  rejectedIpCap: number;
  rejectedOrigin: number;
  rejectedRoute: number;
  roomsCreated: number;
  matchesFinished: number;
  matchesRated: number;
  matchesUnrated: number;
  matchesAbandoned: number;
}

export interface App {
  httpServer: Server;
  metrics: Metrics;
  /** Снимок счётчиков — то же, что отдаёт `/metrics`. */
  metricsSnapshot(): Record<string, unknown>;
  /** Уведомляет клиентов, сбрасывает лидерборд на диск и закрывает сервер. */
  shutdown(): Promise<void>;
}

function tokensEqual(a: string, b: string): boolean {
  const ba = Buffer.from(a);
  const bb = Buffer.from(b);
  return ba.length === bb.length && timingSafeEqual(ba, bb);
}

export function createApp(options: AppOptions): App {
  const startedAt = Date.now();
  const allowedOrigins = options.allowedOrigins ?? [];
  const auth = options.auth ?? new Authenticator("off");
  const trustProxy = options.trustProxy ?? "off";
  const ipCap = new IpConnCap(options.maxConnsPerIp ?? MAX_CONNS_PER_IP);
  const metrics: Metrics = {
    connectionsTotal: 0,
    rejectedIpCap: 0,
    rejectedOrigin: 0,
    rejectedRoute: 0,
    roomsCreated: 0,
    matchesFinished: 0,
    matchesRated: 0,
    matchesUnrated: 0,
    matchesAbandoned: 0,
  };

  const leaderboard = new Leaderboard(options.leaderboardFile, {
    matchLogPath:
      options.matchLogFile === undefined
        ? defaultMatchLogPath(options.leaderboardFile)
        : options.matchLogFile,
  });
  const rooms = new Map<string, Room>();

  /** Создаёт комнату-матч для пары игроков (общая для lobby и challenge). */
  function createMatch(
    a: OnlineProfile,
    b: OnlineProfile,
    tokenA: string,
    tokenB: string,
    meta: MatchMeta,
  ): string {
    if (rooms.size >= MAX_ROOMS) throw new Error("room cap reached"); // M2
    // L1/L2: непредсказуемые roomId и seed (crypto вместо Math.random/времени).
    const roomId = `m_${randomUUID()}`;
    const seed = randomInt(0, 0x1_0000_0000);
    const room = new Room(
      roomId,
      { matchSeed: seed, participants: [a, b] },
      [tokenA, tokenB],
      (report) => {
        const outcome = leaderboard.recordMatch(report);
        metrics.matchesFinished += 1;
        if (outcome.rated) metrics.matchesRated += 1;
        else metrics.matchesUnrated += 1;
        return outcome;
      },
      () => {
        rooms.delete(roomId);
      },
      {
        // Правила quickmatch задаёт сервер. Клиентский cfg остаётся только в
        // матчах эфира (хост пришёл по ключу) и делает такой матч нерейтинговым.
        allowClientCfg: meta.source === "challenge",
        rateable: meta.rateable,
        unratedReason: meta.unratedReason,
        graceMs: options.graceMs,
        onAbandoned: (info) => {
          metrics.matchesAbandoned += 1;
          leaderboard.recordAbandoned(info);
        },
      },
    );
    rooms.set(roomId, room);
    metrics.roomsCreated += 1;
    // M2: подчищаем комнату, если матч не стартовал за TTL (клиенты не пришли).
    setTimeout(() => {
      const r = rooms.get(roomId);
      if (r && r.state.status === "waiting") {
        r.dispose();
        rooms.delete(roomId);
      }
    }, WAITING_ROOM_TTL_MS).unref();
    return roomId;
  }

  const lobby = new Lobby(createMatch, { auth });
  // Очередь зрителей эфира. Без ключа хост зарегистрироваться не может —
  // очередь принимает зрителей, но матчи не создаются.
  const challenge = new ChallengeQueue(options.challengeHostKey ?? "", createMatch, { auth });

  // maxPayload (H4): кадр > 16 KiB отвергается на уровне ws — отсекает oversized.
  const wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 });

  /** Счётчики без данных игроков (ни id, ни ников, ни IP). */
  function metricsSnapshot(): Record<string, unknown> {
    return {
      uptimeSec: Math.floor((Date.now() - startedAt) / 1000),
      connections: {
        current: wss.clients.size,
        total: metrics.connectionsTotal,
        rejectedIpCap: metrics.rejectedIpCap,
        rejectedOrigin: metrics.rejectedOrigin,
        rejectedRoute: metrics.rejectedRoute,
      },
      rooms: { current: rooms.size, created: metrics.roomsCreated },
      queue: { lobby: lobby.size, challenge: challenge.size },
      matches: {
        finished: metrics.matchesFinished,
        rated: metrics.matchesRated,
        unrated: metrics.matchesUnrated,
        abandoned: metrics.matchesAbandoned,
      },
      auth: {
        mode: auth.mode,
        verified: auth.counters.verified,
        failed: auth.counters.failed,
        rejected: auth.counters.rejected,
      },
      leaderboard: { players: leaderboard.size, subscribers: leaderboard.subscriberCount },
    };
  }

  // ─── HTTP + WS upgrade ───────────────────────────────────────────────────
  const httpServer = createServer((req, res) => {
    const path = (req.url ?? "").split("?")[0];
    if (req.method === "GET" && path === "/healthz") {
      res.writeHead(200, { "content-type": "text/plain" });
      res.end("ok");
      return;
    }
    if (req.method === "GET" && path === "/metrics") {
      const want = options.metricsToken;
      if (want) {
        const got = req.headers.authorization ?? "";
        if (!tokensEqual(got, `Bearer ${want}`)) {
          res.writeHead(401, { "content-type": "text/plain" });
          res.end("unauthorized");
          return;
        }
      }
      res.writeHead(200, { "content-type": "application/json", "cache-control": "no-store" });
      res.end(JSON.stringify(metricsSnapshot()));
      return;
    }
    res.writeHead(404, { "content-type": "text/plain" });
    res.end("not found");
  });

  // Rate-limit подписок лидерборда (H4); лобби/комната держат свои лимитеры.
  const leaderboardLimiter = new RateLimiter();

  // M-B: heartbeat. Обрыв сети без TCP-FIN оставляет сокет OPEN до TCP-таймаута
  // ОС (минуты). Пингуем каждый интервал; кто не ответил pong к следующему
  // тику — terminate() (эмитит close → освобождение слота/комнаты).
  const alive = new WeakMap<WebSocket, boolean>();
  const partyOf = new WeakMap<WebSocket, Route["party"]>();
  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (alive.get(ws) === false) {
        try { ws.terminate(); } catch { /* ignore */ }
        continue;
      }
      alive.set(ws, false);
      try { ws.ping(); } catch { /* ignore */ }
    }
  }, HEARTBEAT_MS);
  heartbeat.unref();

  // Периодический авто-флаш лидерборда: SIGTERM-хендлер спасает при штатной
  // остановке, но ЖЁСТКИЙ краш (SIGKILL / OOM / потеря питания) его обходит.
  const autosave = setInterval(() => void leaderboard.flushNow(), AUTOSAVE_MS);
  autosave.unref();

  let shuttingDown = false;

  function reject(socket: import("node:stream").Duplex, status: string): void {
    try {
      socket.write(`HTTP/1.1 ${status}\r\nConnection: close\r\n\r\n`);
    } catch {
      /* ignore */
    }
    socket.destroy();
  }

  httpServer.on("upgrade", (req, socket, head) => {
    // Ошибка сырого сокета до апгрейда не должна стать unhandled 'error'.
    socket.on("error", () => socket.destroy());
    if (shuttingDown) {
      reject(socket, "503 Service Unavailable");
      return;
    }
    // M5 (CSWSH): если задан allow-list — пускаем только эти Origin.
    // Запросы без Origin (нативные клиенты Flutter/desktop, curl) пропускаем.
    if (allowedOrigins.length > 0) {
      const origin = req.headers.origin;
      if (origin && !allowedOrigins.includes(origin)) {
        metrics.rejectedOrigin += 1;
        reject(socket, "403 Forbidden");
        return;
      }
    }
    // parseRoute сам гасит кривой %-escape (раньше тут бросал decodeURIComponent
    // и сокет оставался висеть).
    const route = parseRoute(req.url);
    if (!route) {
      metrics.rejectedRoute += 1;
      reject(socket, "404 Not Found");
      return;
    }
    const ip = clientIp(req, trustProxy);
    if (ipCap.isFull(ip)) {
      metrics.rejectedIpCap += 1;
      reject(socket, "429 Too Many Requests");
      return;
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      ipCap.acquire(ip);
      ws.once("close", () => ipCap.release(ip));
      wss.emit("connection", ws, req, route);
    });
  });

  wss.on("connection", (ws: WebSocket, _req: IncomingMessage, route: Route) => {
    metrics.connectionsTotal += 1;
    partyOf.set(ws, route.party);
    // ОБЯЗАТЕЛЬНО: без обработчика 'error' любая ошибка сокета (в т.ч.
    // превышение maxPayload, code 1009) эмитит unhandled 'error' и роняет ВЕСЬ
    // процесс. Гасим на уровне соединения — закрываем только этот сокет.
    ws.on("error", () => {
      try {
        ws.close();
      } catch {
        /* ignore */
      }
    });

    // M-B: отмечаем живость; pong от клиента подтверждает, что сокет ещё дышит.
    alive.set(ws, true);
    ws.on("pong", () => alive.set(ws, true));

    if (route.party === "lobby") {
      lobby.handleConnection(ws);
      return;
    }
    if (route.party === "challenge") {
      challenge.handleConnection(ws);
      return;
    }
    if (route.party === "room") {
      const room = rooms.get(route.roomId);
      if (!room) {
        // комната не создана через lobby → отказываем
        try {
          ws.send(JSON.stringify({ type: "error", reason: "room not initialised" }));
          ws.close();
        } catch {
          /* ignore */
        }
        return;
      }
      room.handleConnection(ws);
      return;
    }
    if (route.party === "leaderboard") {
      ws.on("message", (data) => {
        if (!leaderboardLimiter.allow(ws)) return; // H4: дропаем флуд
        try {
          const msg = JSON.parse(String(data)) as { type: string; myId?: string };
          // myId должен быть строкой ограниченной длины (анти-мусор).
          const myId = typeof msg.myId === "string" && msg.myId.length <= 64 ? msg.myId : null;
          if (msg.type === "subscribe") leaderboard.subscribe(ws, myId);
        } catch {
          /* ignore */
        }
      });
      ws.on("close", () => leaderboard.unsubscribe(ws));
      return;
    }
  });

  let shutdownPromise: Promise<void> | null = null;
  function shutdown(): Promise<void> {
    shutdownPromise ??= doShutdown();
    return shutdownPromise;
  }

  async function doShutdown(): Promise<void> {
    shuttingDown = true;
    clearInterval(heartbeat);
    clearInterval(autosave);
    // Сообщаем клиентам причину тем сообщением, которое они уже понимают:
    // `error` есть в протоколе lobby/room/challenge (клиент покажет reason).
    // У лидерборда такого сообщения нет — ему достаётся только close-код.
    const notice = JSON.stringify({ type: "error", reason: SHUTDOWN_REASON });
    for (const ws of wss.clients) {
      try {
        if (partyOf.get(ws) !== "leaderboard" && ws.readyState === 1) ws.send(notice);
        ws.close(1001, SHUTDOWN_REASON); // 1001 Going Away — штатный код
      } catch {
        /* ignore */
      }
    }
    for (const room of rooms.values()) room.dispose();
    try {
      await leaderboard.flushNow();
    } catch (e) {
      console.warn("[server] flush on shutdown failed:", e);
    }
    leaderboard.dispose();
    await new Promise<void>((resolve) => {
      // Кто не ответил на close за секунду — рвём, чтобы не держать остановку.
      const force = setTimeout(() => {
        for (const ws of wss.clients) {
          try { ws.terminate(); } catch { /* ignore */ }
        }
        httpServer.closeAllConnections?.();
      }, 1000);
      httpServer.close(() => {
        clearTimeout(force);
        resolve();
      });
      httpServer.closeIdleConnections?.();
    });
  }

  return { httpServer, metrics, metricsSnapshot, shutdown };
}
