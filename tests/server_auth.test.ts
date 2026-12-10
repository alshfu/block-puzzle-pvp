/**
 * server_auth.test.ts — проверка личности игрока (server/auth.ts).
 *
 * Покрывает: SteamVerifier и FirebaseVerifier на поддельном fetch (сети нет),
 * политику режимов Authenticator (off / optional / required), запрет
 * зарезервированных префиксов id, кеш удачных проверок и интеграцию с Lobby
 * (серверный id вместо клиентского, отказ в required, нерейтинговый матч в
 * optional). Ключи RSA генерируются на лету; один тест использует заранее
 * подписанный токен и настоящий X.509-сертификат (закрытый ключ не хранится).
 */
import { createSign, generateKeyPairSync } from "node:crypto";
import { describe, expect, it } from "vitest";

import {
  Authenticator,
  FirebaseVerifier,
  parseAuthMode,
  SteamVerifier,
  type AuthResolution,
  type FetchLike,
  type IdentityVerifier,
} from "../server/auth";
import { Lobby } from "../server/lobby";
import type { MatchMeta } from "../server/protocol_ext";

const PROFILE = { id: "client-uuid", nick: "Алиса", avatar: "🦊" };
const STEAM_ID = "76561198000000001";

/** Поддельный fetch: отдаёт заранее заданный ответ и считает вызовы. */
function fakeFetch(
  body: unknown,
  init: { status?: number; cacheControl?: string } = {},
): { fetch: FetchLike; urls: string[] } {
  const urls: string[] = [];
  const status = init.status ?? 200;
  const fetch: FetchLike = async (url) => {
    urls.push(url);
    return {
      ok: status >= 200 && status < 300,
      status,
      headers: { get: (n) => (n.toLowerCase() === "cache-control" ? (init.cacheControl ?? null) : null) },
      json: async () => body,
    };
  };
  return { fetch, urls };
}

/** Верификатор-заглушка: токен `good-<subject>` действителен, `boom` — сбой сети. */
function fakeVerifier(provider: "steam" | "firebase"): IdentityVerifier & { calls: number } {
  return {
    provider,
    calls: 0,
    async verify(token: string) {
      this.calls += 1;
      if (token === "boom") throw new Error("network down");
      return token.startsWith("good-") ? { subject: token.slice(5) } : null;
    },
  };
}

describe("SteamVerifier", () => {
  const ok = { response: { params: { result: "OK", steamid: STEAM_ID, ownersteamid: STEAM_ID } } };

  it("валидный тикет → steamid; запрос уходит с key/appid/ticket", async () => {
    const { fetch, urls } = fakeFetch(ok);
    const v = new SteamVerifier({ apiKey: "KEY", appId: "480", fetchImpl: fetch });
    expect(await v.verify("14000000ABCDEF")).toEqual({ subject: STEAM_ID });
    const u = new URL(urls[0]);
    expect(u.origin + u.pathname).toBe(
      "https://api.steampowered.com/ISteamUserAuth/AuthenticateUserTicket/v1/",
    );
    expect(u.searchParams.get("key")).toBe("KEY");
    expect(u.searchParams.get("appid")).toBe("480");
    expect(u.searchParams.get("ticket")).toBe("14000000ABCDEF");
  });

  it("ответ с ошибкой Steam → null", async () => {
    const { fetch } = fakeFetch({ response: { error: { errorcode: 101, errordesc: "Invalid ticket" } } });
    const v = new SteamVerifier({ apiKey: "KEY", appId: "480", fetchImpl: fetch });
    expect(await v.verify("abcdef")).toBeNull();
  });

  it("не-hex тикет отбрасывается без сетевого запроса", async () => {
    const { fetch, urls } = fakeFetch(ok);
    const v = new SteamVerifier({ apiKey: "KEY", appId: "480", fetchImpl: fetch });
    expect(await v.verify("abc&key=evil")).toBeNull();
    expect(urls).toHaveLength(0);
  });

  it("publisherbanned и кривой steamid → null", async () => {
    const banned = fakeFetch({ response: { params: { result: "OK", steamid: STEAM_ID, publisherbanned: true } } });
    const weird = fakeFetch({ response: { params: { result: "OK", steamid: "not-a-number" } } });
    expect(await new SteamVerifier({ apiKey: "K", appId: "1", fetchImpl: banned.fetch }).verify("ab")).toBeNull();
    expect(await new SteamVerifier({ apiKey: "K", appId: "1", fetchImpl: weird.fetch }).verify("ab")).toBeNull();
  });

  it("5xx от Steam → исключение (провайдер недоступен), 403 → null", async () => {
    const down = fakeFetch({}, { status: 503 });
    const denied = fakeFetch({}, { status: 403 });
    await expect(
      new SteamVerifier({ apiKey: "K", appId: "1", fetchImpl: down.fetch }).verify("ab"),
    ).rejects.toThrow();
    expect(await new SteamVerifier({ apiKey: "K", appId: "1", fetchImpl: denied.fetch }).verify("ab")).toBeNull();
  });
});

