/// match_settlement_test.dart — накопители матча, расчёт итогов и конец партии.
///
/// За что отвечает файл (регрессии):
///   • накопители матча ([MatchTally]) живут в состоянии партии, пишутся в
///     сохранёнку и переживают resume — разбивка очков сходится со счётом;
///     старые сохранёнки без накопителей читаются (нули);
///   • [MatchSettler.settle] начисляет итоги партии ровно один раз и только по
///     завершении; использует накопители из состояния;
///   • «Смена руки» автосохраняет партию, а при руке без ходов завершает её
///     (тупик), а не оставляет зависшей;
///   • любой конец партии (тупик у бота, таймаут без ходов) стирает сохранёнку.
library;

import 'dart:convert';

import 'package:block_duel/achievements/stats_controller.dart';
import 'package:block_duel/core/core.dart';
import 'package:block_duel/daily/daily_controller.dart';
import 'package:block_duel/feedback/rating_controller.dart';
import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/game_state.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/game/match_settlement.dart';
import 'package:block_duel/game/saved_game.dart';
import 'package:block_duel/game/saved_game_store.dart';
import 'package:block_duel/profile/profile_controller.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../invariants/support.dart' show playFirstLegal;

/// Правила без блица (ход не ограничен по времени).
final RuleConfig _noTimer = defaultConfig.copyWith(turnTimerEnabled: false);

/// Правила с блицем (дефолт ТЗ).
final RuleConfig _blitz = defaultConfig.copyWith(turnTimerEnabled: true);

