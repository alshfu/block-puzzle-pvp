/**
 * protocol_ext.ts — серверные расширения wire-протокола (hardening перед Steam).
 *
 * `party/protocol.ts` — общий с legacy-клиентом файл, его не трогаем. Здесь
 * описаны НЕОБЯЗАТЕЛЬНЫЕ поля, которые сервер теперь понимает/шлёт сверх него.
 * Старый клиент их не шлёт и молча игнорирует — совместимость сохраняется.
 *
 * Клиент → сервер:
 *   - lobby `queue`, challenge `queue`/`host`: `auth?: {provider, token}`.
 * Сервер → клиент:
 *   - `matched`: `you?: OnlineProfile` (профиль, под которым игрок записан в
 *     матч: id может быть заменён на `steam:…`/`fb:…`), `verified?: boolean`,
 *     `rated?: boolean` (может ли матч вообще быть рейтинговым);
 *   - `state.result`: `rated?: boolean`, `unratedReason?: UnratedReason`.
 */
import type {
  LeaderboardMatchReport,
  OnlineProfile,
} from "../party/protocol";
import type { AuthClaim } from "./auth";

export type { AuthClaim };

/** Почему матч не пошёл в рейтинг. */
export type UnratedReason =
  | "self_match"     // оба слота — один и тот же id
  | "too_short"      // сделано меньше MIN_RATED_MOVES ходов
  | "pair_limit"     // исчерпан лимит рейтинговых матчей пары в окне
  | "unverified"     // AUTH_MODE=optional и кто-то из игроков не проверен
  | "custom_config"; // партия шла по нестандартным правилам

/** Дополнительные поля `matched` (lobby и challenge). */
export interface MatchedExt {
  you?: OnlineProfile;
  verified?: boolean;
  rated?: boolean;
}

/** Метаданные пары при создании комнаты (5-й аргумент onCreateMatch). */
export interface MatchMeta {
  /** Откуда матч: quickmatch-лобби или очередь зрителей эфира. */
  source: "lobby" | "challenge";
  /** Проверена ли личность игроков [a, b]. */
  verified: [boolean, boolean];
  /** false — матч заведомо нерейтинговый (см. `unratedReason`). */
  rateable: boolean;
  unratedReason?: UnratedReason;
}

/** Создаёт комнату-матч, возвращает roomId (бросает при переполнении). */
export type CreateMatchFn = (
  a: OnlineProfile,
  b: OnlineProfile,
  tokenA: string,
  tokenB: string,
  meta: MatchMeta,
) => string;

/** Отчёт комнаты о завершённом матче (расширение отчёта для лидерборда). */
export interface MatchReport extends LeaderboardMatchReport {
  /** Сколько ходов (постановок фигур) сделано суммарно. */
  moves?: number;
  reason?: "deadlock" | "timeout" | "resign";
  roomId?: string;
  /** false — рейтинг не считать (причина в `unratedReason`). */
  rateable?: boolean;
  unratedReason?: UnratedReason;
}

/** Итог учёта матча. */
export interface MatchOutcome {
  /** Рейтинги [a, b] после матча (для нерейтингового — текущие). */
  elos: [number, number];
  rated: boolean;
  unratedReason?: UnratedReason;
  /** Изменение рейтинга [a, b] (нули для нерейтингового). */
  deltas: [number, number];
}
