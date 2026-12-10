/**
 * auth.ts — проверка личности игрока (подключаемые верификаторы).
 *
 * Зачем: до этого `profile.id` целиком задавал клиент — можно было встать в
 * очередь под чужим id и слить чужой ELO. Здесь клиент (необязательно) шлёт
 * `auth: {provider, token}`, сервер проверяет токен у провайдера и САМ
 * назначает id: `steam:<steamid64>` либо `fb:<uid>`. Присланный клиентом id при
 * этом игнорируется, а id с этими префиксами без проверки запрещены всегда.
 *
 * Состав:
 *   - `IdentityVerifier` — интерфейс верификатора (инъекция фейков в тестах);
 *   - `SteamVerifier` — ISteamUserAuth/AuthenticateUserTicket (Steam Web API);
 *   - `FirebaseVerifier` — RS256 JWT Firebase ID token по публичным
 *     сертификатам Google (node:crypto, без зависимостей);
 *   - `Authenticator` — политика режима `AUTH_MODE=off|optional|required`,
 *     кеш удачных проверок, потолок одновременных проверок, счётчики;
 *   - `authenticatorFromEnv` — сборка из переменных окружения.
 *
 * Режимы:
 *   off      — как раньше: токен не проверяется, id от клиента (кроме
 *              зарезервированных префиксов);
 *   optional — токен проверяется, если прислан; без проверки играть можно, но
 *              матч нерейтинговый;
 *   required — без проверенного токена в очередь не пускаем.
 */
import { createHash, createPublicKey, createVerify } from "node:crypto";
import type { OnlineProfile } from "../party/protocol";
import {
  AUTH_CACHE_MAX,
  AUTH_CACHE_TTL_MS,
  AUTH_HTTP_TIMEOUT_MS,
  hasReservedIdPrefix,
  MAX_AUTH_TOKEN_LEN,
  MAX_ID_LEN,
  MAX_PENDING_AUTH,
} from "./limits";

export type AuthProvider = "steam" | "firebase";
export type AuthMode = "off" | "optional" | "required";

/** Необязательное поле `auth` в сообщениях `queue` / `host`. */
export interface AuthClaim {
  provider: AuthProvider;
  token: string;
}

/** Удачная проверка: внешний идентификатор аккаунта у провайдера. */
export interface VerifiedIdentity {
  /** steamid64 либо Firebase uid (без префикса). */
  subject: string;
  /** ms epoch, после которого результат нельзя переиспользовать (exp токена). */
  expiresAt?: number;
}

/**
 * Верификатор одного провайдера. `null` — токен недействителен. Исключение —
 * провайдер недоступен (сеть/5xx): снаружи трактуется как «не проверено».
 */
export interface IdentityVerifier {
  readonly provider: AuthProvider;
  verify(token: string): Promise<VerifiedIdentity | null>;
}

/** Минимальный контракт HTTP-клиента (подмножество fetch) — для инъекции. */
export type FetchLike = (
  url: string,
  init?: { signal?: AbortSignal },
) => Promise<{
  ok: boolean;
  status: number;
  headers: { get(name: string): string | null };
  json(): Promise<unknown>;
}>;

const defaultFetch: FetchLike = (url, init) => fetch(url, init);

/** Префикс серверного id по провайдеру. */
const ID_PREFIX: Record<AuthProvider, string> = { steam: "steam:", firebase: "fb:" };

// ─── Steam ───────────────────────────────────────────────────────────────────

const STEAM_AUTH_URL =
  "https://api.steampowered.com/ISteamUserAuth/AuthenticateUserTicket/v1/";

export interface SteamVerifierOptions {
  /** Publisher Web API key (`STEAM_WEB_API_KEY`). В логи не попадает. */
  apiKey: string;
  /** AppID игры (`STEAM_APP_ID`). */
  appId: string;
  /** Необязательная `identity` тикета (GetAuthTicketForWebApi). */
  identity?: string;
  fetchImpl?: FetchLike;
  timeoutMs?: number;
}

/** Проверка session-тикета Steam (hex) через Steam Web API. */
export class SteamVerifier implements IdentityVerifier {
  readonly provider = "steam" as const;
  private readonly fetchImpl: FetchLike;
  private readonly timeoutMs: number;

  constructor(private readonly opts: SteamVerifierOptions) {
    this.fetchImpl = opts.fetchImpl ?? defaultFetch;
    this.timeoutMs = opts.timeoutMs ?? AUTH_HTTP_TIMEOUT_MS;
  }

