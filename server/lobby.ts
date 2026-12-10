/**
 * lobby.ts — quickmatch-лобби (`/parties/lobby/main`): очередь и подбор пар.
 *
 * Игрок шлёт `queue` (профиль + необязательный `auth`), сервер ставит его в
 * FIFO-очередь и, как только набирается пара, создаёт комнату и рассылает
 * `matched` с одноразовыми токенами слотов. Долго ждущим — `bot_fallback`.
 *
 * Hardening перед Steam:
 *   - личность: профиль проходит через `Authenticator` (режим AUTH_MODE);
 *     проверенный токен заменяет id на `steam:…`/`fb:…`, id с этими
 *     префиксами от клиента без проверки отклоняются;
 *   - один id — одно место в очереди: новая постановка вытесняет старую,
 *     и игрок никогда не матчится сам с собой.
 */
import type {
  LobbyClient2Server,
  LobbyServer2Client,
  OnlineProfile,
} from "../party/protocol";
import { randomUUID } from "node:crypto";
import { Authenticator, type AuthResolution } from "./auth";
import { isValidProfile, RateLimiter } from "./limits";
import type { CreateMatchFn, MatchedExt, MatchMeta } from "./protocol_ext";
import type { Conn } from "./types";

const BOT_FALLBACK_AFTER_MS = 25_000;

/** Потолок очереди (M2): защита от безграничного роста при флуде постановок. */
const MAX_QUEUE = 500;

/** Причина, с которой вытесняется старая постановка того же id. */
export const LOBBY_ERR_REPLACED = "queued from another session";

interface QueueEntry {
  conn: Conn;
  profile: OnlineProfile;
  verified: boolean;
  enqueuedAt: number;
}

export interface LobbyOptions {
  /** Политика личности. По умолчанию — `off` (id от клиента, как раньше). */
  auth?: Authenticator;
}

export class Lobby {
  private queue: QueueEntry[] = [];
  private tickTimer: NodeJS.Timeout | null = null;
  private limiter = new RateLimiter();
  private readonly auth: Authenticator;
  /** conn → номер идущей проверки токена (защита от гонок cancel/close). */
  private pending = new WeakMap<Conn, number>();
  private pendingSeq = 0;

  constructor(
    private onCreateMatch: CreateMatchFn,
    opts: LobbyOptions = {},
  ) {
    this.auth = opts.auth ?? new Authenticator("off");
  }

  /** Длина очереди (для метрик и тестов). */
  get size(): number {
    return this.queue.length;
  }

  handleConnection(conn: Conn): void {
    conn.on("message", (data) => {
      if (!this.limiter.allow(conn)) return; // H4: дропаем флуд
      let msg: LobbyClient2Server & { auth?: unknown };
      try {
        msg = JSON.parse(String(data));
      } catch {
        return;
      }
      if (msg === null || typeof msg !== "object") return; // H-A: не роняем процесс на null
      if (msg.type === "queue" && isValidProfile(msg.profile)) {
        this.onQueue(conn, msg.profile, msg.auth);
      } else if (msg.type === "cancel") this.onCancel(conn);
    });
    conn.on("close", () => this.onCancel(conn));
  }

  private onQueue(conn: Conn, profile: OnlineProfile, rawAuth: unknown): void {
    if (this.pending.has(conn)) return; // проверка токена уже идёт
    const res = this.auth.resolve(profile, rawAuth);
    if (!(res instanceof Promise)) {
      this.onResolved(conn, res);
      return;
    }
    const seq = ++this.pendingSeq;
    this.pending.set(conn, seq);
    res
      .catch((): AuthResolution => ({ ok: false, reason: "auth unavailable" }))
      .then((r) => {
        // cancel/close/повторная постановка за время проверки — результат не нужен.
        if (this.pending.get(conn) !== seq) return;
        this.pending.delete(conn);
        if (conn.readyState !== 1) return;
        this.onResolved(conn, r);
      });
  }