describe("FirebaseVerifier", () => {
  const PROJECT = "demo-project";
  const NOW_SEC = 1_800_000_100;
  const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const pubPem = publicKey.export({ type: "spki", format: "pem" }).toString();
  const other = generateKeyPairSync("rsa", { modulusLength: 2048 });

  const b64 = (o: unknown): string => Buffer.from(JSON.stringify(o)).toString("base64url");

  function makeToken(
    claims: Record<string, unknown> = {},
    header: Record<string, unknown> = {},
    key = privateKey,
  ): string {
    const h = b64({ alg: "RS256", kid: "k1", typ: "JWT", ...header });
    const p = b64({
      aud: PROJECT,
      iss: `https://securetoken.google.com/${PROJECT}`,
      sub: "uid-123",
      iat: NOW_SEC - 60,
      exp: NOW_SEC + 3600,
      auth_time: NOW_SEC - 60,
      ...claims,
    });
    const sig = createSign("RSA-SHA256").update(`${h}.${p}`).sign(key).toString("base64url");
    return `${h}.${p}.${sig}`;
  }

  function verifier(nowMs = NOW_SEC * 1000, certs: Record<string, string> = { k1: pubPem }) {
    const f = fakeFetch(certs, { cacheControl: "public, max-age=3600, must-revalidate" });
    let now = nowMs;
    const v = new FirebaseVerifier({ projectId: PROJECT, fetchImpl: f.fetch, now: () => now });
    return { v, urls: f.urls, setNow: (ms: number) => { now = ms; } };
  }

  it("валидный токен → uid и срок действия", async () => {
    const { v } = verifier();
    expect(await v.verify(makeToken())).toEqual({ subject: "uid-123", expiresAt: (NOW_SEC + 3600) * 1000 });
  });

  it("настоящий X.509-сертификат (формат ответа Google) проверяет подпись", async () => {
    // Токен подписан одноразовым ключом, сохранён только сертификат.
    const cert = [
      "-----BEGIN CERTIFICATE-----",
      "MIIC6jCCAdKgAwIBAgIUG046QMpfUWWRHVBeu3Ly9Izl7IQwDQYJKoZIhvcNAQEL",
      "BQAwFDESMBAGA1UEAwwJdGVzdC1vbmx5MCAXDTI2MTIxMDIyMzkwOFoYDzIxMjYx",
      "MTE2MjIzOTA4WjAUMRIwEAYDVQQDDAl0ZXN0LW9ubHkwggEiMA0GCSqGSIb3DQEB",
      "AQUAA4IBDwAwggEKAoIBAQCzZZS7CznDdCzjkBTOoN/MNy8bZA0B1rDU3U6FRzYE",
      "xuxGcvUa5v08H4tzsMAQr7anF7sjowduLoiQYE+72ZjMAgwi/B4boAImX/v5172G",
      "KZLQKBTa4EDSfW8u9hGwgqhbeRyoOYaqFqN4j0d9KQ68YbyoBhxcrxreKQRf6ElA",
      "AOgjim9w+yvYp1OUk+Ub/AoyA0+iUtd5Vv6Phg3JshutiilMGJqS8988tEt3vGYY",
      "ysc9z6pMoEtg6TL4dNgSdP/TrcQvo8SVc52Xn8bU8mINfS8RqJ9eK82jJAMqfBfs",
      "jD9fHGLjkJbELKZq7WsLlTewv8kDvVtDi2+1hBUyyVTjAgMBAAGjMjAwMB0GA1Ud",
      "DgQWBBSzrwsMSJQYmyFK9LSYNmutPY9UqjAPBgNVHRMBAf8EBTADAQH/MA0GCSqG",
      "SIb3DQEBCwUAA4IBAQA6Idtcn1wvZL830Afs6/5h046C9K81HE0s2Sknt561YLef",
      "R9p0EJpseSI2b11aqWxERyxK3AdzksxgB3mPJMezt50ULYltEsm3hSVmKfNn/kqP",
      "v7yqJyBxMVls2plXie9e4Je+qP79tB/ZXP2l1/dQH7ZfPYUn9WenG58CNjp0Cah2",
      "3Pg0ktJC0TcnXUOb3SAlaDYTuQglE19lEmOFcns/dRzH8jtKxHyb/Jb4c/2xXbOX",
      "MQrRjkG8Y45ZknQFw0utGsN6q8sBsnYFf45H8AInpGe7Jzt/Ki8rOUNjTiaLzhNt",
      "aJOybAHglCL7+u3F5vKhwMjTnKFnySGT+4TwVROE",
      "-----END CERTIFICATE-----",
      "",
    ].join("\n");
    const token =
      "eyJhbGciOiJSUzI1NiIsImtpZCI6ImZpeHR1cmUta2lkIiwidHlwIjoiSldUIn0." +
      "eyJhdWQiOiJkZW1vLXByb2plY3QiLCJpc3MiOiJodHRwczovL3NlY3VyZXRva2VuLmdvb2dsZS5jb20vZGVtby1wcm9qZWN0Iiwic3ViIjoiZml4dHVyZVVpZDEyMyIsImlhdCI6MTgwMDAwMDAwMCwiZXhwIjoxODAwMDAzNjAwLCJhdXRoX3RpbWUiOjE4MDAwMDAwMDB9." +
      "BqT6blY0M93ph5UPTqMWKIsZLQ82sR2r6h9a5LGAbgWv1WCcY5A89h_4CdYBoYg6TFj5Yxo_chONX4-KyLYREfbmMvpoI7eNGLsQNdJ1XY4nh4Rpm5SUQTCrhnG7rNu58pxSJsrhfnqpcCxpT7emWdKdKka8N0HTh1iCbfbXZYHiA0pqKR_9fDpGsWfuKRk5xd-j09bt5qRoKg8qaiCLnN1HcYy7hc63UQsxaEo0XUywjylgR04HRrsMo7v5PBB84wIzBL_vXPxLCCRHhiv41v9D97usrzRWO1BIFGw-cCiYkPmHya8OibOiaw4K7YSMXS8hJj5E7KVgxypwf5J8gg";
    const { v } = verifier(NOW_SEC * 1000, { "fixture-kid": cert });
    expect((await v.verify(token))?.subject).toBe("fixtureUid123");
    // Тот же токен после exp — отказ.
    const late = verifier((1_800_003_600 + 1) * 1000, { "fixture-kid": cert });
    expect(await late.v.verify(token)).toBeNull();
  });

  it("чужая подпись, просрочка, чужой aud/iss → null", async () => {
    const { v } = verifier();
    expect(await v.verify(makeToken({}, {}, other.privateKey))).toBeNull();
    expect(await v.verify(makeToken({ exp: NOW_SEC - 1 }))).toBeNull();
    expect(await v.verify(makeToken({ aud: "other-project" }))).toBeNull();
    expect(await v.verify(makeToken({ iss: "https://securetoken.google.com/other-project" }))).toBeNull();
    expect(await v.verify(makeToken({ iat: NOW_SEC + 10_000 }))).toBeNull();
    expect(await v.verify(makeToken({ sub: "" }))).toBeNull();
  });

  it("alg=none / HS256 / мусор не принимаются", async () => {
    const { v } = verifier();
    const none = `${b64({ alg: "none", kid: "k1" })}.${b64({ aud: PROJECT, sub: "x" })}.`;
    expect(await v.verify(none)).toBeNull();
    expect(await v.verify(makeToken({}, { alg: "HS256" }))).toBeNull();
    expect(await v.verify("not-a-jwt")).toBeNull();
    expect(await v.verify("a.b.c")).toBeNull();
  });

  it("неизвестный kid → null", async () => {
    const { v } = verifier();
    expect(await v.verify(makeToken({}, { kid: "unknown" }))).toBeNull();
  });

  it("сертификаты кешируются по Cache-Control и перезапрашиваются по истечении", async () => {
    const { v, urls, setNow } = verifier();
    await v.verify(makeToken());
    await v.verify(makeToken());
    expect(urls).toHaveLength(1); // второй раз — из кеша
    setNow((NOW_SEC + 3601) * 1000); // max-age=3600 истёк
    await v.verify(makeToken({ exp: NOW_SEC + 9000 }));
    expect(urls).toHaveLength(2);
  });

  it("сертификаты недоступны → исключение (а не «токен плохой»)", async () => {
    const f = fakeFetch({}, { status: 500 });
    const v = new FirebaseVerifier({ projectId: PROJECT, fetchImpl: f.fetch, now: () => NOW_SEC * 1000 });
    await expect(v.verify(makeToken())).rejects.toThrow();
  });
});