  async verify(token: string): Promise<VerifiedIdentity | null> {
    // Тикет — hex-строка; всё остальное отбрасываем до сетевого запроса.
    if (!/^[0-9a-fA-F]+$/.test(token)) return null;
    const qs = new URLSearchParams({
      key: this.opts.apiKey,
      appid: this.opts.appId,
      ticket: token,
    });
    if (this.opts.identity) qs.set("identity", this.opts.identity);
    const res = await this.fetchImpl(`${STEAM_AUTH_URL}?${qs.toString()}`, {
      signal: AbortSignal.timeout(this.timeoutMs),
    });
    // 4xx с телом ошибки — тикет отвергнут; 5xx/429 — Steam недоступен.
    if (!res.ok && (res.status >= 500 || res.status === 429)) {
      throw new Error(`steam api status ${res.status}`);
    }
    if (!res.ok) return null;
    const body = (await res.json()) as {
      response?: {
        params?: { result?: unknown; steamid?: unknown; publisherbanned?: unknown };
      };
    } | null;
    const params = body?.response?.params;
    if (!params || params.result !== "OK") return null;
    if (params.publisherbanned === true) return null;
    const steamId = params.steamid;
    if (typeof steamId !== "string" || !/^\d{17}$/.test(steamId)) return null;
    return { subject: steamId };
  }
}

// ─── Firebase ────────────────────────────────────────────────────────────────

const GOOGLE_CERTS_URL =
  "https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com";

/** Допуск рассинхрона часов при проверке iat/auth_time (сек). */
const CLOCK_SKEW_SEC = 300;

/** Срок кеша сертификатов, если Cache-Control не разобрался. */
const CERTS_FALLBACK_TTL_MS = 60 * 60_000;

/** Не перезапрашивать сертификаты чаще, чем раз в столько мс (неизвестный kid). */
const CERTS_MIN_REFETCH_MS = 60_000;

export interface FirebaseVerifierOptions {
  /** ID проекта Firebase (`FIREBASE_PROJECT_ID`) — сверяется с aud/iss. */
  projectId: string;
  fetchImpl?: FetchLike;
  now?: () => number;
  timeoutMs?: number;
  certsUrl?: string;
}

function b64urlJson(part: string): Record<string, unknown> | null {
  try {
    const v: unknown = JSON.parse(Buffer.from(part, "base64url").toString("utf8"));
    return typeof v === "object" && v !== null && !Array.isArray(v)
      ? (v as Record<string, unknown>)
      : null;
  } catch {
    return null;
  }
}

/** Проверка Firebase ID token (RS256) по публичным сертификатам Google. */
export class FirebaseVerifier implements IdentityVerifier {
  readonly provider = "firebase" as const;
  private readonly fetchImpl: FetchLike;
  private readonly now: () => number;
  private readonly timeoutMs: number;
  private readonly certsUrl: string;
  private certs = new Map<string, string>();
  private certsExpireAt = 0;
  private certsFetchedAt = -Infinity;
  private fetching: Promise<void> | null = null;

  constructor(private readonly opts: FirebaseVerifierOptions) {
    this.fetchImpl = opts.fetchImpl ?? defaultFetch;
    this.now = opts.now ?? (() => Date.now());
    this.timeoutMs = opts.timeoutMs ?? AUTH_HTTP_TIMEOUT_MS;
    this.certsUrl = opts.certsUrl ?? GOOGLE_CERTS_URL;
  }

  async verify(token: string): Promise<VerifiedIdentity | null> {
    const parts = token.split(".");
    if (parts.length !== 3) return null;
    const [h, p, sig] = parts;
    const header = b64urlJson(h);
    const payload = b64urlJson(p);
    if (!header || !payload) return null;
    // Алгоритм фиксирован: никаких `none`/HS256 из заголовка токена.
    if (header.alg !== "RS256" || typeof header.kid !== "string") return null;

    const nowSec = Math.floor(this.now() / 1000);
    const { aud, iss, sub, exp, iat, auth_time: authTime } = payload;
    const projectId = this.opts.projectId;
    if (aud !== projectId) return null;
    if (iss !== `https://securetoken.google.com/${projectId}`) return null;
    if (typeof exp !== "number" || exp <= nowSec) return null;
    if (typeof iat !== "number" || iat > nowSec + CLOCK_SKEW_SEC) return null;
    if (typeof authTime === "number" && authTime > nowSec + CLOCK_SKEW_SEC) return null;
    // `fb:<uid>` обязан уместиться в общий лимит длины id.
    if (typeof sub !== "string" || sub.length === 0) return null;
    if (sub.length > MAX_ID_LEN - ID_PREFIX.firebase.length) return null;

    const pem = await this.certFor(header.kid);
    if (!pem) return null;
    let valid = false;
    try {
      const key = createPublicKey(pem); // принимает PEM X.509-сертификата
      valid = createVerify("RSA-SHA256")
        .update(`${h}.${p}`)
        .verify(key, Buffer.from(sig, "base64url"));
    } catch {
      valid = false;
    }
    return valid ? { subject: sub, expiresAt: exp * 1000 } : null;
  }

