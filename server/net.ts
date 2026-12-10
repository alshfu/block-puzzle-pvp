/**
 * net.ts — сетевые мелочи HTTP/WS-слоя (чистые функции, тестируются отдельно).
 *
 *   - `parseRoute` — разбор `/parties/<party>/<roomId>`; кривой percent-escape
 *     не бросает (раньше `decodeURIComponent` ронял upgrade-обработчик и сокет
 *     оставался висеть);
 *   - `clientIp` / `parseTrustProxy` — адрес клиента с учётом доверенного
 *     прокси. Заголовкам верим ТОЛЬКО при явном `TRUST_PROXY`: nginx из
 *     DEPLOY.md выставляет `X-Real-IP` (а `X-Forwarded-For` пропускает от
 *     клиента как есть), поэтому значение по умолчанию — `x-real-ip`;
 *   - `IpConnCap` — потолок одновременных соединений с одного IP.
 */
import type { IncomingHttpHeaders } from "node:http";
import { MAX_CONNS_PER_IP } from "./limits";

export interface Route {
  party: "lobby" | "room" | "leaderboard" | "challenge";
  roomId: string;
}

/** Потолок длины roomId в URL (анти-мусор). */
const MAX_ROOM_ID_LEN = 128;

/** ws://host/parties/<party>/<roomId> — совместимо с PartySocket. */
export function parseRoute(url: string | undefined): Route | null {
  if (!url) return null;
  const m = url.match(/^\/parties\/(lobby|room|leaderboard|challenge)\/([^/?#]+)/);
  if (!m) return null;
  let roomId: string;
  try {
    roomId = decodeURIComponent(m[2]);
  } catch {
    return null; // кривой %-escape (URIError) — это не наш маршрут
  }
  if (roomId.length === 0 || roomId.length > MAX_ROOM_ID_LEN) return null;
  return { party: m[1] as Route["party"], roomId };
}

/** Какому заголовку прокси доверять при определении IP клиента. */
export type TrustProxy = "off" | "x-real-ip" | "x-forwarded-for";

/**
 * Разбор `TRUST_PROXY`: пусто/0/off → не доверяем заголовкам;
 * `1`/`true`/`x-real-ip` → `X-Real-IP` (как в nginx-конфиге из DEPLOY.md);
 * `x-forwarded-for` → крайний справа адрес `X-Forwarded-For` (его дописывает
 * ближайший, то есть доверенный, прокси).
 */
export function parseTrustProxy(raw: string | undefined): TrustProxy {
  const v = (raw ?? "").trim().toLowerCase();
  if (v === "1" || v === "true" || v === "x-real-ip") return "x-real-ip";
  if (v === "x-forwarded-for" || v === "xff") return "x-forwarded-for";
  return "off";
}

/** Приводит адрес к каноничному виду (IPv4-mapped IPv6 → IPv4). */
export function normalizeIp(ip: string | undefined | null): string {
  const v = (ip ?? "").trim().toLowerCase();
  if (v.startsWith("::ffff:") && v.includes(".")) return v.slice(7);
  return v;
}

export function isLoopback(ip: string): boolean {
  return ip === "::1" || ip === "localhost" || ip.startsWith("127.");
}

function headerValue(v: string | string[] | undefined): string | undefined {
  return Array.isArray(v) ? v[v.length - 1] : v;
}

/** IP клиента: заголовок доверенного прокси (если разрешено) либо адрес сокета. */
export function clientIp(
  req: { headers: IncomingHttpHeaders; socket: { remoteAddress?: string } },
  trust: TrustProxy,
): string {
  if (trust === "x-real-ip") {
    const real = normalizeIp(headerValue(req.headers["x-real-ip"]));
    if (real) return real;
  } else if (trust === "x-forwarded-for") {
    const chain = (headerValue(req.headers["x-forwarded-for"]) ?? "").split(",");
    const last = normalizeIp(chain[chain.length - 1]);
    if (last) return last;
  }
  return normalizeIp(req.socket.remoteAddress);
}

/**
 * Потолок одновременных соединений с одного IP. Loopback не ограничиваем:
 * за локальным прокси без `TRUST_PROXY` все клиенты выглядят как 127.0.0.1, и
 * лимит отрезал бы весь прод (сервер при старте об этом предупреждает).
 */
export class IpConnCap {
  private counts = new Map<string, number>();

  constructor(private readonly max: number = MAX_CONNS_PER_IP) {}

  private exempt(ip: string): boolean {
    return this.max <= 0 || ip === "" || isLoopback(ip);
  }

  /** true — с этого IP уже открыт максимум соединений. */
  isFull(ip: string): boolean {
    return !this.exempt(ip) && (this.counts.get(ip) ?? 0) >= this.max;
  }

  acquire(ip: string): void {
    if (this.exempt(ip)) return;
    this.counts.set(ip, (this.counts.get(ip) ?? 0) + 1);
  }

  release(ip: string): void {
    if (this.exempt(ip)) return;
    const n = (this.counts.get(ip) ?? 0) - 1;
    if (n > 0) this.counts.set(ip, n);
    else this.counts.delete(ip);
  }

  /** Число IP с открытыми соединениями (для тестов). */
  get size(): number {
    return this.counts.size;
  }
}
