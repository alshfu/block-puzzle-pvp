/**
 * go-live — запуск эфира Авто-шоу на YouTube одной командой, без кликов.
 *
 * Что делает: открывает Chrome (через Playwright) в вертикальном окне 9:16 на
 * странице Авто-шоу, сам захватывает вкладку (флаг Chrome
 * `--auto-accept-this-tab-capture` убирает диалог выбора) и шлёт WebM-чанки на
 * релей `server/stream-relay.ts` по тому же протоколу, что и кнопка «В эфир»
 * (`lib/showcase/broadcast_web.dart`): первый фрейм — JSON `start` с ключом,
 * далее бинарные чанки (здесь — 4 раза в секунду).
 *
 * Запуск (релей должен уже работать: `npm run stream:relay`):
 *   YT_STREAM_KEY=xxxx-xxxx-xxxx-xxxx node tools/go-live.mjs
 *
 * Переменные окружения:
 *   YT_STREAM_KEY  — ключ трансляции из YouTube Studio (обязателен; в аргументы
 *                    не передаётся, чтобы не светиться в списке процессов)
 *   STREAM_RELAY   — адрес релея (по умолчанию ws://localhost:2000)
 *   SHOWCASE_URL   — страница Авто-шоу (по умолчанию прод на GitHub Pages)
 *   LIVE_SECONDS   — длительность эфира в секундах (0/пусто → до Ctrl+C)
 *
 * Остановка: Ctrl+C / SIGTERM — запись останавливается, сокет закрывается,
 * релей завершает ffmpeg, YouTube видит конец сигнала.
 */
import { chromium } from "@playwright/test";

const streamKey = process.env.YT_STREAM_KEY ?? "";
const relayUrl = process.env.STREAM_RELAY ?? "ws://localhost:2000";
const showcaseUrl =
  process.env.SHOWCASE_URL ??
  "https://alshfu.github.io/block-puzzle-pvp/#/showcase";
const liveSeconds = parseInt(process.env.LIVE_SECONDS ?? "0", 10) || 0;

/**
 * Размер страницы в вертикальном окне. Ширина 500 — минимальная ширина окна
 * Chrome: при меньшей справа в кадре остаётся пустая полоса. Захват вкладки
 * снимает реальное окно, поэтому масштаб устройства не эмулируем; на
 * Retina-экране кадр выходит около 1000×1560.
 */
const viewport = { width: 500, height: 800 };

if (!/^[A-Za-z0-9-]{8,60}$/.test(streamKey)) {
  console.error("[go-live] задайте YT_STREAM_KEY (ключ трансляции YouTube)");
  process.exit(2);
}

const browser = await chromium.launch({
  channel: "chrome",
  headless: false,
  args: [
    "--auto-accept-this-tab-capture",
    // Релей живёт на localhost: без этого Chrome показывает запрос «доступ к
    // устройствам в локальной сети», и подключение к релею висит до клика.
    "--disable-features=LocalNetworkAccessChecks",
    // Окно эфира может оказаться в фоне — таймеры и рендер не должны засыпать.
    "--disable-background-timer-throttling",
    "--disable-renderer-backgrounding",
    "--disable-backgrounding-occluded-windows",
  ],
});
const context = await browser.newContext({ viewport });
const page = await context.newPage();
page.on("console", (m) => {
  const text = m.text();
  if (text.startsWith("[go-live]")) console.log(text);
});

console.log("[go-live] Chrome запущен, открываю Авто-шоу…");
await page.goto(showcaseUrl, { waitUntil: "load" });
// Flutter Web поднимается не мгновенно: ждём канвас и первую партию.
await page.waitForSelector("flutter-view, flt-glass-pane, canvas", {
  timeout: 60_000,
});
await page.waitForTimeout(5_000);

console.log("[go-live] страница загружена, начинаю захват…");

/** Код, исполняемый в странице: захват вкладки → MediaRecorder → WS-релей. */
const startCapture = async ({ relay, key }) => {
  // Захват вкладки отдаёт кадры только при перерисовке: пока доска неподвижна,
  // поток замирает, и YouTube жалуется на нехватку видео. Двухпиксельная точка
  // в углу, меняющая оттенок каждый кадр, заставляет Chrome рисовать постоянно.
  const dot = document.createElement("div");
  dot.style.cssText =
    "position:fixed;right:0;bottom:0;width:2px;height:2px;z-index:2147483647;pointer-events:none";
  document.body.appendChild(dot);
  let flip = false;
  const tick = () => {
    flip = !flip;
    dot.style.background = flip ? "#0b0e14" : "#0c0f15";
    requestAnimationFrame(tick);
  };
  requestAnimationFrame(tick);
  const stream = await navigator.mediaDevices.getDisplayMedia({
    video: { frameRate: 30 },
    audio: false,
    preferCurrentTab: true,
  });
  const ws = new WebSocket(relay);
  ws.binaryType = "arraybuffer";
  await new Promise((resolve, reject) => {
    ws.onopen = resolve;
    ws.onerror = () => reject(new Error("relay unreachable: " + relay));
  });
  ws.onmessage = (e) => console.log("[go-live] relay: " + e.data);
  ws.onclose = () => console.log("[go-live] relay socket closed");
  ws.send(JSON.stringify({ type: "start", streamKey: key }));
  const mime = ["video/webm;codecs=vp8", "video/webm"].find((m) =>
    MediaRecorder.isTypeSupported(m),
  );
  const rec = new MediaRecorder(stream, {
    mimeType: mime,
    videoBitsPerSecond: 6_000_000,
  });
  rec.ondataavailable = async (ev) => {
    if (ev.data.size > 0 && ws.readyState === WebSocket.OPEN) {
      ws.send(await ev.data.arrayBuffer());
    }
  };
  rec.onstop = () => {
    stream.getTracks().forEach((t) => t.stop());
    if (ws.readyState === WebSocket.OPEN) ws.close();
  };
  rec.start(250); // мелкие чанки → ровная подача на ингест
  window.__goLiveStop = () => rec.stop();
  const s = stream.getVideoTracks()[0].getSettings();
  return `${s.width}x${s.height}`;
};

// getDisplayMedia требует пользовательского жеста — даём его через CDP
// (userGesture), не кликая по самой игре.
const cdp = await context.newCDPSession(page);
const result = await cdp.send("Runtime.evaluate", {
  expression: `(${startCapture.toString()})(${JSON.stringify({
    relay: relayUrl,
    key: streamKey,
  })})`,
  awaitPromise: true,
  userGesture: true,
  returnByValue: true,
});
if (result.exceptionDetails) {
  console.error(
    "[go-live] не удалось начать захват:",
    result.exceptionDetails.exception?.description ??
      result.exceptionDetails.text,
  );
  await browser.close();
  process.exit(1);
}
console.log(
  `[go-live] в эфире: кадр ${result.result.value}, релей ${relayUrl}` +
    (liveSeconds ? `, ${liveSeconds} c` : ", до Ctrl+C"),
);

let stopping = false;
/** Корректно завершает эфир: стоп записи → закрытие сокета → закрытие Chrome. */
async function stop() {
  if (stopping) return;
  stopping = true;
  console.log("[go-live] завершаю эфир…");
  try {
    await page.evaluate(() => window.__goLiveStop?.());
    await page.waitForTimeout(1_500);
  } catch {
    // страница уже закрыта
  }
  await browser.close();
  process.exit(0);
}
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
browser.on("disconnected", () => process.exit(0));
if (liveSeconds) setTimeout(stop, liveSeconds * 1000);
