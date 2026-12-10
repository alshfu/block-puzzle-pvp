/**
 * challenge.ts — очередь зрителей «сыграй против ИИ в эфире».
 *
 * За что отвечает файл:
 *   Singleton-«партия» `/parties/challenge/main`. Зрители встают в очередь
 *   (`queue`), ведущий эфира (вкладка Авто-шоу) регистрируется как хост
 *   (`host` + ключ) и после каждой своей партии просит следующего претендента
 *   (`next`). Сервер создаёт обычную комнату-матч (тот же `Room`, что и у
 *   quickmatch) для пары «хост × первый в очереди» и рассылает обоим `matched`.
 *   Если очередь пуста — хост получает `none` и продолжает показ ИИ против ИИ.
 *
 * Отличия от Lobby: пары составляются только с хостом (зрители друг с другом
 * не матчатся), нет bot-fallback (ждать в очереди можно сколько угодно),
 * хост аутентифицируется ключом `CHALLENGE_HOST_KEY`. Без заданного ключа
 * регистрация хоста отклоняется: чужой клиент не должен перехватить очередь.
 *
 * Сообщения — `ChallengeClient2Server` / `ChallengeServer2Client`
 * (party/protocol.ts).
 */
import { randomUUID, timingSafeEqual } from "node:crypto";
import type {
  ChallengeClient2Server,
  ChallengeServer2Client,
  OnlineProfile,
} from "../party/protocol";
import { isValidProfile, RateLimiter } from "./limits";
import type { Conn } from "./types";

/** Потолок очереди зрителей: защита от безграничного роста при флуде. */
const MAX_QUEUE = 200;

/** Период рассылки позиций (обновляет «ждёте N секунд» у зрителей). */
const POSITION_TICK_MS = 5000;

interface QueueEntry {
  conn: Conn;
  profile: OnlineProfile;
  enqueuedAt: number;
}

/** Сравнение ключей без утечки по времени. */
function keysEqual(a: string, b: string): boolean {
  const ba = Buffer.from(a);
  const bb = Buffer.from(b);
  return ba.length === bb.length && timingSafeEqual(ba, bb);
}

export class ChallengeQueue {
  private queue: QueueEntry[] = [];
  private host: { conn: Conn; profile: OnlineProfile } | null = null;
  private tickTimer: NodeJS.Timeout | null = null;
  private limiter = new RateLimiter();

  /**
   * @param hostKey ключ ведущего (`CHALLENGE_HOST_KEY`); пустая строка —
   *   регистрация хоста выключена.
   * @param onCreateMatch создаёт комнату-матч, возвращает roomId (бросает,
   *   если комнат слишком много).
   */
  constructor(
    private readonly hostKey: string,
    private readonly onCreateMatch: (
      a: OnlineProfile,
      b: OnlineProfile,
      tokenA: string,
      tokenB: string,
    ) => string,
  ) {}

  handleConnection(conn: Conn): void {
    conn.on("message", (data) => {
      if (!this.limiter.allow(conn)) return;
      let msg: ChallengeClient2Server;
      try {
        msg = JSON.parse(String(data));
      } catch {
        return;
      }
      if (msg === null || typeof msg !== "object") return;
      if (msg.type === "queue" && isValidProfile(msg.profile)) {
        this.onQueue(conn, msg.profile);
      } else if (msg.type === "host" && isValidProfile(msg.profile)) {
        this.onHost(conn, msg.profile, msg.key);
      } else if (msg.type === "next") {
        this.onNext(conn);
      } else if (msg.type === "cancel") {
        this.onLeave(conn);
      }
    });
    conn.on("close", () => this.onLeave(conn));
  }

  /** Сколько зрителей сейчас ждут (для тестов и диагностики). */
  get size(): number {
    return this.queue.length;
  }

  private onQueue(conn: Conn, profile: OnlineProfile): void {
    if (this.host?.conn === conn) return; // хост в очередь не встаёт
    if (this.queue.some((q) => q.conn === conn)) return;
    // Один профиль — одно место: повторный вход с того же id (вторая вкладка)
    // вытесняет старое соединение, а не занимает ещё одну позицию.
    this.queue = this.queue.filter((q) => q.profile.id !== profile.id);
    if (this.queue.length >= MAX_QUEUE) {
      this.send(conn, { type: "error", reason: "queue is full" });
      return;
    }
    this.queue.push({ conn, profile, enqueuedAt: Date.now() });
    this.ensureTick();
    this.broadcast();
  }

  private onHost(conn: Conn, profile: OnlineProfile, key: unknown): void {
    if (
      this.hostKey.length === 0 ||
      typeof key !== "string" ||
      !keysEqual(key, this.hostKey)
    ) {
      this.send(conn, { type: "error", reason: "host key rejected" });
      return;
    }
    this.queue = this.queue.filter((q) => q.conn !== conn);
    this.host = { conn, profile };
    this.broadcast();
  }

  /** Хост свободен: отдаём ему первого в очереди либо `none`. */
  private onNext(conn: Conn): void {
    if (this.host?.conn !== conn) return;
    // Пропускаем тех, чьё соединение уже закрыто (close ещё не обработан).
    while (this.queue.length > 0 && this.queue[0].conn.readyState !== 1) {
      this.queue.shift();
    }
    const challenger = this.queue.shift();
    if (!challenger) {
      this.send(conn, { type: "none" });
      return;
    }
    try {
      const tokenHost = randomUUID();
      const tokenChallenger = randomUUID();
      const roomId = this.onCreateMatch(
        this.host.profile,
        challenger.profile,
        tokenHost,
        tokenChallenger,
      );
      this.send(conn, {
        type: "matched",
        roomId,
        opponent: challenger.profile,
        token: tokenHost,
      });
      this.send(challenger.conn, {
        type: "matched",
        roomId,
        opponent: this.host.profile,
        token: tokenChallenger,
      });
    } catch (err) {
      console.error("[challenge] create match failed:", err);
      this.queue.unshift(challenger);
      this.send(conn, { type: "none" });
    }
    this.broadcast();
    this.stopTickIfEmpty();
  }

  private onLeave(conn: Conn): void {
    if (this.host?.conn === conn) this.host = null;
    this.queue = this.queue.filter((q) => q.conn !== conn);
    this.broadcast();
    this.stopTickIfEmpty();
  }

  private ensureTick(): void {
    if (this.tickTimer) return;
    this.tickTimer = setInterval(() => this.broadcast(), POSITION_TICK_MS);
  }

  private stopTickIfEmpty(): void {
    if (this.queue.length === 0 && this.tickTimer) {
      clearInterval(this.tickTimer);
      this.tickTimer = null;
    }
  }

  /** Рассылает зрителям их позиции, хосту — длину очереди. */
  private broadcast(): void {
    const now = Date.now();
    const live = this.host !== null;
    this.queue.forEach((q, idx) => {
      this.send(q.conn, {
        type: "queued",
        position: idx + 1,
        waitedSec: Math.floor((now - q.enqueuedAt) / 1000),
        live,
      });
    });
    if (this.host) {
      this.send(this.host.conn, { type: "waiting", count: this.queue.length });
    }
  }

  private send(conn: Conn, msg: ChallengeServer2Client): void {
    try {
      if (conn.readyState === 1) conn.send(JSON.stringify(msg));
    } catch {
      /* ignore */
    }
  }
}
