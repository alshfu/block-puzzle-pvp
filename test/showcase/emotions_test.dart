/// emotions_test.dart — тесты эмоций маскотов Авто-шоу (pure-логика).
///
/// За что отвечает файл:
///   Проверяет редьюсер [reactToMove]: реакции на очистку, perfect и конец
///   партии, удержание яркой реакции на [reactionHoldMoves] ходов, спокойные
///   эмоции по счёту и «заскучали»; а также то, что для каждой пары
///   «маскот × эмоция» существует файл кадра ([emotionAsset]).
library;

import 'dart:io';

import 'package:block_duel/showcase/emotions.dart';
import 'package:flutter_test/flutter_test.dart';

/// Событие хода с типичными значениями.
MoveEvent _move(
  int mover, {
  int clears = 0,
  bool perfect = false,
  int combo = 0,
  List<int> scores = const [0, 0],
  bool gameOver = false,
  int? winner,
}) => MoveEvent(
  mover: mover,
  clears: clears,
  perfect: perfect,
  combo: combo,
  scores: scores,
  leadToWin: 500,
  gameOver: gameOver,
  winner: winner,
);

void main() {
  test('старт: оба думают', () {
    expect(MascotMoods.initial.emotions, [Emotion.think, Emotion.think]);
  });

  test('одна очистка: ходивший рад, соперник удивлён', () {
    final s = reactToMove(MascotMoods.initial, _move(0, clears: 1, combo: 1));
    expect(s.emotions, [Emotion.happy, Emotion.surprised]);
  });

  test('мульти-очистка: ходивший силён, соперник ругается', () {
    final s = reactToMove(MascotMoods.initial, _move(1, clears: 2, combo: 1));
    expect(s.emotions, [Emotion.swear, Emotion.strong]);
  });

  test('комбо из одиночных очисток: озорной против злого', () {
    final s = reactToMove(MascotMoods.initial, _move(0, clears: 1, combo: 2));
    expect(s.emotions, [Emotion.playful, Emotion.angry]);
  });

  test('perfect clear: влюблён против испуганного', () {
    final s = reactToMove(
      MascotMoods.initial,
      _move(1, clears: 3, perfect: true, combo: 1),
    );
    expect(s.emotions, [Emotion.scared, Emotion.love]);
  });

  test('яркая реакция держится reactionHoldMoves ходов, затем сменяется', () {
    var s = reactToMove(MascotMoods.initial, _move(0, clears: 1, combo: 1));
    for (int i = 0; i < reactionHoldMoves - 1; i++) {
      s = reactToMove(s, _move((i + 1) % 2));
      expect(
        s.emotions[0],
        Emotion.happy,
        reason: 'ход ${i + 1} после очистки',
      );
    }
    s = reactToMove(s, _move(reactionHoldMoves % 2));
    expect(s.emotions[0], isNot(Emotion.happy));
  });

  test('новая очистка перебивает удерживаемую реакцию', () {
    var s = reactToMove(MascotMoods.initial, _move(0, clears: 1, combo: 1));
    s = reactToMove(s, _move(1, clears: 2, combo: 1));
    expect(s.emotions, [Emotion.swear, Emotion.strong]);
  });

  test('сильно отстающий грустит', () {
    final s = reactToMove(
      MascotMoods.initial,
      _move(0, scores: const [10, 300]),
    );
    expect(s.emotions[0], Emotion.sad);
    expect(s.emotions[1], Emotion.think);
  });

  test('ходивший лидер без очистки — милый, соперник думает', () {
    final s = reactToMove(
      MascotMoods.initial,
      _move(0, scores: const [40, 10]),
    );
    expect(s.emotions, [Emotion.cute, Emotion.think]);
  });

  test('долго без очисток — оба засыпают, очистка будит', () {
    var s = MascotMoods.initial;
    for (int i = 0; i < boredAfterQuietMoves; i++) {
      s = reactToMove(s, _move(i % 2));
    }
    expect(s.emotions, [Emotion.sleepy, Emotion.sleepy]);
    s = reactToMove(s, _move(0, clears: 1, combo: 1));
    expect(s.emotions, [Emotion.happy, Emotion.surprised]);
    expect(s.quietMoves, 0);
  });

  test('конец партии: победитель ликует, проигравший плачет; ничья — шок', () {
    final held = reactToMove(
      MascotMoods.initial,
      _move(1, clears: 2, combo: 1),
    );
    final won = reactToMove(held, _move(0, gameOver: true, winner: 0));
    expect(won.emotions, [Emotion.love, Emotion.cry]);
    final draw = reactToMove(held, _move(0, gameOver: true));
    expect(draw.emotions, [Emotion.surprised, Emotion.surprised]);
  });

  group('крупный план', () {
    test('одиночная очистка крупного плана не даёт', () {
      final s = reactToMove(MascotMoods.initial, _move(0, clears: 1, combo: 1));
      expect(s.spotlight, isNull);
    });

    test('мульти-очистка: крупный план ходившего с его эмоцией', () {
      final s = reactToMove(MascotMoods.initial, _move(1, clears: 2, combo: 1));
      expect(s.spotlight!.player, 1);
      expect(s.spotlight!.emotion, Emotion.strong);
      expect(s.spotlight!.sticky, isFalse);
      expect(s.spotlight!.id, 1);
    });

    test('длинное комбо из одиночных очисток даёт крупный план', () {
      final s = reactToMove(
        MascotMoods.initial,
        _move(0, clears: 1, combo: spotlightComboFrom),
      );
      expect(s.spotlight!.emotion, Emotion.playful);
    });

    test('пауза между планами: вторая мульти-очистка подряд — без плана', () {
      var s = reactToMove(MascotMoods.initial, _move(0, clears: 2, combo: 1));
      s = reactToMove(s, _move(1, clears: 2, combo: 1));
      expect(s.spotlight!.id, 1, reason: 'план не сменился');
      for (int i = 0; i < spotlightCooldownMoves; i++) {
        s = reactToMove(s, _move(i % 2));
      }
      s = reactToMove(s, _move(1, clears: 2, combo: 1));
      expect(s.spotlight!.id, 2);
      expect(s.spotlight!.player, 1);
    });

    test('perfect clear пробивает паузу', () {
      var s = reactToMove(MascotMoods.initial, _move(0, clears: 2, combo: 1));
      s = reactToMove(s, _move(1, clears: 3, perfect: true, combo: 1));
      expect(s.spotlight!.id, 2);
      expect(s.spotlight!.emotion, Emotion.love);
    });

    test('победа: несгораемый план победителя; ничья — без нового плана', () {
      final won = reactToMove(
        MascotMoods.initial,
        _move(0, gameOver: true, winner: 1),
      );
      expect(won.spotlight!.player, 1);
      expect(won.spotlight!.sticky, isTrue);
      final draw = reactToMove(MascotMoods.initial, _move(0, gameOver: true));
      expect(draw.spotlight, isNull);
    });
  });

  test('для каждой эмоции каждого маскота есть файл кадра', () {
    for (final player in [0, 1]) {
      for (final emotion in Emotion.values) {
        final path = emotionAsset(player, emotion);
        expect(File(path).existsSync(), isTrue, reason: path);
      }
    }
  });
}
