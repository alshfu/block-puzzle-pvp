/// next_preview_test.dart — превью «дальше» совпадает с реальной выдачей.
///
/// За что отвечает файл:
///   Фиксирует починку расхождения превью и добора. Рука добирается через
///   `Bag.drawAvoiding(типы, оставшиеся в руке)`, а превью раньше показывало
///   верх очереди (`Bag.peek`) — на границах мешков игрок видел одну фигуру,
///   а получал другую. Теперь превью строится на `Bag.peekAvoiding`.
///
/// Тесты:
///   - `peekAvoiding` всегда равен последующему `drawAvoiding` (pure-ядро);
///   - в [GameNotifier] после выбора фигуры превью равно типу, который
///     реально пришёл в руку после хода (сквозь много ходов и сидов).
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Изолированный контейнер провайдеров с mock-prefs (нужен автосохранению).
Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('Bag.peekAvoiding равен следующему drawAvoiding', () {
    for (var seed = 1; seed <= 60; seed++) {
      final bag = Bag(seed);
      final hand = <PieceInstance>[];
      for (var i = 0; i < 3; i++) {
        hand.add(bag.drawAvoiding(hand.map((p) => p.type).toSet()));
      }
      for (var step = 0; step < 120; step++) {
        hand.removeAt((step * 7 + seed) % hand.length);
        final avoid = hand.map((p) => p.type).toSet();
        final predicted = bag.peekAvoiding(avoid);
        final drawn = bag.drawAvoiding(avoid);
        expect(drawn.type, predicted, reason: 'seed $seed, шаг $step');
        hand.add(drawn);
      }
    }
  });

  test('peekAvoiding не меняет очередь и счётчик', () {
    final bag = Bag(7);
    bag.draw();
    final queue = bag.queueSnapshot.toList();
    final counter = bag.counter;
    bag.peekAvoiding({queue.first});
    expect(bag.queueSnapshot, queue);
    expect(bag.counter, counter);
  });

  test('превью после выбора фигуры равно реально пришедшей фигуре', () async {
    var checked = 0;
    for (final seed in [3, 42, 777, 12345, 99999]) {
      final config = MatchConfig(mode: MatchMode.hotseat, seed: seed);
      final c = await _container();
      final vm = c.read(gameProvider(config).notifier);

      for (var turn = 0; turn < 40; turn++) {
        final before = c.read(gameProvider(config));
        if (before.gameOver) break;
        final player = before.current;
        final hand = before.players[player].hand;

        // Перебираем фигуры руки по кругу, пока какая-то не встанет.
        var placed = false;
        for (var k = 0; k < hand.length && !placed; k++) {
          final piece = hand[(turn + k) % hand.length];
          vm.selectPiece(piece.id);
          final preview = c.read(gameProvider(config)).nextPieces[player];
          for (var r = 0; r < 9 && !placed; r++) {
            for (var col = 0; col < 9 && !placed; col++) {
              vm.placeAt(r, col);
              final after = c.read(gameProvider(config));
              if (after.moveSeq == before.moveSeq) continue;
              placed = true;
              expect(
                after.players[player].hand.last.type,
                preview,
                reason: 'seed $seed, ход $turn',
              );
              checked++;
            }
          }
        }
        if (!placed) break;
      }
    }
    expect(checked, greaterThan(100));
  });
}
