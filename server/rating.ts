/**
 * rating.ts — анти-фарм ELO: лимит рейтинговых матчей на пару игроков.
 *
 * `PairRateLimiter` считает рейтинговые матчи пары id в скользящем окне
 * (по умолчанию 3 за час, константы в limits.ts). Матч сверх лимита играется
 * как обычно, но рейтинг не двигает. Состояние — в памяти процесса: после
 * рестарта окна обнуляются (приемлемо: рестарты редки, а факт виден в
 * журнале матчей).
 */
import { PAIR_RATED_LIMIT, PAIR_RATED_WINDOW_MS, PAIR_TRACK_MAX } from "./limits";

export class PairRateLimiter {
  /** ключ пары → отметки времени рейтинговых матчей (по возрастанию). */
  private hits = new Map<string, number[]>();

  constructor(
    private readonly limit: number = PAIR_RATED_LIMIT,
    private readonly windowMs: number = PAIR_RATED_WINDOW_MS,
    private readonly now: () => number = () => Date.now(),
    private readonly maxPairs: number = PAIR_TRACK_MAX,
  ) {}

  /** Ключ пары не зависит от порядка игроков. */
  private key(a: string, b: string): string {
    return a < b ? `${a}\u0000${b}` : `${b}\u0000${a}`;
  }

  /**
   * true — матч пары можно засчитать в рейтинг (и он учтён в окне);
   * false — лимит исчерпан.
   */
  tryConsume(a: string, b: string): boolean {
    const now = this.now();
    const k = this.key(a, b);
    const fresh = (this.hits.get(k) ?? []).filter((t) => now - t < this.windowMs);
    if (fresh.length >= this.limit) {
      this.hits.set(k, fresh);
      return false;
    }
    fresh.push(now);
    // delete+set: пара переезжает в конец порядка вставки (для вытеснения).
    this.hits.delete(k);
    this.hits.set(k, fresh);
    if (this.hits.size > this.maxPairs) this.prune(now);
    return true;
  }

  /** Число отслеживаемых пар (для тестов/диагностики). */
  get size(): number {
    return this.hits.size;
  }

  /** Выкидывает истёкшие пары; если всё ещё много — самые давние. */
  private prune(now: number): void {
    for (const [k, ts] of this.hits) {
      if (ts.length === 0 || now - ts[ts.length - 1] >= this.windowMs) this.hits.delete(k);
    }
    for (const k of this.hits.keys()) {
      if (this.hits.size <= this.maxPairs) break;
      this.hits.delete(k);
    }
  }
}