describe("Authenticator — режимы", () => {
  const claim = (token: string, provider = "steam") => ({ provider, token });

  it("parseAuthMode: незнакомое значение → off", () => {
    expect(parseAuthMode(undefined)).toBe("off");
    expect(parseAuthMode("REQUIRED")).toBe("required");
    expect(parseAuthMode("optional")).toBe("optional");
    expect(parseAuthMode("да")).toBe("off");
  });

  it("off: отвечает синхронно, токен не проверяется, id от клиента", () => {
    const v = fakeVerifier("steam");
    const auth = new Authenticator("off", [v]);
    const res = auth.resolve(PROFILE, claim(`good-${STEAM_ID}`));
    expect(res).not.toBeInstanceOf(Promise);
    expect(res).toEqual({ ok: true, profile: PROFILE, verified: false });
    expect(v.calls).toBe(0);
  });

  it("зарезервированные префиксы без проверки отклоняются во ВСЕХ режимах", async () => {
    for (const mode of ["off", "optional", "required"] as const) {
      const auth = new Authenticator(mode, [fakeVerifier("steam")]);
      for (const id of [`steam:${STEAM_ID}`, "fb:someone", " STEAM:1", "Fb:x"]) {
        const res = await auth.resolve({ ...PROFILE, id }, undefined);
        expect(res.ok, `${mode} ${id}`).toBe(false);
      }
    }
    // И с непрошедшим токеном тоже.
    const auth = new Authenticator("optional", [fakeVerifier("steam")]);
    const res = await auth.resolve({ ...PROFILE, id: `steam:${STEAM_ID}` }, claim("bad"));
    expect(res).toEqual({ ok: false, reason: "reserved id" });
  });

  it("optional: верный токен → серверный id, клиентский игнорируется", async () => {
    const auth = new Authenticator("optional", [fakeVerifier("steam"), fakeVerifier("firebase")]);
    const steam = (await auth.resolve({ ...PROFILE, id: "victim-id" }, claim(`good-${STEAM_ID}`))) as AuthResolution;
    expect(steam).toEqual({ ok: true, profile: { ...PROFILE, id: `steam:${STEAM_ID}` }, verified: true });
    const fb = await auth.resolve(PROFILE, claim("good-uid42", "firebase"));
    expect(fb).toMatchObject({ ok: true, verified: true, profile: { id: "fb:uid42" } });
    expect(auth.counters.verified).toBe(2);
  });

  it("optional: без токена / плохой токен / сбой сети → играет непроверенным", async () => {
    const auth = new Authenticator("optional", [fakeVerifier("steam")]);
    expect(await auth.resolve(PROFILE, undefined)).toEqual({ ok: true, profile: PROFILE, verified: false });
    expect(await auth.resolve(PROFILE, claim("bad"))).toMatchObject({ ok: true, verified: false });
    expect(await auth.resolve(PROFILE, claim("boom"))).toMatchObject({ ok: true, verified: false });
    expect(await auth.resolve(PROFILE, { provider: "nope", token: "x" })).toMatchObject({ ok: true, verified: false });
    expect(auth.counters.failed).toBe(3);
  });

  it("required: без токена, с плохим токеном, при сбое сети — отказ с причиной", async () => {
    const auth = new Authenticator("required", [fakeVerifier("steam")]);
    expect(await auth.resolve(PROFILE, undefined)).toEqual({ ok: false, reason: "auth required" });
    expect(await auth.resolve(PROFILE, claim("bad"))).toEqual({ ok: false, reason: "auth failed" });
    expect(await auth.resolve(PROFILE, claim("boom"))).toEqual({ ok: false, reason: "auth unavailable" });
    // Провайдер не настроен.
    expect(await auth.resolve(PROFILE, claim("good-x", "firebase"))).toEqual({ ok: false, reason: "auth failed" });
    expect(await auth.resolve(PROFILE, claim(`good-${STEAM_ID}`))).toMatchObject({ ok: true, verified: true });
    expect(auth.counters.rejected).toBe(4);
  });

  it("required: доверенный вызывающий (ключ ведущего) проходит без токена", async () => {
    const auth = new Authenticator("required", [fakeVerifier("steam")]);
    expect(await auth.resolve(PROFILE, undefined, true)).toEqual({ ok: true, profile: PROFILE, verified: true });
    // Но зарезервированный id ему всё равно нельзя.
    expect((await auth.resolve({ ...PROFILE, id: "steam:1" }, undefined, true)).ok).toBe(false);
  });

  it("удачная проверка кешируется — повторный queue не дёргает провайдера", async () => {
    const v = fakeVerifier("steam");
    const auth = new Authenticator("required", [v]);
    await auth.resolve(PROFILE, claim(`good-${STEAM_ID}`));
    await auth.resolve(PROFILE, claim(`good-${STEAM_ID}`));
    expect(v.calls).toBe(1);
    await auth.resolve(PROFILE, claim("bad"));
    await auth.resolve(PROFILE, claim("bad"));
    expect(v.calls).toBe(3); // отказы не кешируются
  });

  it("isRateable: в optional рейтинг только когда проверены оба", () => {
    expect(new Authenticator("off").isRateable(false, false)).toBe(true);
    expect(new Authenticator("optional").isRateable(true, false)).toBe(false);
    expect(new Authenticator("optional").isRateable(true, true)).toBe(true);
  });
});