  private onResolved(conn: Conn, res: AuthResolution): void {
    if (!res.ok) {
      this.send(conn, { type: "error", reason: res.reason });
      return;
    }
    this.enqueue(conn, res.profile, res.verified);
  }

  private enqueue(conn: Conn, profile: OnlineProfile, verified: boolean): void {
    if (!this.queue.some((q) => q.conn === conn)) {
      // Один id — одно место: новая постановка вытесняет старую (вторая
      // вкладка/устройство), иначе игрок мог бы сматчиться сам с собой.
      const stale = this.queue.filter((q) => q.profile.id === profile.id);
      if (stale.length > 0) {
        this.queue = this.queue.filter((q) => q.profile.id !== profile.id);
        for (const q of stale) this.send(q.conn, { type: "error", reason: LOBBY_ERR_REPLACED });
      }
      if (this.queue.length >= MAX_QUEUE) return; // M2: потолок очереди
      this.queue.push({ conn, profile, verified, enqueuedAt: Date.now() });
    }
    this.ensureTick();
    this.tryMatch();
    this.broadcastPositions();
  }

  private onCancel(conn: Conn): void {
    this.pending.delete(conn);
    this.queue = this.queue.filter((q) => q.conn !== conn);
    this.broadcastPositions();
    this.stopTickIfEmpty();
  }

  private ensureTick(): void {
    if (this.tickTimer) return;
    this.tickTimer = setInterval(() => this.tick(), 5000);
  }
  private stopTickIfEmpty(): void {
    if (this.queue.length === 0 && this.tickTimer) {
      clearInterval(this.tickTimer);
      this.tickTimer = null;
    }
  }
  private tick(): void {
    const now = Date.now();
    const still: QueueEntry[] = [];
    for (const q of this.queue) {
      if (now - q.enqueuedAt >= BOT_FALLBACK_AFTER_MS) {
        this.send(q.conn, { type: "bot_fallback" });
      } else {
        still.push(q);
      }
    }
    this.queue = still;
    this.broadcastPositions();
    this.stopTickIfEmpty();
  }

  private tryMatch(): void {
    for (;;) {
      if (this.queue.length < 2) return;
      const a = this.queue[0];
      // Никогда не сводим id с самим собой (страховка поверх дедупликации).
      const bi = this.queue.findIndex((q, i) => i > 0 && q.profile.id !== a.profile.id);
      if (bi === -1) return;
      const b = this.queue[bi];
      const rateable = this.auth.isRateable(a.verified, b.verified);
      const meta: MatchMeta = {
        source: "lobby",
        verified: [a.verified, b.verified],
        rateable,
        unratedReason: rateable ? undefined : "unverified",
      };
      let roomId: string;
      // SEC-2: одноразовые секреты слотов для аутентификации в комнате.
      const tokenA = randomUUID();
      const tokenB = randomUUID();
      try {
        roomId = this.onCreateMatch(a.profile, b.profile, tokenA, tokenB, meta);
      } catch (err) {
        console.error("[lobby] tryMatch failed:", err);
        return; // оба остаются в очереди на прежних местах
      }
      this.queue.splice(bi, 1);
      this.queue.shift();
      this.send(a.conn, {
        type: "matched", roomId, opponent: b.profile, token: tokenA,
        you: a.profile, verified: a.verified, rated: rateable,
      });
      this.send(b.conn, {
        type: "matched", roomId, opponent: a.profile, token: tokenB,
        you: b.profile, verified: b.verified, rated: rateable,
      });
    }
  }

  private broadcastPositions(): void {
    const now = Date.now();
    this.queue.forEach((q, idx) => {
      this.send(q.conn, {
        type: "queued",
        position: idx + 1,
        waitedSec: Math.floor((now - q.enqueuedAt) / 1000),
      });
    });
  }

  private send(conn: Conn, msg: LobbyServer2Client & MatchedExt): void {
    try {
      if (conn.readyState === 1) conn.send(JSON.stringify(msg));
    } catch {
      /* ignore */
    }
  }
}
