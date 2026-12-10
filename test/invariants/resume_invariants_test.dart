/// resume_invariants_test.dart — инварианты сохранения/продолжения партии.
///
/// За что отвечает файл:
///   Ловит класс багов «после возврата игра стала другой»: что-то выбранное
///   игроком не попало в сохранёнку и молча заменилось дефолтом (так партия
///   без таймера после «Продолжить» становилась блицем).
///
/// Инварианты:
///   1. Для КАЖДОЙ комбинации настроек SetupScreen (через реальный путь
///      `gameRoute` → query → `ruleConfigFromParams`) продолжение даёт те же
///      правила, уровень бота и то же состояние партии.
///   2. Продолженная партия идёт дальше ход-в-ход так же, как непрерванная
///      (мешки, RNG бота, очки, руки).
///   3. Сохранёнка от другой партии не подмешивает свои правила.
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/game/saved_game.dart';
import 'package:block_duel/game/saved_game_store.dart';
import 'package:block_duel/ui/screens/setup_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Конфиг новой партии так, как его соберёт роутер из адреса SetupScreen.
MatchConfig _configFromSetup({
  required String mode,
  required BotLevel bot,
  required bool rotation,
  required bool flip,
  required int handSize,
  required bool blitz,
  required String preset,
  required int seed,
}) {
  final uri = Uri.parse(
    gameRoute(
      mode: mode,
      bot: bot,
      rotation: rotation,
      flip: flip,
      handSize: handSize,
      blitz: blitz,
      blitzPreset: preset,
    ),
  );
  final q = uri.queryParameters;
  return MatchConfig(
    mode: MatchConfig.modeFromString(mode),
    seed: seed,
    botLevel: botLevelFromParams(q),
    cfg: ruleConfigFromParams(q) ?? defaultConfig,
  );
}