// ─── интеграция с лобби ──────────────────────────────────────────────────────

class FakeConn {
  handlers: Record<string, (data: unknown) => void> = {};
  sent: Record<string, unknown>[] = [];
  readyState = 1;
  on(event: string, cb: (data: unknown) => void): this {
    this.handlers[event] = cb;
    return this;
  }
  send(data: string): void {
    this.sent.push(JSON.parse(data));
  }
  close(): void {
    this.readyState = 3;
    this.handlers.close?.(undefined);
  }
  say(msg: unknown): void {
    this.handlers.message?.(JSON.stringify(msg));
  }
  received(type: string): Record<string, unknown> | undefined {
    return this.sent.find((m) => m.type === type);
  }
}

/** Даёт отработать цепочкам промисов проверки токена. */
const settle = async (): Promise<void> => {
  for (let i = 0; i < 5; i++) await Promise.resolve();
};

function lobbyWith(mode: "off" | "optional" | "required") {
  const created: Array<{ ids: [string, string]; meta: MatchMeta }> = [];
  const lobby = new Lobby(
    (a, b, _ta, _tb, meta) => {
      created.push({ ids: [a.id, b.id], meta });
      return `room-${created.length}`;
    },
    { auth: new Authenticator(mode, [fakeVerifier("steam")]) },
  );
  const connect = (): FakeConn => {
    const c = new FakeConn();
    lobby.handleConnection(c as never);
    return c;
  };
  return { lobby, created, connect };
}