  /** Сертификат по kid; при устаревшем кеше/неизвестном kid — перезапрос. */
  private async certFor(kid: string): Promise<string | null> {
    const now = this.now();
    const stale = now >= this.certsExpireAt;
    const unknownKid = !this.certs.has(kid);
    if (stale || (unknownKid && now - this.certsFetchedAt >= CERTS_MIN_REFETCH_MS)) {
      try {
        await this.refresh();
      } catch (err) {
        // Просроченный кеш использовать нельзя: ключ мог быть отозван.
        if (stale) throw err;
      }
    }
    return this.certs.get(kid) ?? null;
  }

  /** Один сетевой запрос на всех ожидающих. */
  private refresh(): Promise<void> {
    this.fetching ??= this.doRefresh().finally(() => {
      this.fetching = null;
    });
    return this.fetching;
  }

  private async doRefresh(): Promise<void> {
    this.certsFetchedAt = this.now();
    const res = await this.fetchImpl(this.certsUrl, {
      signal: AbortSignal.timeout(this.timeoutMs),
    });
    if (!res.ok) throw new Error(`google certs status ${res.status}`);
    const body = await res.json();
    if (typeof body !== "object" || body === null) throw new Error("google certs: bad body");
    const next = new Map<string, string>();
    for (const [kid, pem] of Object.entries(body as Record<string, unknown>)) {
      if (typeof pem === "string") next.set(kid, pem);
    }
    if (next.size === 0) throw new Error("google certs: empty");
    const m = /max-age=(\d+)/i.exec(res.headers.get("cache-control") ?? "");
    const ttlMs = m ? parseInt(m[1], 10) * 1000 : CERTS_FALLBACK_TTL_MS;
    this.certs = next;
    this.certsExpireAt = this.now() + ttlMs;
  }
}

// ─── Политика режима ─────────────────────────────────────────────────────────

/** Итог разбора личности для одного запроса `queue`/`host`. */
export type AuthResolution =
  | { ok: true; profile: OnlineProfile; verified: boolean }
  | { ok: false; reason: string };

export interface AuthCounters {
  /** Токен проверен, id назначен сервером. */
  verified: number;
  /** Запрос отклонён (нет/плохой токен в required, зарезервированный id). */
  rejected: number;
  /** Токен не прошёл проверку (в optional игрок продолжил как непроверенный). */
  failed: number;
}

/** Причины отказа — стабильные строки, клиент может сопоставлять. */
export const AUTH_ERR_RESERVED = "reserved id";
export const AUTH_ERR_REQUIRED = "auth required";
export const AUTH_ERR_FAILED = "auth failed";
export const AUTH_ERR_UNAVAILABLE = "auth unavailable";

/** Разбирает сырое поле `auth` из сообщения. `undefined` — поля нет,
 *  `null` — поле есть, но кривое. */
export function parseAuthClaim(raw: unknown): AuthClaim | null | undefined {
  if (raw === undefined || raw === null) return undefined;
  if (typeof raw !== "object") return null;
  const o = raw as Record<string, unknown>;
  if (o.provider !== "steam" && o.provider !== "firebase") return null;
  if (typeof o.token !== "string" || o.token.length === 0) return null;
  if (o.token.length > MAX_AUTH_TOKEN_LEN) return null;
  return { provider: o.provider, token: o.token };
}

export class Authenticator {
  readonly counters: AuthCounters = { verified: 0, rejected: 0, failed: 0 };
  private readonly verifiers = new Map<AuthProvider, IdentityVerifier>();
  private readonly cache = new Map<string, { subject: string; until: number }>();
  private pending = 0;

  constructor(
    readonly mode: AuthMode = "off",
    verifiers: IdentityVerifier[] = [],
    private readonly now: () => number = () => Date.now(),
  ) {
    for (const v of verifiers) this.verifiers.set(v.provider, v);
  }

  /**
   * Может ли матч пары быть рейтинговым с точки зрения личности: в `optional`
   * — только если проверены оба; в `off`/`required` ограничений нет.
   */
  isRateable(verifiedA: boolean, verifiedB: boolean): boolean {
    return this.mode !== "optional" || (verifiedA && verifiedB);
  }

  /** Какие провайдеры настроены (для предупреждений при старте). */
  get providers(): AuthProvider[] {
    return [...this.verifiers.keys()];
  }