void main() {
  test('любая комбинация настроек матча переживает «Продолжить»', () async {
    final failures = <String>[];
    int checked = 0;
    int seed = 1000;
    for (final mode in ['bot', 'hotseat', 'arcade']) {
      final bots = mode == 'bot' ? BotLevel.values : [BotLevel.medium];
      for (final bot in bots) {
        for (final rotation in [true, false]) {
          for (final flip in [true, false]) {
            for (final handSize in [1, 2, 3]) {
              for (final (blitz, preset) in [
                (false, 'normal'),
                (true, 'hardcore'),
                (true, 'normal'),
                (true, 'casual'),
              ]) {
                seed++;
                final label =
                    '$mode bot=${bot.name} rot=$rotation flip=$flip '
                    'hand=$handSize blitz=$blitz/$preset';
                final c = await makeContainer();
                final config = _configFromSetup(
                  mode: mode,
                  bot: bot,
                  rotation: rotation,
                  flip: flip,
                  handSize: handSize,
                  blitz: blitz,
                  preset: preset,
                  seed: seed,
                );
                // Один ход человека → авто-сохранение.
                if (!playFirstLegal(c, config)) {
                  failures.add('$label: не удалось сделать первый ход');
                  c.dispose();
                  continue;
                }
                final before = c.read(gameProvider(config));
                final resumeCfg = resumeMatchConfig(
                  mode: config.mode,
                  seed: seed,
                  saved: c.read(savedGameStoreProvider).load(),
                );
                final after = c.read(gameProvider(resumeCfg));

                if (resumeCfg.botLevel != config.botLevel) {
                  failures.add(
                    '$label: уровень бота ${config.botLevel.name} → '
                    '${resumeCfg.botLevel.name}',
                  );
                }
                final want = ruleFields(config.cfg);
                final got = ruleFields(resumeCfg.cfg);
                for (final k in want.keys) {
                  if ('${want[k]}' != '${got[k]}') {
                    failures.add('$label: правило $k ${want[k]} → ${got[k]}');
                  }
                }
                if (gameplayFingerprint(after) != gameplayFingerprint(before)) {
                  failures.add(
                    '$label: состояние после продолжения отличается\n'
                    '  было:  ${gameplayFingerprint(before)}\n'
                    '  стало: ${gameplayFingerprint(after)}',
                  );
                }
                checked++;
                c.dispose();
              }
            }
          }
        }
      }
    }
    expect(checked, greaterThan(200), reason: 'матрица настроек не пуста');
    expect(failures, isEmpty, reason: failures.take(12).join('\n'));
  });

  for (final mode in [MatchMode.hotseat, MatchMode.arcade]) {
    test(
      'продолженная партия (${mode.name}) идёт ход-в-ход как исходная',
      () async {
        for (final seed in [7, 4242, 990017]) {
          final c = await makeContainer();
          final config = MatchConfig(
            mode: mode,
            seed: seed,
            cfg: defaultConfig.copyWith(turnTimerEnabled: false, handSize: 2),
          );
          for (int i = 0; i < 6; i++) {
            playFirstLegal(c, config);
          }
          final resumeCfg = resumeMatchConfig(
            mode: mode,
            seed: seed,
            saved: c.read(savedGameStoreProvider).load(),
          );
          // Важно: читаем продолженную партию ДО следующих ходов исходной.
          expect(
            gameplayFingerprint(c.read(gameProvider(resumeCfg))),
            gameplayFingerprint(c.read(gameProvider(config))),
            reason: 'seed $seed: точка продолжения',
          );
          for (int step = 0; step < 25; step++) {
            final a = playFirstLegal(c, config);
            final b = playFirstLegal(c, resumeCfg);
            expect(b, a, reason: 'seed $seed, шаг $step: наличие хода');
            expect(
              gameplayFingerprint(c.read(gameProvider(resumeCfg))),
              gameplayFingerprint(c.read(gameProvider(config))),
              reason: 'seed $seed, шаг $step',
            );
            if (!a) break;
          }
          c.dispose();
        }
      },
    );
  }

  // Уровни easy/medium выбирают ход со случайностью: если состояние RNG бота
  // не восстановить точно, продолженная партия разойдётся с исходной.
  for (final level in BotLevel.values) {
    testWidgets(
      'продолженная партия с ботом (${level.name}): бот ходит так же, как в исходной',
      (tester) async {
        for (final seed in [31337, 2024, 77]) {
          final c = await makeContainer();
          final config = MatchConfig(
            mode: MatchMode.bot,
            seed: seed,
            botLevel: level,
            cfg: defaultConfig.copyWith(turnTimerEnabled: false),
          );
          // Три полных раунда: человек → бот.
          for (int i = 0; i < 3; i++) {
            expect(playFirstLegal(c, config), isTrue);
            await tester.pump(const Duration(seconds: 1));
          }
          expect(
            c.read(gameProvider(config)).current,
            0,
            reason: 'бот отходил',
          );

          final resumeCfg = resumeMatchConfig(
            mode: MatchMode.bot,
            seed: seed,
            saved: c.read(savedGameStoreProvider).load(),
          );
          expect(resumeCfg.botLevel, level);
          c.read(gameProvider(resumeCfg));

          for (int step = 0; step < 12; step++) {
            final a = playFirstLegal(c, config);
            final b = playFirstLegal(c, resumeCfg);
            expect(b, a);
            await tester.pump(const Duration(seconds: 1));
            expect(
              gameplayFingerprint(c.read(gameProvider(resumeCfg))),
              gameplayFingerprint(c.read(gameProvider(config))),
              reason: 'seed $seed, раунд $step: после хода бота',
            );
            if (!a) break;
          }
          c.dispose();
        }
      },
    );
  }

  test('сохранёнка другой партии не подмешивает свои правила', () async {
    final c = await makeContainer();
    final config = MatchConfig(
      mode: MatchMode.hotseat,
      seed: 5,
      botLevel: BotLevel.hard,
      cfg: defaultConfig.copyWith(turnTimerEnabled: false, handSize: 1),
    );
    playFirstLegal(c, config);
    final other = resumeMatchConfig(
      mode: MatchMode.hotseat,
      seed: 6, // другой seed — это не та партия
      saved: c.read(savedGameStoreProvider).load(),
    );
    expect(ruleFields(other.cfg), ruleFields(defaultConfig));
    expect(other.botLevel, BotLevel.medium);
    c.dispose();
  });

  test('SavedRules покрывает всё, что умеет менять SetupScreen', () {
    // Если SetupScreen научится менять новое поле правил, а SavedRules его не
    // сохранит — round-trip через сохранёнку потеряет его и тест упадёт.
    final q = Uri.parse(
      gameRoute(
        mode: 'bot',
        bot: BotLevel.easy,
        rotation: false,
        flip: false,
        handSize: 1,
        blitz: true,
        blitzPreset: 'casual',
      ),
    ).queryParameters;
    final cfg = ruleConfigFromParams(q)!;
    final back = SavedRules.fromJson(
      SavedRules.of(cfg).toJson(),
    ).applyTo(defaultConfig);
    expect(ruleFields(back), ruleFields(cfg));
  });
}
