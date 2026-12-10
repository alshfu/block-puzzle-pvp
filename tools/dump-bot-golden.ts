/**
 * dump-bot-golden.ts — генератор эталона ходов бота Hard для сверки двух ядер.
 *
 * За что отвечает файл:
 *   Прогоняет TS-ядро (`legacy-ts/core`) на фиксированных сидах и пишет ходы
 *   бота в `test/golden/bot_hard_moves.json`. Dart-ядро (`lib/core/bot.dart`)
 *   обязано выбрать те же ходы — это проверяет
 *   `test/golden/bot_hard_golden_test.dart`; сам TS сверяется с файлом в
 *   `tests/bot_hard.test.ts`, чтобы эталон не устаревал молча.
 *
 * Харнесс партии (`playBotGame`) — общий с Vitest-тестом, см.
 * `tools/bot-golden-harness.ts`. Dart-тест повторяет его шаг в шаг.
 *
 * Запуск (после любой правки логики или весов Hard — в ОБОИХ ядрах):
 *   npx tsx tools/dump-bot-golden.ts
 */

import { writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

import { botGoldenRuns, playBotGame } from "./bot-golden-harness";

const golden = {
  meta: {
    description:
      "Hard bot move reference. Produced by tools/dump-bot-golden.ts from the " +
      "TS core (legacy-ts/core). The Dart core must choose the same moves. " +
      "Move encoding: 'pieceId@r,c=dr.dc|dr.dc|...'. Board encoding: 81 chars, " +
      "row-major, '.'=empty, '0'/'1'=owner.",
  },
  games: botGoldenRuns.map((run) => ({ ...run, ...playBotGame(run) })),
};

const scriptDir = dirname(fileURLToPath(import.meta.url));
const outPath = resolve(scriptDir, "../test/golden/bot_hard_moves.json");
writeFileSync(outPath, JSON.stringify(golden, null, 2) + "\n", "utf8");

// eslint-disable-next-line no-console
console.log(
  `bot golden written → ${outPath}\n` +
    golden.games
      .map((g) => `  ${g.levels.join(" vs ")} seed ${g.seed}: ${g.moves.length} moves, ${g.scores.join(":")}`)
      .join("\n"),
);