  /**
   * Определяет итоговый профиль. В режиме `off` и когда проверять нечего —
   * отвечает синхронно (поведение и порядок событий как до появления auth);
   * иначе возвращает Promise.
   *
   * @param trusted вызывающий уже доказал право иначе (ключ ведущего эфира):
   *   отсутствие токена не блокирует и не делает матч нерейтинговым.
   */
  resolve(
    profile: OnlineProfile,
    rawClaim: unknown,
    trusted = false,
  ): AuthResolution | Promise<AuthResolution> {
    const claim = this.mode === "off" ? undefined : parseAuthClaim(rawClaim);
    if (claim === undefined) return this.unverified(profile, trusted, AUTH_ERR_REQUIRED);
    if (claim === null) return this.unverified(profile, trusted, AUTH_ERR_FAILED, true);
    return this.verifyClaim(profile, claim, trusted);
  }

  /** Путь без проверенного токена: клиентский id (кроме зарезервированных). */
  private unverified(
    profile: OnlineProfile,
    trusted: boolean,
    requiredReason: string,
    tokenFailed = false,
  ): AuthResolution {
    if (tokenFailed) this.counters.failed += 1;
    if (this.mode === "required" && !trusted) {
      this.counters.rejected += 1;
      return { ok: false, reason: requiredReason };
    }
    if (hasReservedIdPrefix(profile.id)) {
      this.counters.rejected += 1;
      return { ok: false, reason: AUTH_ERR_RESERVED };
    }
    return {
      ok: true,
      profile: { id: profile.id, nick: profile.nick, avatar: profile.avatar },
      verified: trusted,
    };
  }

  private async verifyClaim(
    profile: OnlineProfile,
    claim: AuthClaim,
    trusted: boolean,
  ): Promise<AuthResolution> {
    const verifier = this.verifiers.get(claim.provider);
    if (!verifier) return this.unverified(profile, trusted, AUTH_ERR_FAILED, true);

    const cacheKey = `${claim.provider}:${createHash("sha256").update(claim.token).digest("hex")}`;
    const now = this.now();
    const hit = this.cache.get(cacheKey);
    let subject: string | null = hit && hit.until > now ? hit.subject : null;

    if (subject === null) {
      if (this.pending >= MAX_PENDING_AUTH) {
        return this.unverified(profile, trusted, AUTH_ERR_UNAVAILABLE, true);
      }
      this.pending += 1;
      try {
        const res = await verifier.verify(claim.token);
        if (!res) return this.unverified(profile, trusted, AUTH_ERR_FAILED, true);
        subject = res.subject;
        this.remember(cacheKey, subject, res.expiresAt);
      } catch (err) {
        // Сообщение без URL/токена: в строке запроса Steam лежит API-ключ.
        console.warn(`[auth] ${claim.provider} verifier unavailable:`, (err as Error)?.name ?? "error");
        return this.unverified(profile, trusted, AUTH_ERR_UNAVAILABLE, true);
      } finally {
        this.pending -= 1;
      }
    }
    this.counters.verified += 1;
    return {
      ok: true,
      profile: {
        id: `${ID_PREFIX[claim.provider]}${subject}`,
        nick: profile.nick,
        avatar: profile.avatar,
      },
      verified: true,
    };
  }

  private remember(key: string, subject: string, expiresAt?: number): void {
    const now = this.now();
    if (this.cache.size >= AUTH_CACHE_MAX) {
      for (const [k, v] of this.cache) if (v.until <= now) this.cache.delete(k);
      // Всё ещё полон — вытесняем самые старые вставки.
      for (const k of this.cache.keys()) {
        if (this.cache.size < AUTH_CACHE_MAX) break;
        this.cache.delete(k);
      }
    }
    const until = Math.min(now + AUTH_CACHE_TTL_MS, expiresAt ?? Infinity);
    this.cache.set(key, { subject, until });
  }
}

/** Разбор `AUTH_MODE`; всё незнакомое — `off` (сегодняшнее поведение). */
export function parseAuthMode(raw: string | undefined): AuthMode {
  const v = (raw ?? "").trim().toLowerCase();
  return v === "optional" || v === "required" ? v : "off";
}

/** Собирает Authenticator из окружения (верификаторы — только настроенные). */
export function authenticatorFromEnv(
  env: Record<string, string | undefined> = process.env,
): Authenticator {
  const verifiers: IdentityVerifier[] = [];
  if (env.STEAM_WEB_API_KEY && env.STEAM_APP_ID) {
    verifiers.push(
      new SteamVerifier({
        apiKey: env.STEAM_WEB_API_KEY,
        appId: env.STEAM_APP_ID,
        identity: env.STEAM_TICKET_IDENTITY || undefined,
      }),
    );
  }
  if (env.FIREBASE_PROJECT_ID) {
    verifiers.push(new FirebaseVerifier({ projectId: env.FIREBASE_PROJECT_ID }));
  }
  return new Authenticator(parseAuthMode(env.AUTH_MODE), verifiers);
}