Future<SharedPreferences> _prefs([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues({...values});
  return SharedPreferences.getInstance();
}

ProviderContainer _containerOn(SharedPreferences prefs) {
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  return c;
}

/// Доска-«шахматка»: ни одно тетромино не помещается (у любой фигуры есть
/// соседние по стороне клетки), и ни одна линия/бокс не заполнены.
String _checkerboard() {
  final sb = StringBuffer();
  for (int r = 0; r < boardSize; r++) {
    for (int c = 0; c < boardSize; c++) {
      sb.write((r + c).isEven ? '0' : '.');
    }
  }
  return sb.toString();
}

/// Сохранёнка-тупик: на доске нет места ни для одной фигуры.
SavedGame _deadlockSave({
  required MatchMode mode,
  required int seed,
  required int current,
  required RuleConfig cfg,
}) => SavedGame(
  mode: mode,
  botLevel: BotLevel.easy,
  seed: seed,
  board: _checkerboard(),
  players: const [
    SavedPlayer(
      score: 40,
      combo: 0,
      name: 'Ты',
      hand: [(id: 'a1', type: PieceType.t), (id: 'a2', type: PieceType.o)],
    ),
    SavedPlayer(
      score: 10,
      combo: 0,
      name: 'Бот',
      hand: [(id: 'b1', type: PieceType.l), (id: 'b2', type: PieceType.s)],
    ),
  ],
  bags: [BagSnapshot.of(Bag(seed)), BagSnapshot.of(Bag(seed ^ 0x9e3779b9))],
  current: current,
  round: 3,
  rules: SavedRules.of(cfg),
);

void main() {
  group('накопители матча', () {
    test('ведутся в состоянии и сходятся со счётом игрока 0', () async {
      final c = _containerOn(await _prefs());
      final config = MatchConfig(
        mode: MatchMode.arcade,
        seed: 77,
        cfg: _noTimer,
      );
      for (int i = 0; i < 40; i++) {
        if (!playFirstLegal(c, config)) break;
      }
      final s = c.read(gameProvider(config));
      final t = s.tally;
      expect(s.players[0].score, greaterThan(0));
      expect(
        t.basePoints + t.bonusPoints + t.perfectPoints,
        s.players[0].score,
        reason: 'разбивка очков должна суммироваться в счёт',
      );
    });

    test('переживают сохранение и «Продолжить»', () async {
      final prefs = await _prefs();
      final c1 = _containerOn(prefs);
      final config = MatchConfig(
        mode: MatchMode.arcade,
        seed: 77,
        cfg: _noTimer,
      );
      for (int i = 0; i < 25; i++) {
        if (!playFirstLegal(c1, config)) break;
      }
      final before = c1.read(gameProvider(config));
      expect(before.gameOver, isFalse, reason: 'партия должна ещё идти');
      expect(before.tally.basePoints, greaterThan(0));

      // «Перезапуск приложения»: новый контейнер поверх того же хранилища.
      final c2 = _containerOn(prefs);
      final saved = c2.read(savedGameStoreProvider).load();
      final resume = resumeMatchConfig(
        mode: MatchMode.arcade,
        seed: 77,
        saved: saved,
      );
      final after = c2.read(gameProvider(resume));
      expect(after.tally.toJson(), before.tally.toJson());
      expect(
        after.tally.basePoints +
            after.tally.bonusPoints +
            after.tally.perfectPoints,
        after.players[0].score,
      );

      // И продолжают копиться после resume.
      expect(playFirstLegal(c2, resume), isTrue);
      final next = c2.read(gameProvider(resume));
      expect(
        next.tally.basePoints +
            next.tally.bonusPoints +
            next.tally.perfectPoints,
        next.players[0].score,
      );
    });

    test('старая сохранёнка без накопителей читается (нули)', () {
      final json = _deadlockSave(
        mode: MatchMode.bot,
        seed: 5,
        current: 0,
        cfg: _noTimer,
      ).toJson()..remove('tally');
      final back = SavedGame.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(back.tally.toJson(), MatchTally.zero.toJson());
    });

    test('MatchTally (де)сериализуется, битые поля → ноль', () {
      const t = MatchTally(
        clears: 7,
        maxMulti: 3,
        bestCombo: 4,
        perfect: true,
        basePoints: 120,
        bonusPoints: 35,
        perfectPoints: 25,
      );
      expect(MatchTally.fromJson(t.toJson()).toJson(), t.toJson());
      final broken = MatchTally.fromJson({'clears': 'x', 'base': 12.0});
      expect(broken.clears, 0);
      expect(broken.basePoints, 12);
      expect(broken.perfect, isFalse);
    });
  });

  group('расчёт итогов партии', () {
    // Hot-seat с победой по отрыву в 1 очко: партия кончается первым же
    // результативным ходом — быстрый детерминированный конец матча.
    final config = MatchConfig(
      mode: MatchMode.hotseat,
      seed: 4242,
      cfg: _noTimer,
      leadToWin: 1,
    );

    Future<ProviderContainer> finished() async {
      final c = _containerOn(await _prefs());
      for (int i = 0; i < 60 && !c.read(gameProvider(config)).gameOver; i++) {
        playFirstLegal(c, config);
      }
      expect(c.read(gameProvider(config)).gameOver, isTrue);
      return c;
    }

    test('пока партия идёт — ничего не начисляется', () async {
      final c = _containerOn(await _prefs());
      c.read(gameProvider(config));
      expect(c.read(matchSettlerProvider).settle(config), isNull);
      expect(c.read(profileControllerProvider).gamesPlayed, 0);
      expect(c.read(statsControllerProvider).games, 0);
    });

    test('итоги выдаются ровно один раз', () async {
      final c = await finished();
      final game = c.read(gameProvider(config));
      final first = c.read(matchSettlerProvider).settle(config);
      expect(first, isNotNull);
      expect(first!.coins, greaterThan(0));
      expect(first.xp, greaterThan(0));

      final profile = c.read(profileControllerProvider);
      final stats = c.read(statsControllerProvider);
      expect(profile.gamesPlayed, 1);
      expect(stats.games, 1);
      expect(stats.totalClears, game.tally.clears);
      expect(stats.bestScore, game.players[0].score);
      expect(c.read(ratingControllerProvider).matches, 1);
      expect(c.read(dailyControllerProvider).dayKey, isNotEmpty);

      // Повторные вызовы (перестроение виджета, двойной listener) — пусто.
      expect(c.read(matchSettlerProvider).settle(config), isNull);
      expect(c.read(matchSettlerProvider).settle(config), isNull);
      expect(c.read(profileControllerProvider).gamesPlayed, 1);
      expect(c.read(profileControllerProvider).xp, profile.xp);
      expect(c.read(profileControllerProvider).coins, profile.coins);
      expect(c.read(statsControllerProvider).games, 1);
      expect(c.read(ratingControllerProvider).matches, 1);
    });

    test('после newGame следующая партия рассчитывается снова', () async {
      final c = await finished();
      expect(c.read(matchSettlerProvider).settle(config), isNotNull);
      c.read(gameProvider(config).notifier).newGame();
      expect(c.read(matchSettlerProvider).settle(config), isNull);
      for (int i = 0; i < 60 && !c.read(gameProvider(config)).gameOver; i++) {
        playFirstLegal(c, config);
      }
      expect(c.read(matchSettlerProvider).settle(config), isNotNull);
      expect(c.read(profileControllerProvider).gamesPlayed, 2);
    });

    test('зрительский bot×bot наград не даёт', () async {
      final c = _containerOn(await _prefs());
      const cfg = MatchConfig(mode: MatchMode.botvbot, seed: 1);
      expect(c.read(matchSettlerProvider).settle(cfg), isNull);
      expect(c.read(profileControllerProvider).gamesPlayed, 0);
    });
  });

  group('«Смена руки»', () {
    test('автосохраняет новую руку', () async {
      final prefs = await _prefs();
      final c = _containerOn(prefs);
      final config = MatchConfig(
        mode: MatchMode.hotseat,
        seed: 9,
        cfg: _noTimer,
      );
      final vm = c.read(gameProvider(config).notifier);
      expect(c.read(savedGameStoreProvider).load(), isNull);

      expect(vm.powerSwapHand(), isTrue);

      final state = c.read(gameProvider(config));
      final saved = c.read(savedGameStoreProvider).load();
      expect(saved, isNotNull, reason: 'после power-up должна быть сохранёнка');
      expect(
        [for (final h in saved!.players[0].hand) h.id],
        [for (final h in state.players[0].hand) h.id],
      );

      // Resume поднимает именно новую руку (power-up не «сгорел»).
      final c2 = _containerOn(prefs);
      final resumed = c2.read(
        gameProvider(
          resumeMatchConfig(mode: MatchMode.hotseat, seed: 9, saved: saved),
        ),
      );
      expect(
        [for (final h in resumed.players[0].hand) h.id],
        [for (final h in state.players[0].hand) h.id],
      );
    });

    test('рука без ходов → партия завершается (а не зависает)', () async {
      final save = _deadlockSave(
        mode: MatchMode.hotseat,
        seed: 31,
        current: 0,
        cfg: _noTimer,
      );
      final prefs = await _prefs();
      final c = _containerOn(prefs);
      c.read(savedGameStoreProvider).save(save);
      final config = resumeMatchConfig(
        mode: MatchMode.hotseat,
        seed: 31,
        saved: save,
      );
      final vm = c.read(gameProvider(config).notifier);
      expect(c.read(gameProvider(config)).gameOver, isFalse);

      expect(vm.powerSwapHand(), isTrue);

      final s = c.read(gameProvider(config));
      expect(s.gameOver, isTrue);
      expect(s.winner, 0, reason: 'победитель — по счёту (40 против 10)');
      expect(c.read(savedGameStoreProvider).load(), isNull);
    });
  });

  group('конец партии стирает сохранёнку', () {
    test('бот без ходов', () async {
      final save = _deadlockSave(
        mode: MatchMode.bot,
        seed: 55,
        current: 1,
        cfg: _noTimer,
      );
      final prefs = await _prefs();
      final c = _containerOn(prefs);
      fakeAsync((async) {
        c.read(savedGameStoreProvider).save(save);
        final config = resumeMatchConfig(
          mode: MatchMode.bot,
          seed: 55,
          saved: save,
        );
        expect(c.read(gameProvider(config)).gameOver, isFalse);
        async.elapse(const Duration(seconds: 5)); // «раздумье» бота
        expect(c.read(gameProvider(config)).gameOver, isTrue);
        expect(
          c.read(savedGameStoreProvider).load(),
          isNull,
          reason: 'законченную партию нельзя «Продолжить»',
        );
      });
    });

    test('таймаут хода без доступных ходов', () async {
      final save = _deadlockSave(
        mode: MatchMode.hotseat,
        seed: 56,
        current: 0,
        cfg: _blitz,
      );
      final prefs = await _prefs();
      final c = _containerOn(prefs);
      fakeAsync((async) {
        c.read(savedGameStoreProvider).save(save);
        final config = resumeMatchConfig(
          mode: MatchMode.hotseat,
          seed: 56,
          saved: save,
        );
        final start = c.read(gameProvider(config));
        expect(start.gameOver, isFalse);
        expect(start.turnLimit.isFinite, isTrue);
        async.elapse(Duration(seconds: start.turnLimit.ceil() + 2));
        expect(c.read(gameProvider(config)).gameOver, isTrue);
        expect(c.read(savedGameStoreProvider).load(), isNull);
      });
    });
  });
}
