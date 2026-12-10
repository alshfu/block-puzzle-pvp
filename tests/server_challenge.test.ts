/**
 * server_challenge.test.ts — тесты очереди зрителей эфира (ChallengeQueue).
 *
 * Покрывает: регистрацию хоста по ключу (и отказ без ключа / с неверным),
 * FIFO-выдачу претендентов по `next`, ответ `none` на пустой очереди, уход
 * зрителя и хоста, дедупликацию по id профиля, рассылку позиций и `waiting`.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

import { ChallengeQueue } from "../server/challenge";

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
  last(type: string): Record<string, unknown> | undefined {
    return [...this.sent].reverse().find((m) => m.type === type);
  }
}

const HOST = { id: "stream-ai", nick: "Stream AI", avatar: "🤖" };
const A = { id: "a", nick: "Alice", avatar: "🦊" };
const B = { id: "b", nick: "Bob", avatar: "🐼" };
const KEY = "secret-host-key";

function setup(key = KEY) {
  const created: Array<[string, string]> = [];
  const q = new ChallengeQueue(key, (a, b, tokenA, tokenB) => {
    expect(tokenA).not.toBe(tokenB);
    created.push([a.id, b.id]);
    return `room-${created.length}`;
  });
  const connect = () => {
    const c = new FakeConn();
    q.handleConnection(c as never);
    return c;
  };
  return { q, created, connect };
}

beforeEach(() => vi.useFakeTimers());
afterEach(() => vi.useRealTimers());

describe("ChallengeQueue — очередь зрителей эфира", () => {
  it("зрители получают позиции по порядку, live=false без хоста", () => {
    const { q, connect } = setup();
    const a = connect();
    const b = connect();
    a.say({ type: "queue", profile: A });
    b.say({ type: "queue", profile: B });
    expect(q.size).toBe(2);
    expect(a.last("queued")).toMatchObject({ position: 1, live: false });
    expect(b.last("queued")).toMatchObject({ position: 2, live: false });
    a.close();
    b.close();
  });

  it("хост с верным ключом: next выдаёт первого в очереди обоим matched", () => {
    const { q, created, connect } = setup();
    const host = connect();
    const a = connect();
    const b = connect();
    host.say({ type: "host", profile: HOST, key: KEY });
    a.say({ type: "queue", profile: A });
    b.say({ type: "queue", profile: B });
    expect(host.last("waiting")).toMatchObject({ count: 2 });
    expect(a.last("queued")).toMatchObject({ position: 1, live: true });

    host.say({ type: "next" });
    expect(created).toEqual([["stream-ai", "a"]]);
    expect(host.last("matched")).toMatchObject({ roomId: "room-1", opponent: A });
    expect(a.last("matched")).toMatchObject({ roomId: "room-1", opponent: HOST });
    expect(host.last("matched")!.token).not.toBe(a.last("matched")!.token);
    // Второй зритель продвинулся на первое место.
    expect(q.size).toBe(1);
    expect(b.last("queued")).toMatchObject({ position: 1 });
    expect(b.last("matched")).toBeUndefined();
    b.close();
    host.close();
  });

  it("next на пустой очереди → none", () => {
    const { created, connect } = setup();
    const host = connect();
    host.say({ type: "host", profile: HOST, key: KEY });
    host.say({ type: "next" });
    expect(host.last("none")).toBeDefined();
    expect(created).toEqual([]);
  });

  it("неверный ключ и выключенный ключ — хост отклонён, next игнорируется", () => {
    for (const serverKey of [KEY, ""]) {
      const { created, connect } = setup(serverKey);
      const fake = connect();
      const a = connect();
      a.say({ type: "queue", profile: A });
      fake.say({ type: "host", profile: HOST, key: "wrong" });
      expect(fake.last("error")).toMatchObject({ reason: "host key rejected" });
      fake.say({ type: "next" });
      expect(created).toEqual([]);
      expect(fake.last("matched")).toBeUndefined();
      a.close();
    }
  });

  it("next от не-хоста (зрителя) не создаёт матч", () => {
    const { created, connect } = setup();
    const host = connect();
    const a = connect();
    const b = connect();
    host.say({ type: "host", profile: HOST, key: KEY });
    a.say({ type: "queue", profile: A });
    b.say({ type: "queue", profile: B });
    b.say({ type: "next" });
    expect(created).toEqual([]);
    a.close();
    b.close();
    host.close();
  });

  it("ушедший зритель выбывает, cancel тоже", () => {
    const { q, connect } = setup();
    const a = connect();
    const b = connect();
    a.say({ type: "queue", profile: A });
    b.say({ type: "queue", profile: B });
    a.close();
    expect(q.size).toBe(1);
    expect(b.last("queued")).toMatchObject({ position: 1 });
    b.say({ type: "cancel" });
    expect(q.size).toBe(0);
  });

  it("тот же профиль из второй вкладки не занимает второе место", () => {
    const { q, connect } = setup();
    const a1 = connect();
    const a2 = connect();
    a1.say({ type: "queue", profile: A });
    a2.say({ type: "queue", profile: A });
    expect(q.size).toBe(1);
    expect(a2.last("queued")).toMatchObject({ position: 1 });
    a2.close();
  });

  it("уход хоста: зрители остаются в очереди с live=false", () => {
    const { q, connect } = setup();
    const host = connect();
    const a = connect();
    host.say({ type: "host", profile: HOST, key: KEY });
    a.say({ type: "queue", profile: A });
    host.close();
    expect(q.size).toBe(1);
    expect(a.last("queued")).toMatchObject({ live: false });
    a.close();
  });

  it("невалидный профиль и мусор не роняют очередь", () => {
    const { q, connect } = setup();
    const c = connect();
    c.handlers.message?.("not json");
    c.handlers.message?.("null");
    c.say({ type: "queue", profile: { id: "", nick: "x", avatar: "y" } });
    c.say({ type: "queue" });
    expect(q.size).toBe(0);
  });
});
