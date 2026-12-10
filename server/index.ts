/**
 * BlockDuel multiplayer backend — standalone Node.js + ws.
 *
 * Точка входа: читает переменные окружения, собирает сервер (`createApp` из
 * app.ts — там маршруты и вся логика HTTP/WS), слушает порт и вешает
 * обработчики сигналов.
 *
 * Запуск:
 *   npx tsx server/index.ts
 * Переменные окружения:
 *   PORT                — порт (по умолчанию 1999)
 *   CHALLENGE_HOST_KEY  — ключ ведущего эфира для очереди зрителей (пусто → выкл.)
 *   LEADERBOARD_FILE    — путь к persistent JSON (по умолч. ./data/leaderboard.json)
 *   MATCH_LOG_FILE      — журнал матчей JSONL (по умолч. matches.jsonl рядом с
 *                         лидербордом; `off` — выключить)
 *   ALLOWED_ORIGINS     — CSV allow-list Origin (пусто → все)
 *   REQUIRE_ROOM_TOKEN  — `1` → hello без roomToken отклоняется
 *   AUTH_MODE           — off | optional | required (по умолч. off)
 *   STEAM_WEB_API_KEY, STEAM_APP_ID, STEAM_TICKET_IDENTITY — верификатор Steam
 *   FIREBASE_PROJECT_ID — верификатор Firebase ID token
 *   TRUST_PROXY         — `1`/`x-real-ip` либо `x-forwarded-for`: верить
 *                         заголовку прокси при определении IP (по умолч. нет)
 *   MAX_CONNS_PER_IP    — потолок соединений на IP (по умолч. 20; 0 — выкл.)
 *   METRICS_TOKEN       — если задан, /metrics требует Bearer-токен
 */
import type { OnlineProfile } from "../party/protocol";
import { createApp } from "./app";
import { authenticatorFromEnv } from "./auth";
import { MAX_CONNS_PER_IP } from "./limits";
import { parseTrustProxy } from "./net";

const PORT = parseInt(process.env.PORT ?? "1999", 10);
const LEADERBOARD_FILE = process.env.LEADERBOARD_FILE ?? "./data/leaderboard.json";

/** M5: allow-list Origin (CSV в env). Пусто → разрешаем все (не ломаем прод). */
const ALLOWED_ORIGINS = (process.env.ALLOWED_ORIGINS ?? "")
  .split(",")
  .map((s) => s.trim())
  .filter((s) => s.length > 0);

const rawLog = (process.env.MATCH_LOG_FILE ?? "").trim();
const MATCH_LOG_FILE = rawLog === "" ? undefined : rawLog.toLowerCase() === "off" ? null : rawLog;

const rawCap = parseInt(process.env.MAX_CONNS_PER_IP ?? "", 10);
const maxConnsPerIp = Number.isFinite(rawCap) && rawCap >= 0 ? rawCap : MAX_CONNS_PER_IP;

const auth = authenticatorFromEnv();
const trustProxy = parseTrustProxy(process.env.TRUST_PROXY);

const app = createApp({
  leaderboardFile: LEADERBOARD_FILE,
  matchLogFile: MATCH_LOG_FILE,
  challengeHostKey: process.env.CHALLENGE_HOST_KEY ?? "",
  allowedOrigins: ALLOWED_ORIGINS,
  auth,
  trustProxy,
  maxConnsPerIp,
  metricsToken: process.env.METRICS_TOKEN || undefined,
});

// Hardening-предупреждения: безопасность прода держится на env-переменных,
// поэтому при старте явно сообщаем, если они не заданы (поведение не меняем,
// чтобы не сломать ещё не обновлённых клиентов).
if (ALLOWED_ORIGINS.length === 0) {
  console.warn(
    "[server] WARN: ALLOWED_ORIGINS не задан — принимаются все Origin (риск CSWSH). См. DEPLOY.md",
  );
}
if (process.env.REQUIRE_ROOM_TOKEN !== "1") {
  console.warn(
    "[server] WARN: REQUIRE_ROOM_TOKEN != 1 — roomToken не обязателен. См. DEPLOY.md",
  );
}
if (auth.mode === "off") {
  console.warn(
    "[server] WARN: AUTH_MODE=off — id игрока задаёт клиент (личность не проверяется).",
  );
} else if (auth.providers.length === 0) {
  console.warn(
    `[server] WARN: AUTH_MODE=${auth.mode}, но ни один верификатор не настроен ` +
      "(STEAM_WEB_API_KEY+STEAM_APP_ID / FIREBASE_PROJECT_ID) — токены проверить нечем.",
  );
}
if (trustProxy === "off") {
  console.warn(
    "[server] WARN: TRUST_PROXY не задан — за локальным прокси (nginx) лимит соединений " +
      "на IP не действует (все клиенты видны как loopback).",
  );
}

app.httpServer.listen(PORT, () => {
  console.log(
    `[server] listening on :${PORT} (leaderboard at ${LEADERBOARD_FILE}, auth=${auth.mode})`,
  );
});

// ─── graceful shutdown & last-line defense ──────────────────────────────────
// M-C: при `systemctl restart` (SIGTERM) уведомляем клиентов и сбрасываем
// дебаунс-лидерборд на диск, иначе результаты за последнюю ≤1с теряются.
let shuttingDown = false;
function shutdown(signal: string): void {
  if (shuttingDown) return;
  shuttingDown = true;
  console.log(`[server] ${signal} — notifying clients, flushing leaderboard`);
  setTimeout(() => process.exit(0), 3000).unref(); // страховка от зависших сокетов
  void app.shutdown().finally(() => process.exit(0));
}
process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));

// H-A (defense-in-depth): кривое сообщение/промис не должно ронять весь процесс
// и с ним соседний сайт на VPS. Гарды в room/lobby — первая линия, это — вторая.
process.on("uncaughtException", (err) => console.error("[server] uncaughtException:", err));
process.on("unhandledRejection", (err) => console.error("[server] unhandledRejection:", err));

// также экспорт типа для совместимости с другими файлами
export type { OnlineProfile };
