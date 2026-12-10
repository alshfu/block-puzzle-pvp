/// pause_invariants_test.dart — инварианты паузы (ViewModel).
///
/// За что отвечает файл:
///   Ловит класс багов «пауза не замораживает партию»: время продолжает идти,
///   бот ходит, фигуру можно поставить другим каналом ввода (клавиатура,
///   pilot, power-up), а после снятия паузы партия оказывается не той.
///
/// Инвариант: пока партия на паузе, её отпечаток не меняется НИ ОТ ЧЕГО, кроме
/// снятия паузы; после снятия — совпадает с отпечатком до паузы.
/// Время в `testWidgets` виртуальное — `tester.pump(d)` двигает таймеры.
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  testWidgets('пауза останавливает таймер хода и не сбрасывает его', (
    tester,
  ) async {
    final c = await makeContainer();
    const config = MatchConfig(mode: MatchMode.hotseat, seed: 11);
    final vm = c.read(gameProvider(config).notifier);
    final limit = c.read(gameProvider(config)).turnLimit;

    await tester.pump(const Duration(seconds: 2));
    final beforePause = c.read(gameProvider(config)).turnRemaining;
    expect(beforePause, lessThan(limit), reason: 'таймер шёл');

    vm.setPaused(true);
    final frozen = fingerprint(c.read(gameProvider(config)));
    await tester.pump(const Duration(seconds: 30));
    expect(fingerprint(c.read(gameProvider(config))), frozen);

    vm.setPaused(false);
    expect(
      c.read(gameProvider(config)).turnRemaining,
      closeTo(beforePause, 0.11),
      reason: 'после паузы время продолжается с того же места',
    );
    await tester.pump(const Duration(seconds: 1));
    expect(
      c.read(gameProvider(config)).turnRemaining,
      closeTo(beforePause - 1, 0.21),
    );
    c.dispose();
  });

  testWidgets('пауза не включает таймер в партии без блица', (tester) async {
    final c = await makeContainer();
    final config = MatchConfig(
      mode: MatchMode.bot,
      seed: 12,
      cfg: defaultConfig.copyWith(turnTimerEnabled: false),
    );
    final vm = c.read(gameProvider(config).notifier);
    final before = fingerprint(c.read(gameProvider(config)));
    for (int i = 0; i < 3; i++) {
      vm.setPaused(true);
      await tester.pump(const Duration(seconds: 5));
      vm.setPaused(false);
      await tester.pump(const Duration(seconds: 5));
    }
    final s = c.read(gameProvider(config));
    expect(s.turnLimit.isFinite, isFalse);
    expect(s.cfg.turnTimerEnabled, isFalse);
    expect(
      fingerprint(s),
      before,
      reason: 'человек не ходил — ничего не изменилось',
    );
    c.dispose();
  });

  testWidgets('на паузе не проходит ни одна игровая команда', (tester) async {
    final c = await makeContainer();
    const config = MatchConfig(mode: MatchMode.hotseat, seed: 13);
    final vm = c.read(gameProvider(config).notifier);
    // Немного сыграем, чтобы на доске были клетки (для бомбы/палочек).
    for (int i = 0; i < 4; i++) {
      playFirstLegal(c, config);
    }
    final handId = c.read(gameProvider(config)).currentPlayer.hand.first.id;
    vm.selectPiece(handId);
    vm.setPaused(true);
    final frozen = fingerprint(c.read(gameProvider(config)));

    final commands = <String, void Function()>{
      'selectPiece': () => vm.selectPiece(
        c.read(gameProvider(config)).currentPlayer.hand.last.id,
      ),
      'rotateSelected': vm.rotateSelected,
      'placeAt (все клетки)': () {
        for (int r = 0; r < boardSize; r++) {
          for (int col = 0; col < boardSize; col++) {
            vm.placeAt(r, col);
          }
        }
      },
      'powerSwapHand': vm.powerSwapHand,
      'powerHint': vm.powerHint,
      'powerAutoPlay': vm.powerAutoPlay,
      'powerClearRow': () => vm.powerClearRow(0),
      'powerClearCol': () => vm.powerClearCol(0),
      'powerBomb': () => vm.powerBomb(1, 1),
      'pilotPlayTurn': vm.pilotPlayTurn,
    };
    for (final e in commands.entries) {
      e.value();
      await tester.pump(const Duration(seconds: 4));
      expect(
        fingerprint(c.read(gameProvider(config))),
        frozen,
        reason: 'команда ${e.key} изменила партию на паузе',
      );
    }
    c.dispose();
  });

  testWidgets('на паузе бот не ходит; после снятия — ходит', (tester) async {
    final c = await makeContainer();
    final config = MatchConfig(
      mode: MatchMode.bot,
      seed: 14,
      cfg: defaultConfig.copyWith(turnTimerEnabled: false),
    );
    final vm = c.read(gameProvider(config).notifier);
    expect(playFirstLegal(c, config), isTrue);
    expect(c.read(gameProvider(config)).current, 1, reason: 'ход бота');

    vm.setPaused(true);
    final frozen = fingerprint(c.read(gameProvider(config)));
    await tester.pump(const Duration(seconds: 20));
    expect(fingerprint(c.read(gameProvider(config))), frozen);

    vm.setPaused(false);
    await tester.pump(const Duration(seconds: 2));
    expect(c.read(gameProvider(config)).current, 0, reason: 'бот отходил');
    c.dispose();
  });

  testWidgets('таймаут хода не срабатывает, пока партия на паузе', (
    tester,
  ) async {
    final c = await makeContainer();
    const config = MatchConfig(mode: MatchMode.hotseat, seed: 15);
    final vm = c.read(gameProvider(config).notifier);
    final limit = c.read(gameProvider(config)).turnLimit;
    // Почти до нуля, затем пауза дольше остатка.
    await tester.pump(Duration(milliseconds: ((limit - 0.5) * 1000).round()));
    expect(c.read(gameProvider(config)).current, 0);
    vm.setPaused(true);
    await tester.pump(const Duration(seconds: 60));
    final s = c.read(gameProvider(config));
    expect(s.current, 0, reason: 'force-place не случился на паузе');
    expect(encodeBoardEmpty(s), isTrue);
    c.dispose();
  });
}

/// Доска пуста (ни одной поставленной клетки).
bool encodeBoardEmpty(dynamic s) {
  for (final row in s.board as List) {
    for (final cell in row as List) {
      if ((cell as Cell).filled) return false;
    }
  }
  return true;
}