describe("Lobby + auth", () => {
  const A = { id: "a", nick: "Алиса", avatar: "🦊" };
  const B = { id: "b", nick: "Боб", avatar: "🐼" };
  const steamAuth = (n: number) => ({ provider: "steam", token: `good-7656119800000000${n}` });

  it("required: без токена — error и в очередь не попадает", async () => {
    const { lobby, connect } = lobbyWith("required");
    const c = connect();
    c.say({ type: "queue", profile: A });
    await settle();
    expect(c.received("error")?.reason).toBe("auth required");
    expect(lobby.size).toBe(0);
    c.close();
  });

  it("required: проверенные игроки матчатся под серверными id, матч рейтинговый", async () => {
    const { created, connect } = lobbyWith("required");
    const ca = connect();
    const cb = connect();
    // Клиент пытается назваться чужим id — сервер его игнорирует.
    ca.say({ type: "queue", profile: { ...A, id: "victim" }, auth: steamAuth(1) });
    cb.say({ type: "queue", profile: B, auth: steamAuth(2) });
    await settle();
    expect(created).toHaveLength(1);
    expect(created[0].ids).toEqual(["steam:76561198000000001", "steam:76561198000000002"]);
    expect(created[0].meta).toMatchObject({ source: "lobby", verified: [true, true], rateable: true });
    const m = ca.received("matched")!;
    expect((m.you as { id: string }).id).toBe("steam:76561198000000001");
    expect(m.verified).toBe(true);
    expect(m.rated).toBe(true);
    expect((m.opponent as { id: string }).id).toBe("steam:76561198000000002");
  });

  it("optional: проверенный против непроверенного — матч есть, но нерейтинговый", async () => {
    const { created, connect } = lobbyWith("optional");
    const ca = connect();
    const cb = connect();
    ca.say({ type: "queue", profile: A, auth: steamAuth(1) });
    cb.say({ type: "queue", profile: B });
    await settle();
    expect(created).toHaveLength(1);
    // Непроверенный встал в очередь синхронно — он первый в паре.
    expect(created[0].ids).toEqual(["b", "steam:76561198000000001"]);
    expect(created[0].meta).toMatchObject({ verified: [false, true], rateable: false, unratedReason: "unverified" });
    expect(cb.received("matched")?.rated).toBe(false);
    expect(cb.received("matched")?.verified).toBe(false);
  });

  it("off: id с зарезервированным префиксом отклоняется, обычный — как раньше", () => {
    const { lobby, connect } = lobbyWith("off");
    const c = connect();
    c.say({ type: "queue", profile: { ...A, id: "steam:76561198000000001" } });
    expect(c.received("error")?.reason).toBe("reserved id");
    expect(lobby.size).toBe(0);
    c.say({ type: "queue", profile: A, auth: steamAuth(1) }); // токен в off игнорируется
    expect(lobby.size).toBe(1);
    expect(c.received("queued")).toBeDefined();
    c.close();
  });

  it("cancel/close во время проверки токена — в очередь не попадает", async () => {
    const { lobby, connect } = lobbyWith("required");
    const c1 = connect();
    c1.say({ type: "queue", profile: A, auth: steamAuth(1) });
    c1.say({ type: "cancel" });
    const c2 = connect();
    c2.say({ type: "queue", profile: B, auth: steamAuth(2) });
    c2.close();
    await settle();
    expect(lobby.size).toBe(0);
    expect(c1.received("queued")).toBeUndefined();
  });
});
