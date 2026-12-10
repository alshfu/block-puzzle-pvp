/**
 * Глобальный лидерборд. Singleton в памяти + persistent JSON-файл.
 * ELO K=24, старт 1000. Победа = 1, ничья = 0.5, проигрыш = 0.
 *
 * Hardening перед Steam:
 *   - анти-фарм: `recordMatch` решает, рейтинговый ли матч (минимум ходов,
 *     лимит на пару в окне, флаг rateable от комнаты) — см. limits.ts/rating.ts;
 *   - производительность: топ сортируется один раз на изменение (кеш), рассылка
 *     снапшотов подписчикам троттлится, файл пишется компактным JSON по частям;
 *   - аудит: append-only журнал матчей (JSON Lines) рядом с файлом лидерборда;
 *     сбой записи журнала сервер не роняет.
 */
import { mkdirSync, readFileSync, renameSync } from "node:fs";
import { appendFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import type {
  LeaderboardEntry,
  LeaderboardMatchReport,
  OnlineProfile,
} from "../party/protocol";
import { LEADERBOARD_BROADCAST_THROTTLE_MS, MIN_RATED_MOVES } from "./limits";
import type { MatchOutcome, MatchReport, UnratedReason } from "./protocol_ext";
import { PairRateLimiter } from "./rating";
import type { Conn } from "./types";

const TOP_N = 100;
const START_ELO = 1000;
const K = 24;

/** M3: потолок числа записей (анти-флуд уникальными id) — эвикшен старейших. */
const MAX_ENTRIES = 50_000;

/** M4: дебаунс async-сохранения (мс) — не блокируем event-loop на каждый матч. */
const SAVE_DEBOUNCE_MS = 1_000;

/** Сколько записей сериализуем за один заход, прежде чем уступить event-loop. */
const SERIALIZE_CHUNK = 2_000;

/** Имя журнала матчей по умолчанию (рядом с файлом лидерборда). */
const MATCH_LOG_NAME = "matches.jsonl";

/** Путь журнала матчей по умолчанию: `matches.jsonl` рядом с лидербордом. */
export function defaultMatchLogPath(leaderboardFile: string): string {
  return join(dirname(leaderboardFile), MATCH_LOG_NAME);
}

export interface LeaderboardOptions {
  /** Путь журнала матчей (JSONL). Не задан/`null` — журнал выключен (сервер
   *  по умолчанию включает его через `defaultMatchLogPath`, см. app.ts). */
  matchLogPath?: string | null;
  /** Лимитер рейтинговых матчей пары (инъекция для тестов). */
  pairLimiter?: PairRateLimiter;
  /** Минимальный интервал между рассылками снапшотов (мс). */
  broadcastThrottleMs?: number;
  now?: () => number;
}

/** Строка журнала матчей. Только id и числа — без ников. */
export interface MatchLogRecord {
  ts: number;
  room?: string;
  ids: [string, string];
  /** 0/1 — победитель, -1 — ничья, null — матч брошен без результата. */
  winner: 0 | 1 | -1 | null;
  reason?: string;
  rated: boolean;
  unratedReason?: UnratedReason;
  moves?: number;
  elos?: [number, number];
  deltas?: [number, number];
}

export class Leaderboard {
  private entries = new Map<string, LeaderboardEntry>();
  private subscribers = new Map<Conn, string | null>(); // conn → myId
  private saveTimer: NodeJS.Timeout | null = null;
  // Сериализация записей: все flush чейнятся в одну цепочку, чтобы дебаунс,
  // автосейв и SIGTERM-флаш НИКОГДА не писали в файл параллельно (иначе гонка
  // writeFile/rename в общий tmp могла бы дать обрезанный файл).
  private writing: Promise<void> = Promise.resolve();
  private tmpSeq = 0;

  // Кеш отсортированного вида: пересчитывается один раз на изменение.
  private dirty = true;
  private topCache: LeaderboardEntry[] = [];
  private topJson = "[]";
  private topIndex = new Map<string, number>();
  /** Все рейтинги по убыванию — для ранга вне топа бинарным поиском. */
  private elosDesc: number[] = [];

  // Троттлинг рассылки снапшотов.
  private lastBroadcastAt = -Infinity;
  private broadcastTimer: NodeJS.Timeout | null = null;
  private readonly throttleMs: number;

  // Журнал матчей.
  private readonly matchLogPath: string | null;
  private logging: Promise<void> = Promise.resolve();
  private logDirReady = false;
  private logFailed = false;

  private readonly pairLimiter: PairRateLimiter;
  private readonly now: () => number;

  constructor(private storagePath: string, opts: LeaderboardOptions = {}) {
    this.now = opts.now ?? (() => Date.now());
    this.throttleMs = opts.broadcastThrottleMs ?? LEADERBOARD_BROADCAST_THROTTLE_MS;
    this.pairLimiter = opts.pairLimiter ?? new PairRateLimiter(undefined, undefined, this.now);
    this.matchLogPath = opts.matchLogPath ?? null;
    this.load();
  }

  private load(): void {
    try {
      const raw = readFileSync(this.storagePath, "utf8");
      const arr = JSON.parse(raw) as LeaderboardEntry[];
      for (const e of arr) this.entries.set(e.id, e);
      console.log(`[leaderboard] loaded ${this.entries.size} entries from ${this.storagePath}`);
    } catch (err: unknown) {
      const e = err as { code?: string };
      if (e.code !== "ENOENT") {
        console.warn(`[leaderboard] load failed:`, err);
        // L-C: битый/несовместимый файл. НЕ стартуем с пустой Map поверх него —
        // следующий save() затёр бы историю навсегда. Отодвигаем повреждённый
        // файл в бэкап (.corrupt-<ts>), чтобы его можно было разобрать вручную.
        try {
          renameSync(this.storagePath, `${this.storagePath}.corrupt-${Date.now()}`);
          console.warn(`[leaderboard] повреждённый файл сохранён как .corrupt-*`);
        } catch (mvErr) {
          console.warn(`[leaderboard] не удалось забэкапить повреждённый файл:`, mvErr);
        }
      }
    }
  }

  /** M4: дебаунс — коалесцируем частые матчи в одну отложенную запись. */
  private save(): void {
    if (this.saveTimer) return;
    this.saveTimer = setTimeout(() => {
      this.saveTimer = null;
      this.flush();
    }, SAVE_DEBOUNCE_MS);
  }

  /** Ставит запись в очередь (сериализованно). Fire-and-forget. */
  private flush(): void {
    this.writing = this.writing.then(() => this.doWrite());
  }

  /**
   * Компактный JSON-массив всех записей. Большой список сериализуется частями
   * с уступкой event-loop между ними, чтобы запись не подвешивала матчи.
   * Формат файла прежний (массив записей) — совместим с откатом сервера.
   */
  private async serialize(): Promise<string> {
    const all = [...this.entries.values()];
    if (all.length <= SERIALIZE_CHUNK) return JSON.stringify(all);
    const parts: string[] = [];
    for (let i = 0; i < all.length; i += SERIALIZE_CHUNK) {
      parts.push(JSON.stringify(all.slice(i, i + SERIALIZE_CHUNK)).slice(1, -1));
      await new Promise<void>((resolve) => setImmediate(resolve));
    }
    return `[${parts.join(",")}]`;
  }

  /** Атомарная async-запись (уникальный temp + rename) — без блокировки
   *  event-loop и без риска повреждённого JSON при крахе посреди записи.
   *  Уникальный tmp на каждую запись исключает гонку в общий файл. */
  private async doWrite(): Promise<void> {
    const tmp = `${this.storagePath}.tmp-${process.pid}-${this.tmpSeq++}`;
    try {
      mkdirSync(dirname(this.storagePath), { recursive: true });
      await writeFile(tmp, await this.serialize());
      await rename(tmp, this.storagePath);
    } catch (err) {
      console.warn(`[leaderboard] save failed:`, err);
    }
  }

  /** M-C: немедленный сброс на диск для graceful shutdown (SIGTERM) и
   *  периодического автосейва. Гасит дебаунс и дожидается завершения ВСЕЙ
   *  очереди записей (сериализованно — без гонки), включая журнал матчей. */
  async flushNow(): Promise<void> {
    if (this.saveTimer) {
      clearTimeout(this.saveTimer);
      this.saveTimer = null;
    }
    this.writing = this.writing.then(() => this.doWrite());
    await this.writing;
    await this.logging;
  }

  /** Останавливает отложенные таймеры (для тестов и остановки сервера). */
  dispose(): void {
    if (this.saveTimer) clearTimeout(this.saveTimer);
    if (this.broadcastTimer) clearTimeout(this.broadcastTimer);
    this.saveTimer = null;
    this.broadcastTimer = null;
  }

  /** Возвращает рейтинги [pa, pb] ПОСЛЕ матча (для доставки клиенту).
   *  Совместимая обёртка над `recordMatch`. */
  reportMatch(report: LeaderboardMatchReport): [number, number] {
    return this.recordMatch(report).elos;
  }

  /** Почему матч нельзя засчитать в рейтинг (undefined — можно). */
  private unratedReason(report: MatchReport): UnratedReason | undefined {
    const [pa, pb] = report.participants;
    // H2 (анти-абьюз): матч «сам против себя» (одинаковый id) не влияет на ELO/
    // W-L-D — иначе тривиальный само-фарм рейтинга.
    if (pa.id === pb.id) return "self_match";
    if (report.rateable === false) return report.unratedReason ?? "unverified";
    // Слишком короткий матч (resign/timeout на первых ходах) рейтинг не двигает.
    if (report.moves !== undefined && report.moves < MIN_RATED_MOVES) return "too_short";
    // Проверяем последним: квоту пары тратят только реально засчитанные матчи.
    if (!this.pairLimiter.tryConsume(pa.id, pb.id)) return "pair_limit";
    return undefined;
  }

  /**
   * Учитывает завершённый матч: решает, рейтинговый ли он, обновляет ELO и
   * W/L/D, пишет строку в журнал матчей. Нерейтинговый матч записи не меняет.
   */
  recordMatch(report: MatchReport): MatchOutcome {
    const [pa, pb] = report.participants;
    const why = this.unratedReason(report);
    let outcome: MatchOutcome;
    if (why !== undefined) {
      const ea = this.entries.get(pa.id)?.elo ?? START_ELO;
      const eb = this.entries.get(pb.id)?.elo ?? START_ELO;
      outcome = { elos: [ea, eb], rated: false, unratedReason: why, deltas: [0, 0] };
    } else {
      outcome = this.applyElo(pa, pb, report.winner);
    }
    this.appendMatchLog({
      ts: this.now(),
      room: report.roomId,
      ids: [pa.id, pb.id],
      winner: report.winner,
      reason: report.reason,
      rated: outcome.rated,
      unratedReason: outcome.unratedReason,
      moves: report.moves,
      elos: outcome.elos,
      deltas: outcome.deltas,
    });
    return outcome;
  }

  /** Журналирует начатый матч, брошенный без результата (оба не вернулись). */
  recordAbandoned(info: { roomId?: string; ids: [string, string]; moves?: number }): void {
    this.appendMatchLog({
      ts: this.now(),
      room: info.roomId,
      ids: info.ids,
      winner: null,
      reason: "abandoned",
      rated: false,
      moves: info.moves,
    });
  }

  private applyElo(pa: OnlineProfile, pb: OnlineProfile, winner: 0 | 1 | -1): MatchOutcome {
    const a = this.getOrCreate(pa);
    const b = this.getOrCreate(pb);

    const sa = winner === 0 ? 1 : winner === -1 ? 0.5 : 0;
    const sb = 1 - sa;
    const ea = 1 / (1 + Math.pow(10, (b.elo - a.elo) / 400));
    const eb = 1 - ea;
    const newA = Math.round(a.elo + K * (sa - ea));
    const newB = Math.round(b.elo + K * (sb - eb));
    const now = this.now();

    const updA: LeaderboardEntry = {
      ...a,
      nick: pa.nick,
      avatar: pa.avatar,
      elo: newA,
      wins: a.wins + (winner === 0 ? 1 : 0),
      losses: a.losses + (winner === 1 ? 1 : 0),
      draws: a.draws + (winner === -1 ? 1 : 0),
      updatedAt: now,
    };
    const updB: LeaderboardEntry = {
      ...b,
      nick: pb.nick,
      avatar: pb.avatar,
      elo: newB,
      wins: b.wins + (winner === 1 ? 1 : 0),
      losses: b.losses + (winner === 0 ? 1 : 0),
      draws: b.draws + (winner === -1 ? 1 : 0),
      updatedAt: now,
    };
    this.entries.set(updA.id, updA);
    this.entries.set(updB.id, updB);
    this.dirty = true;
    this.save();
    this.scheduleBroadcast();
    return { elos: [newA, newB], rated: true, deltas: [newA - a.elo, newB - b.elo] };
  }

  private getOrCreate(p: OnlineProfile): LeaderboardEntry {
    const cur = this.entries.get(p.id);
    if (cur) return cur;
    // M3: при переполнении вытесняем запись с самым старым updatedAt.
    if (this.entries.size >= MAX_ENTRIES) this.evictOldest();
    const fresh: LeaderboardEntry = {
      id: p.id,
      nick: p.nick,
      avatar: p.avatar,
      elo: START_ELO,
      wins: 0,
      losses: 0,
      draws: 0,
      updatedAt: this.now(),
    };
    this.entries.set(p.id, fresh);
    this.dirty = true;
    return fresh;
  }

  /** Вытесняет запись с самым старым updatedAt (M3, анти-флуд). */
  private evictOldest(): void {
    let oldestId: string | null = null;
    let oldestAt = Infinity;
    for (const [id, e] of this.entries) {
      if (e.updatedAt < oldestAt) {
        oldestAt = e.updatedAt;
        oldestId = id;
      }
    }
    if (oldestId !== null) this.entries.delete(oldestId);
  }

  // ─── журнал матчей ─────────────────────────────────────────────────────────

  /** Дописывает строку в журнал. Никогда не бросает и не блокирует матч. */
  private appendMatchLog(rec: MatchLogRecord): void {
    const path = this.matchLogPath;
    if (path === null) return;
    let line: string;
    try {
      line = `${JSON.stringify(rec)}\n`;
    } catch {
      return;
    }
    this.logging = this.logging.then(async () => {
      try {
        if (!this.logDirReady) {
          mkdirSync(dirname(path), { recursive: true });
          this.logDirReady = true;
        }
        await appendFile(path, line);
        this.logFailed = false;
      } catch (err) {
        // Предупреждаем один раз на серию сбоев — без спама в журнал systemd.
        if (!this.logFailed) console.warn(`[leaderboard] match log write failed:`, err);
        this.logFailed = true;
        this.logDirReady = false;
      }
    });
  }

  // ─── подписки и снапшоты ───────────────────────────────────────────────────

  subscribe(conn: Conn, myId: string | null): void {
    this.subscribers.set(conn, myId);
    this.sendSnapshot(conn, myId);
  }

  unsubscribe(conn: Conn): void {
    this.subscribers.delete(conn);
  }

  /** Число подписчиков (для метрик). */
  get subscriberCount(): number {
    return this.subscribers.size;
  }

  /** Число записей (для метрик). */
  get size(): number {
    return this.entries.size;
  }

  /** Пересчитывает отсортированный вид, только если данные менялись. */
  private refreshView(): void {
    if (!this.dirty) return;
    const all = [...this.entries.values()].sort((a, b) => b.elo - a.elo);
    this.topCache = all.slice(0, TOP_N);
    this.topJson = JSON.stringify(this.topCache);
    this.topIndex = new Map(this.topCache.map((e, i) => [e.id, i]));
    this.elosDesc = all.map((e) => e.elo);
    this.dirty = false;
  }

  /** Сколько игроков имеют рейтинг строго выше `elo` (бинарный поиск). */
  private countAbove(elo: number): number {
    let lo = 0;
    let hi = this.elosDesc.length;
    while (lo < hi) {
      const mid = (lo + hi) >>> 1;
      if (this.elosDesc[mid] > elo) lo = mid + 1;
      else hi = mid;
    }
    return lo;
  }

  private sendSnapshot(conn: Conn, myId: string | null): void {
    this.refreshView();
    let tail = "";
    if (myId) {
      const idx = this.topIndex.get(myId);
      let you: LeaderboardEntry | undefined;
      let yourRank: number | undefined;
      if (idx !== undefined) {
        you = this.topCache[idx];
        yourRank = idx + 1;
      } else {
        const me = this.entries.get(myId);
        if (me) {
          you = me;
          yourRank = this.countAbove(me.elo) + 1;
        }
      }
      if (you) tail = `,"you":${JSON.stringify(you)},"yourRank":${yourRank}`;
    }
    // Топ сериализован один раз на изменение — на подписчика дописываем хвост.
    safeSend(
      conn,
      `{"type":"snapshot","top":${this.topJson}${tail},"totalPlayers":${this.entries.size}}`,
    );
  }

  /** Рассылка не чаще раза в `throttleMs`: первая сразу, остальные — пачкой. */
  private scheduleBroadcast(): void {
    if (this.subscribers.size === 0) return; // новый подписчик получит снапшот сам
    if (this.broadcastTimer) return;
    const wait = this.lastBroadcastAt + this.throttleMs - this.now();
    if (wait <= 0) {
      this.broadcastSnapshot();
      return;
    }
    this.broadcastTimer = setTimeout(() => {
      this.broadcastTimer = null;
      this.broadcastSnapshot();
    }, wait);
    this.broadcastTimer.unref?.();
  }

  private broadcastSnapshot(): void {
    this.lastBroadcastAt = this.now();
    for (const [conn, myId] of this.subscribers) this.sendSnapshot(conn, myId);
  }
}

function safeSend(conn: Conn, text: string): void {
  try {
    if (conn.readyState === 1 /* OPEN */) conn.send(text);
  } catch {
    /* ignore */
  }
}
