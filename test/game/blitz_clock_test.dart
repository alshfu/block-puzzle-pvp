/// blitz_clock_test.dart — blitz-таймер идёт по часам, а не по числу тиков.
///
/// За что отвечает файл:
///   Проверяет `GameNotifier` после перевода таймера хода на монотонные часы
///   ([blitzClockProvider]):
///     • придушенный таймер (тики приходят редко) не дарит игроку время —
///       остаток равен «лимит − прошло по часам», таймаут наступает вовремя;
///     • время на паузе в отсчёт не попадает, после паузы он продолжается;
///     • часы по умолчанию — настоящий монотонный `Stopwatch`.
///   Время виртуальное (fake_async); «настоящие часы» подменяются ручными.
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const MatchConfig _config = MatchConfig(mode: MatchMode.hotseat, seed: 4242);

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('придушенный таймер не дарит время: остаток считается по часам', () {
    fakeAsync((async) {
      // Ручные «настоящие» часы: идут независимо от того, как часто тикает
      // таймер (в браузере в фоне / под оверлеем тики приходят раз в секунду).
      var wall = Duration.zero;
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          blitzClockProvider.overrideWithValue(() {
            final start = wall;
            return () => wall - start;
          }),
        ],
      );
      final limit = c.read(gameProvider(_config)).turnLimit;
      expect(limit, defaultConfig.turnTimeStart);

      // Прошло 5 с настоящего времени, а таймер успел тикнуть один раз.
      wall += const Duration(seconds: 5);
      async.elapse(const Duration(milliseconds: 100));
      final s = c.read(gameProvider(_config));
      expect(
        s.turnRemaining,
        closeTo(limit - 5, 1e-9),
        reason: 'по счётчику тиков было бы ${limit - 0.1}',
      );
      expect(s.moveSeq, 0);

      // Ещё один редкий тик уже за пределом лимита → force-place сразу.
      wall += Duration(milliseconds: (limit * 1000).round());
      async.elapse(const Duration(milliseconds: 100));
      final after = c.read(gameProvider(_config));
      expect(after.moveSeq, 1, reason: 'время вышло — фигура поставлена');
      expect(after.current, 1);
      // Новый ход — новый отсчёт с полного лимита.
      expect(after.turnRemaining, after.turnLimit);
      c.dispose();
    });
  });

  test('пауза не съедает время хода и не обнуляет отсчёт', () {
    fakeAsync((async) {
      final c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      final vm = c.read(gameProvider(_config).notifier);
      final limit = c.read(gameProvider(_config)).turnLimit;

      async.elapse(const Duration(seconds: 2));
      expect(
        c.read(gameProvider(_config)).turnRemaining,
        closeTo(limit - 2, 1e-6),
      );

      vm.setPaused(true);
      async.elapse(const Duration(seconds: 90));
      expect(
        c.read(gameProvider(_config)).turnRemaining,
        closeTo(limit - 2, 1e-6),
        reason: 'на паузе время стоит',
      );
      expect(c.read(gameProvider(_config)).moveSeq, 0);

      vm.setPaused(false);
      async.elapse(const Duration(seconds: 1));
      expect(
        c.read(gameProvider(_config)).turnRemaining,
        closeTo(limit - 3, 1e-6),
        reason: 'после паузы отсчёт продолжился с того же места',
      );
      c.dispose();
    });
  });

  test('ровно на лимите — таймаут (без лишнего тика из-за округления)', () {
    fakeAsync((async) {
      final c = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      final limit = c.read(gameProvider(_config)).turnLimit;
      final ms = (limit * 1000).round();
      async.elapse(Duration(milliseconds: ms - 100));
      expect(c.read(gameProvider(_config)).moveSeq, 0);
      async.elapse(const Duration(milliseconds: 100));
      expect(c.read(gameProvider(_config)).moveSeq, 1);
      c.dispose();
    });
  });

  test('часы по умолчанию — настоящий монотонный Stopwatch', () {
    final saved = debugBlitzClockFactory;
    debugBlitzClockFactory = null;
    addTearDown(() => debugBlitzClockFactory = saved);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final clock = c.read(blitzClockProvider)();
    final a = clock();
    final sw = Stopwatch()..start();
    while (sw.elapsedMicroseconds < 2000) {}
    final b = clock();
    expect(a, greaterThanOrEqualTo(Duration.zero));
    expect(b, greaterThan(a), reason: 'часы идут сами, без таймеров');
  });
}
