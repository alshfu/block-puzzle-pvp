/// puzzle_campaign_test.dart — решатель, подсказка, кампания и прогресс «Силуэтов».
///
/// Проверяют:
///   • решатель [solvePuzzle]: находит точное покрытие, доказывает тупик,
///     уважает лимит узлов, детерминирован, укладывается в бюджет на всём паке
///     (и с пустого поля, и из случайных позиций, включая тупиковые);
///   • подсказку [puzzleHint] / `PuzzleNotifier.hint`: ход берётся из реального
///     решения ТЕКУЩЕЙ позиции (эталон → решатель), а в тупике — статус
///     `deadEnd` вместо «законного, но проигрышного» хода;
///   • `PuzzleDef.fromJson`: терпимость к `num` и валидацию (наложения, форма,
///     неизвестная фигура, нецелые числа);
///   • пак: 64+ уровней в главах, уникальные id и маски, каждый уровень
///     разрешим решателем, исходные 15 уровней на месте с прежними руками,
///     метрика сложности в среднем не убывает от главы к главе;
///   • разблокировку и прогресс (`computePuzzleProgress`, `PuzzleStore`).
library;

import 'package:block_duel/core/core.dart';
import 'package:block_duel/modes/puzzle/puzzle_core.dart';
import 'package:block_duel/modes/puzzle/puzzle_generator.dart';
import 'package:block_duel/modes/puzzle/puzzle_notifier.dart';
import 'package:block_duel/modes/puzzle/puzzle_pack.dart';
import 'package:block_duel/modes/puzzle/puzzle_pieces.dart';
import 'package:block_duel/modes/puzzle/puzzle_progress.dart';
import 'package:block_duel/modes/puzzle/puzzle_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

/// Прямоугольная маска [w]×[h].
Set<Coord> _rect(int w, int h) => {
  for (int r = 0; r < h; r++)
    for (int c = 0; c < w; c++) Coord(r, c),
};

/// Квадрат O с левым верхним углом `(r, c)`.
PuzzlePlacement _o(int r, int c) => PuzzlePlacement(
  shapeId: 'O',
  cells: [Coord(r, c), Coord(r, c + 1), Coord(r + 1, c), Coord(r + 1, c + 1)],
);

/// Уровень 4×2 из двух квадратов (эталон: O слева + O справа).
PuzzleDef _twoSquares() => PuzzleDef(
  id: 't-two-squares',
  name: 'T',
  category: PuzzleCategory.symbols,
  difficulty: PuzzleDifficulty.easy,
  width: 4,
  height: 2,
  solution: [_o(0, 0), _o(0, 2)],
);

/// Проверяет, что [placements] точно докрывают [mask] поверх [filled].
void _expectExactCover(
  Set<Coord> mask,
  Set<Coord> filled,
  List<PuzzlePlacement> placements,
) {
  final covered = {...filled};
  for (final p in placements) {
    expect(puzzleCellsMatchShape(p.shapeId, p.cells), isTrue);
    for (final cell in p.cells) {
      expect(mask.contains(cell), isTrue, reason: 'клетка $cell вне маски');
      expect(covered.add(cell), isTrue, reason: 'клетка $cell покрыта дважды');
    }
  }
  expect(covered.length, mask.length, reason: 'маска покрыта не целиком');
}

/// Все законные постановки руки [hand] на маске [mask] при занятых [filled].
List<PuzzlePlacement> _legalMoves(
  Set<Coord> mask,
  Set<Coord> filled,
  List<String> hand,
) {
  final out = <PuzzlePlacement>[];
  for (final shapeId in hand.toSet()) {
    for (final orient in puzzleOrientations(shapeId)) {
      for (final anchor in mask) {
        final cells = [
          for (final cell in orient)
            Coord(anchor.r + cell.r, anchor.c + cell.c),
        ];
        if (cells.every((c) => mask.contains(c) && !filled.contains(c))) {
          out.add(PuzzlePlacement(shapeId: shapeId, cells: cells));
        }
      }
    }
  }
  return out;
}

void main() {
  group('решатель', () {
    test('находит точное покрытие прямоугольника', () {
      final mask = _rect(4, 4);
      final r = solvePuzzle(mask: mask, hand: ['L', 'J', 'O', 'I']);
      expect(r.status, PuzzleSolveStatus.solved);
      _expectExactCover(mask, {}, r.placements);
      expect(r.placements.map((p) => p.shapeId).toSet(), {'L', 'J', 'O', 'I'});
    });

    test('учитывает уже занятые клетки и оставшуюся руку', () {
      final mask = _rect(4, 2);
      final filled = _o(0, 0).cells.toSet();
      final r = solvePuzzle(mask: mask, filled: filled, hand: ['O']);
      expect(r.status, PuzzleSolveStatus.solved);
      _expectExactCover(mask, filled, r.placements);
    });

    test('доказывает тупик: дырку нечем закрыть', () {
      // O посередине полосы 4×2 оставляет два столбца 1×2 — двумя O не закрыть.
      final r = solvePuzzle(
        mask: _rect(4, 2),
        filled: _o(0, 1).cells,
        hand: ['O'],
      );
      expect(r.status, PuzzleSolveStatus.unsolvable);
      expect(r.placements, isEmpty);
    });

    test('нехватка клеток в руке — сразу unsolvable', () {
      final r = solvePuzzle(mask: _rect(3, 3), hand: ['O']);
      expect(r.status, PuzzleSolveStatus.unsolvable);
      expect(r.nodes, 0);
    });

    test('лимит узлов даёт статус limit, а не ложный ответ', () {
      final def = puzzleById('ani-cat-sitting')!;
      final r = solvePuzzle(
        mask: def.mask,
        hand: def.handShapeIds,
        nodeLimit: 3,
      );
      expect(r.status, PuzzleSolveStatus.limit);
      expect(r.nodes, lessThanOrEqualTo(4));
    });

    test('детерминирован', () {
      final def = puzzleById('obj-android')!;
      String run() => solvePuzzle(
        mask: def.mask,
        hand: def.handShapeIds,
      ).placements.map((p) => '${p.shapeId}${p.cells}').join(';');
      expect(run(), run());
    });

    test('подсчёт решений: 4×2 двумя O — одно, L+J — несколько', () {
      expect(countPuzzleSolutions(mask: _rect(4, 2), hand: ['O', 'O']), 1);
      expect(
        countPuzzleSolutions(mask: _rect(4, 2), hand: ['L', 'J']),
        greaterThan(0),
      );
      expect(countPuzzleSolutions(mask: _rect(4, 2), hand: ['S', 'Z']), 0);
    });

    test('строгий генератор: точное покрытие без мини, детерминирован', () {
      final mask = _rect(5, 4);
      final pool = ['L', 'J', 'T', 'O', 'I', 'S', 'Z'];
      final a = tilePuzzleExact(mask, pool, 11, maxPerShape: {'O': 1, 'I': 1});
      final b = tilePuzzleExact(mask, pool, 11, maxPerShape: {'O': 1, 'I': 1});
      expect(a, isNotNull);
      _expectExactCover(mask, {}, a!);
      expect(a.where((p) => p.shapeId == 'O').length, lessThanOrEqualTo(1));
      expect(a.every((p) => p.shapeId != puzzleMini), isTrue);
      expect(
        a.map((p) => '${p.shapeId}${p.cells}').join(),
        b!.map((p) => '${p.shapeId}${p.cells}').join(),
      );
      // 5 клеток тетромино не замостить.
      expect(tilePuzzleExact(_rect(5, 1), pool, 1), isNull);
    });
  });

  group('решатель: бюджет на всём паке', () {
    test('каждый уровень решается с пустого поля далеко в пределах лимита', () {
      var worstNodes = 0;
      var worstId = '';
      final sw = Stopwatch()..start();
      for (final def in puzzlePack) {
        final r = solvePuzzle(mask: def.mask, hand: def.handShapeIds);
        expect(r.status, PuzzleSolveStatus.solved, reason: def.id);
        _expectExactCover(def.mask, {}, r.placements);
        if (r.nodes > worstNodes) {
          worstNodes = r.nodes;
          worstId = def.id;
        }
      }
      sw.stop();
      // ignore: avoid_print
      print(
        'solver: пак ${puzzlePack.length} ур. за ${sw.elapsedMilliseconds} мс, '
        'худший $worstId — $worstNodes узлов',
      );
      expect(worstNodes, lessThan(puzzleSolverNodeLimit ~/ 5));
    });

    test('из случайных позиций (включая тупики) ответ всегда определён', () {
      // Для каждого уровня: 1–5 случайных законных постановок, затем решатель.
      // Статус limit недопустим — подсказка по тапу обязана давать ответ.
      final rng = makeRng(20261211);
      var worstNodes = 0;
      var worstMicros = 0;
      var deadEnds = 0;
      var positions = 0;
      for (final def in puzzlePack) {
        for (int trial = 0; trial < 6; trial++) {
          final filled = <Coord>{};
          final hand = List.of(def.handShapeIds);
          final steps = 1 + (rng() * 5).floor();
          for (int s = 0; s < steps && hand.isNotEmpty; s++) {
            final moves = _legalMoves(def.mask, filled, hand);
            if (moves.isEmpty) break;
            final m = moves[(rng() * moves.length).floor() % moves.length];
            filled.addAll(m.cells);
            hand.remove(m.shapeId);
          }
          final sw = Stopwatch()..start();
          final r = solvePuzzle(mask: def.mask, filled: filled, hand: hand);
          sw.stop();
          positions++;
          expect(
            r.status,
            isNot(PuzzleSolveStatus.limit),
            reason: '${def.id}: лимит узлов (${r.nodes})',
          );
          if (r.status == PuzzleSolveStatus.solved) {
            _expectExactCover(def.mask, filled, r.placements);
          } else {
            deadEnds++;
          }
          if (r.nodes > worstNodes) worstNodes = r.nodes;
          if (sw.elapsedMicroseconds > worstMicros) {
            worstMicros = sw.elapsedMicroseconds;
          }
        }
      }
      // ignore: avoid_print
      print(
        'solver: $positions позиций, тупиков $deadEnds, худшая — '
        '$worstNodes узлов / $worstMicros мкс',
      );
      expect(deadEnds, greaterThan(0), reason: 'тупики должны встречаться');
    });
  });

  group('подсказка (ядро)', () {
    test('пока игрок идёт по эталону — следующая фигура эталона', () {
      final def = puzzleById('obj-chair')!;
      final h0 = puzzleHint(def, const []);
      expect(h0.status, PuzzleHintStatus.move);
      expect(h0.move!.cells, def.solution.first.cells);
      // Поставлена ВТОРАЯ фигура эталона — подсказка всё равно из эталона.
      final h1 = puzzleHint(def, [def.solution[1]]);
      expect(h1.move!.cells, def.solution.first.cells);
    });

    test('игрок свернул с эталона — ход из решения текущей позиции', () {
      // Эталон: O слева, O справа. Вместо этого уровень 4×2 с рукой L+J:
      // ставим фигуру НЕ как в эталоне, но решаемо (зеркальное замощение).
      final sol = solvePuzzle(mask: _rect(4, 2), hand: ['L', 'J']).placements;
      final def = PuzzleDef(
        id: 't-lj',
        name: 'T',
        category: PuzzleCategory.symbols,
        difficulty: PuzzleDifficulty.easy,
        width: 4,
        height: 2,
        solution: sol,
      );
      PuzzlePlacement mirror(PuzzlePlacement p) {
        final cells = [for (final c in p.cells) Coord(c.r, 3 - c.c)];
        return PuzzlePlacement(shapeId: puzzleShapeIdOf(cells)!, cells: cells);
      }

      final off = mirror(sol.first);
      expect(
        sol.any((p) => p.cells.toSet().containsAll(off.cells)),
        isFalse,
        reason: 'зеркальная постановка должна отличаться от эталона',
      );
      final h = puzzleHint(def, [off]);
      expect(h.status, PuzzleHintStatus.move);
      _expectExactCover(def.mask, off.cells.toSet(), [h.move!]);
    });

    test('тупик → deadEnd, а не законный-но-проигрышный ход', () {
      final def = _twoSquares();
      // O посередине: вторую O поставить негде вовсе.
      final h = puzzleHint(def, [_o(0, 1)]);
      expect(h.status, PuzzleHintStatus.deadEnd);
      expect(h.move, isNull);
    });

    test('тупик при наличии законных ходов (старая подсказка вела дальше)', () {
      // Полоса 6×2, рука O,O,O. O в столбцах 1–2 оставляет слева столбец 1×2
      // (мёртвый), но справа O ещё законно ставится — прежний hint() предлагал
      // именно такой ход.
      final def = PuzzleDef(
        id: 't-three-squares',
        name: 'T',
        category: PuzzleCategory.symbols,
        difficulty: PuzzleDifficulty.easy,
        width: 6,
        height: 2,
        solution: [_o(0, 0), _o(0, 2), _o(0, 4)],
      );
      final placed = [_o(0, 1)];
      expect(
        _legalMoves(def.mask, placed.first.cells.toSet(), ['O']),
        isNotEmpty,
        reason: 'законные ходы есть',
      );
      expect(puzzleHint(def, placed).status, PuzzleHintStatus.deadEnd);
    });

    test('решённый уровень → none; лимит → unknown', () {
      final def = _twoSquares();
      expect(puzzleHint(def, def.solution).status, PuzzleHintStatus.none);
      final big = puzzleById('obj-android')!;
      // Свернули с эталона (переставили первую фигуру нельзя — берём чужую
      // постановку из решения решателя, если она отличается) и дали 0 узлов.
      final alt = solvePuzzle(
        mask: big.mask,
        hand: big.handShapeIds,
      ).placements;
      final off = alt.firstWhere(
        (p) => !big.solution.any(
          (s) => s.shapeId == p.shapeId && s.cells.toSet().containsAll(p.cells),
        ),
        orElse: () => alt.first,
      );
      final consistent = big.solution.any(
        (s) =>
            s.shapeId == off.shapeId && s.cells.toSet().containsAll(off.cells),
      );
      if (!consistent) {
        expect(
          puzzleHint(big, [off], nodeLimit: 0).status,
          PuzzleHintStatus.unknown,
        );
      }
    });

    test('следуя подсказкам из любой решаемой позиции, уровень решается', () {
      final rng = makeRng(77);
      for (final id in [
        'obj-chair',
        'ani-dog',
        'obj-teapot',
        'ani-crab',
        'ani-bear',
      ]) {
        final def = puzzleById(id)!;
        for (int trial = 0; trial < 4; trial++) {
          final placed = <PuzzlePlacement>[];
          final filled = <Coord>{};
          final hand = List.of(def.handShapeIds);
          // Пара случайных ходов игрока.
          for (int s = 0; s < 2; s++) {
            final moves = _legalMoves(def.mask, filled, hand);
            final m = moves[(rng() * moves.length).floor() % moves.length];
            placed.add(m);
            filled.addAll(m.cells);
            hand.remove(m.shapeId);
          }
          var h = puzzleHint(def, placed);
          if (h.status == PuzzleHintStatus.deadEnd) {
            expect(
              solvePuzzle(mask: def.mask, filled: filled, hand: hand).status,
              PuzzleSolveStatus.unsolvable,
            );
            continue;
          }
          var guard = 0;
          while (h.status == PuzzleHintStatus.move) {
            final m = h.move!;
            expect(hand.remove(m.shapeId), isTrue, reason: '$id: фигуры нет');
            for (final cell in m.cells) {
              expect(def.mask.contains(cell), isTrue);
              expect(filled.add(cell), isTrue, reason: '$id: наложение');
            }
            placed.add(m);
            h = puzzleHint(def, placed);
            expect(++guard, lessThan(64));
          }
          expect(h.status, PuzzleHintStatus.none, reason: '$id: не дошли');
          expect(filled.length, def.mask.length);
        }
      }
    });
  });

  group('подсказка (ViewModel)', () {
    ProviderContainer container() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      return c;
    }

    test('hint кладёт ход в состояние и подсвечивает фигуру руки', () {
      final c = container();
      final vm = c.read(puzzleProvider.notifier);
      final def = puzzleById('obj-chair')!;
      vm.loadPuzzle(def);
      final cells = vm.hint();
      final st = c.read(puzzleProvider);
      expect(st.hintStatus, PuzzleHintStatus.move);
      expect(st.hintCells, cells);
      final hinted = st.hand.firstWhere(
        (p) => p.instanceId == st.hintInstanceId,
      );
      expect(puzzleCellsMatchShape(hinted.shapeId, st.hintCells), isTrue);
      // Выбор/поворот подсказку не сбрасывают, постановка — сбрасывает.
      vm.selectPiece(hinted.instanceId);
      vm.rotate();
      expect(c.read(puzzleProvider).hintStatus, PuzzleHintStatus.move);
      vm.clearHint();
      expect(c.read(puzzleProvider).hintStatus, PuzzleHintStatus.none);
    });

    test('в тупике hint возвращает null и статус deadEnd; undo лечит', () {
      final c = container();
      final vm = c.read(puzzleProvider.notifier);
      vm.loadPuzzle(_twoSquares());
      vm.selectPiece(c.read(puzzleProvider).hand.first.instanceId);
      vm.placeAt(0, 1); // O посередине — тупик
      expect(c.read(puzzleProvider).placed.length, 1);
      expect(vm.hint(), isNull);
      expect(c.read(puzzleProvider).hintStatus, PuzzleHintStatus.deadEnd);
      expect(c.read(puzzleProvider).hintCells, isEmpty);
      vm.undo();
      expect(c.read(puzzleProvider).hintStatus, PuzzleHintStatus.none);
      expect(vm.hint(), isNotNull);
      expect(c.read(puzzleProvider).hintStatus, PuzzleHintStatus.move);
    });

    test('проходя уровень только по подсказкам, решаем его', () {
      final c = container();
      final vm = c.read(puzzleProvider.notifier);
      final def = puzzleById('ani-rabbit')!;
      vm.loadPuzzle(def);
      for (int i = 0; i < def.pieceCount; i++) {
        final cells = vm.hint()!;
        final st = c.read(puzzleProvider);
        vm.selectPiece(st.hintInstanceId!);
        final shapeId = st.hand
            .firstWhere((p) => p.instanceId == st.hintInstanceId)
            .shapeId;
        final target = normalize(cells).toString();
        final os = puzzleOrientations(shapeId);
        for (int k = 0; os[k].toString() != target; k++) {
          vm.rotate();
        }
        final sorted = List.of(cells)..sort();
        final minC = cells.map((x) => x.c).reduce((a, b) => a < b ? a : b);
        vm.placeAt(sorted.first.r, minC);
        expect(c.read(puzzleProvider).placed.length, i + 1);
      }
      expect(c.read(puzzleProvider).solved, isTrue);
      expect(vm.hint(), isNull);
    });

    test('selectNext листает руку по кругу', () {
      final c = container();
      final vm = c.read(puzzleProvider.notifier);
      vm.loadPuzzle(puzzleById('obj-flag')!);
      final hand = c.read(puzzleProvider).hand;
      vm.selectNext();
      expect(c.read(puzzleProvider).selectedInstanceId, hand[0].instanceId);
      vm.selectNext();
      expect(c.read(puzzleProvider).selectedInstanceId, hand[1].instanceId);
      vm.selectNext();
      expect(c.read(puzzleProvider).selectedInstanceId, hand[0].instanceId);
    });
  });

  group('fromJson: терпимость и валидация', () {
    Map<String, dynamic> json({Object? w = 4, Object? h = 2, List? solution}) =>
        {
          'id': 'j',
          'name': 'J',
          'category': 'symbols',
          'difficulty': 'easy',
          'w': w,
          'h': h,
          'solution':
              solution ??
              [
                {
                  's': 'O',
                  'c': [
                    [0, 0],
                    [0, 1],
                    [1, 0],
                    [1, 1],
                  ],
                },
                {
                  's': 'O',
                  'c': [
                    [0, 2],
                    [0, 3],
                    [1, 2],
                    [1, 3],
                  ],
                },
              ],
        };

    test('числа как double (3.0) принимаются', () {
      final def = PuzzleDef.fromJson(
        json(
          w: 4.0,
          h: 2.0,
          solution: [
            {
              's': 'I',
              'c': [
                [0.0, 0.0],
                [0.0, 1.0],
                [0.0, 2.0],
                [0.0, 3.0],
              ],
            },
          ],
        ),
      );
      expect(def.width, 4);
      expect(def.height, 2);
      expect(def.mask.length, 4);
    });

    test('нецелые и нечисловые значения → FormatException', () {
      expect(() => PuzzleDef.fromJson(json(w: 4.5)), throwsFormatException);
      expect(() => PuzzleDef.fromJson(json(w: '4')), throwsFormatException);
      expect(() => PuzzleDef.fromJson(json(h: null)), throwsFormatException);
      expect(
        () => PuzzleDef.fromJson(json(w: double.infinity)),
        throwsFormatException,
      );
    });

    test('наложение фигур → FormatException', () {
      final bad = json(
        solution: [
          {
            's': 'O',
            'c': [
              [0, 0],
              [0, 1],
              [1, 0],
              [1, 1],
            ],
          },
          {
            's': 'O',
            'c': [
              [0, 1],
              [0, 2],
              [1, 1],
              [1, 2],
            ],
          },
        ],
      );
      expect(() => PuzzleDef.fromJson(bad), throwsFormatException);
    });

    test('клетки не образуют заявленную фигуру / неизвестная фигура', () {
      final wrongShape = json(
        solution: [
          {
            's': 'O',
            'c': [
              [0, 0],
              [0, 1],
              [0, 2],
              [0, 3],
            ],
          },
        ],
      );
      expect(() => PuzzleDef.fromJson(wrongShape), throwsFormatException);
      final unknown = json(
        solution: [
          {
            's': 'HEXA',
            'c': [
              [0, 0],
            ],
          },
        ],
      );
      expect(() => PuzzleDef.fromJson(unknown), throwsFormatException);
    });

    test('кривая структура → FormatException, а не TypeError', () {
      expect(
        () => PuzzleDef.fromJson(json(solution: ['x'])),
        throwsFormatException,
      );
      expect(
        () => PuzzleDef.fromJson(
          json(
            solution: [
              {
                's': 'O',
                'c': [
                  [0],
                ],
              },
            ],
          ),
        ),
        throwsFormatException,
      );
      expect(
        () => PuzzleDef.fromJson({...json(), 'solution': 'nope'}),
        throwsFormatException,
      );
      expect(
        () => PuzzleDef.fromJson({...json(), 'id': 5}),
        throwsFormatException,
      );
      expect(
        () => PuzzleDef.fromJson(json(solution: [])),
        throwsFormatException,
      );
      expect(() => PuzzleDef.fromJson(json(w: 1000)), throwsFormatException);
    });

    test('каждый уровень пака переживает JSON round-trip с валидацией', () {
      for (final def in puzzlePack) {
        final back = PuzzleDef.fromJson(def.toJson());
        expect(back.mask, def.mask, reason: def.id);
        expect(back.handShapeIds, def.handShapeIds, reason: def.id);
      }
    });

    test('маска уровня кешируется (один и тот же объект)', () {
      final def = puzzlePack.first;
      expect(identical(def.mask, def.mask), isTrue);
      expect(() => def.mask.add(const Coord(9, 9)), throwsUnsupportedError);
    });
  });

  group('кампания', () {
    /// Исходные 15 уровней: id → рука на момент появления глав. Сохранённые
    /// рекорды привязаны к id, а бюджет/счёт — к руке и сложности, поэтому всё
    /// это обязано оставаться неизменным.
    const legacy = <String, (PuzzleDifficulty, int)>{
      'sym-cross': (PuzzleDifficulty.easy, 5),
      'sym-diamond': (PuzzleDifficulty.easy, 9),
      'sym-arrow': (PuzzleDifficulty.medium, 8),
      'sym-heart': (PuzzleDifficulty.medium, 13),
      'sym-star': (PuzzleDifficulty.hard, 7),
      'sym-letter-a': (PuzzleDifficulty.expert, 6),
      'obj-cup': (PuzzleDifficulty.easy, 9),
      'obj-house': (PuzzleDifficulty.medium, 13),
      'obj-tree': (PuzzleDifficulty.medium, 11),
      'obj-boat': (PuzzleDifficulty.hard, 7),
      'obj-rocket': (PuzzleDifficulty.hard, 9),
      'obj-key': (PuzzleDifficulty.expert, 8),
      'ani-fish': (PuzzleDifficulty.easy, 8),
      'ani-cat': (PuzzleDifficulty.medium, 11),
      'ani-bird': (PuzzleDifficulty.hard, 10),
    };

    test('не меньше 64 уровней, главы по 8, плоский пак = главы', () {
      expect(puzzlePack.length, greaterThanOrEqualTo(64));
      expect(puzzleChapters.length, 8);
      for (final ch in puzzleChapters) {
        expect(ch.levels.length, 8, reason: ch.id);
        expect(ch.title, isNotEmpty);
      }
      expect(puzzleChapters.map((c) => c.id).toSet().length, 8);
      expect(puzzlePack, [for (final ch in puzzleChapters) ...ch.levels]);
    });

    test('id уникальны, маски уникальны, имена непустые', () {
      final ids = <String>{};
      final masks = <String, String>{};
      for (final def in puzzlePack) {
        expect(ids.add(def.id), isTrue, reason: 'дубль id ${def.id}');
        expect(def.name.trim(), isNotEmpty);
        // Маска с точностью до сдвига.
        final key = normalize(def.mask.toList()).toString();
        expect(
          masks.containsKey(key),
          isFalse,
          reason: '${def.id} повторяет маску ${masks[key]}',
        );
        masks[key] = def.id;
      }
    });

    test('каждый уровень: эталон корректен и уровень решается решателем', () {
      for (final def in puzzlePack) {
        // Эталон — точное покрытие маски настоящими фигурами внутри сетки.
        _expectExactCover(def.mask, {}, def.solution);
        for (final cell in def.mask) {
          expect(
            cell.r >= 0 &&
                cell.r < def.height &&
                cell.c >= 0 &&
                cell.c < def.width,
            isTrue,
            reason: '${def.id}: клетка вне сетки',
          );
        }
        // Независимо от эталона: решатель собирает силуэт из руки.
        final r = solvePuzzle(mask: def.mask, hand: def.handShapeIds);
        expect(r.status, PuzzleSolveStatus.solved, reason: def.id);
        expect(r.placements.length, def.pieceCount, reason: def.id);
      }
    });

    test('силуэты кампании связные (один кусок)', () {
      for (final def in puzzlePack) {
        // Исходный «Ключ» нарисован с диагональным касанием — его не трогаем
        // (маска и рука завязаны на сохранённые рекорды).
        if (legacy.containsKey(def.id)) continue;
        final seen = <Coord>{def.mask.first};
        final queue = [def.mask.first];
        while (queue.isNotEmpty) {
          final cur = queue.removeLast();
          for (final d in const [
            Coord(-1, 0),
            Coord(1, 0),
            Coord(0, -1),
            Coord(0, 1),
          ]) {
            final next = Coord(cur.r + d.r, cur.c + d.c);
            if (def.mask.contains(next) && seen.add(next)) queue.add(next);
          }
        }
        expect(seen.length, def.mask.length, reason: '${def.id}: разорван');
      }
    });

    test('исходные 15 уровней на месте: те же id, сложность и рука', () {
      for (final e in legacy.entries) {
        final def = puzzleById(e.key);
        expect(def, isNotNull, reason: 'пропал уровень ${e.key}');
        expect(def!.difficulty, e.value.$1, reason: e.key);
        expect(def.pieceCount, e.value.$2, reason: e.key);
      }
      // Рука исходного уровня по-прежнему строится генератором по seed —
      // точечная проверка состава (бюджет ходов и счёт зависят от него).
      expect(puzzleById('sym-cross')!.handShapeIds, [
        puzzlePentI,
        puzzleMini,
        puzzleMini,
        puzzleMini,
        puzzleMini,
      ]);
      expect(puzzleById('sym-star')!.handShapeIds, [
        'S',
        'L',
        'Z',
        'L',
        'J',
        'S',
        puzzleTrominoL,
      ]);
      expect(puzzleMoveBudget(puzzleById('ani-cat')!), 15);
    });

    test('кривая сложности: средняя метрика главы не убывает', () {
      final averages = [
        for (final ch in puzzleChapters)
          ch.levels.map(puzzleDifficultyMetric).reduce((a, b) => a + b) /
              ch.levels.length,
      ];
      // ignore: avoid_print
      print('метрика по главам: ${averages.map((a) => a.toStringAsFixed(1))}');
      for (int i = 1; i < averages.length; i++) {
        expect(
          averages[i],
          greaterThan(averages[i - 1]),
          reason: 'глава ${i + 1} легче главы $i',
        );
      }
      // И по простым осям: среднее число клеток и фигур тоже растёт.
      double avg(PuzzleChapter ch, int Function(PuzzleDef) f) =>
          ch.levels.map(f).reduce((a, b) => a + b) / ch.levels.length;
      for (int i = 1; i < puzzleChapters.length; i++) {
        expect(
          avg(puzzleChapters[i], (d) => d.mask.length),
          greaterThan(avg(puzzleChapters[i - 1], (d) => d.mask.length)),
          reason: 'клетки: глава ${i + 1}',
        );
      }
      // Первая глава — маленькая и прощающая, последняя — большая.
      expect(averages.first, lessThan(25));
      expect(averages.last, greaterThan(90));
      expect(puzzlePack.first.pieceCount, lessThanOrEqualTo(3));
    });

    test('новые фигуры вводятся постепенно (уровни кампании)', () {
      // Исходные уровни исторические — проверяем только новые.
      bool isNew(PuzzleDef d) => !legacy.containsKey(d.id);
      Set<String> shapes(int chapter) => {
        for (final d in puzzleChapters[chapter].levels.where(isNew))
          ...d.handShapeIds,
      };
      const tetromino = {'I', 'O', 'T', 'S', 'Z', 'J', 'L'};
      expect(shapes(0).difference(tetromino), isEmpty);
      expect(shapes(1).difference(tetromino), isEmpty);
      const pentomino = {
        puzzlePentI,
        puzzlePentL,
        puzzlePentP,
        puzzlePentT,
        puzzlePlus,
        puzzleStep,
      };
      expect(shapes(2).intersection(pentomino), isEmpty);
      expect(shapes(3).intersection({puzzlePlus, puzzleStep}), isEmpty);
      expect(shapes(4).intersection({puzzlePlus, puzzleStep}), isEmpty);
      // К финалу в ходу весь набор, кроме мини.
      final late = {...shapes(5), ...shapes(6), ...shapes(7)};
      expect(late.containsAll(pentomino), isTrue);
      expect(late.contains(puzzleMini), isFalse);
    });

    test('звёзды: 3 — без лишних ходов, 1 — на пределе бюджета, 0 — нет', () {
      final def = puzzleById('obj-chair')!; // easy: люфт 6
      expect(puzzleStars(def, 0), 0);
      expect(puzzleStars(def, puzzleScore(def, def.pieceCount)), 3);
      expect(puzzleStars(def, puzzleScore(def, def.pieceCount + 3)), 2);
      expect(puzzleStars(def, puzzleScore(def, def.pieceCount + 4)), 1);
      expect(puzzleStars(def, puzzleScore(def, def.pieceCount + 40)), 1);
    });
  });

  group('разблокировка и прогресс', () {
    PuzzleCampaignProgress progress(Set<String> solved) =>
        computePuzzleProgress(
          chapters: puzzleChapters,
          solvedIds: solved,
          bestScoreOf: (id) => solved.contains(id) ? 100 : 0,
          bestTimeOf: (id) => 0,
        );

    List<String> ids(int chapter, int count) => [
      for (final d in puzzleChapters[chapter].levels.take(count)) d.id,
    ];

    test('новый игрок: открыта первая глава и первые два уровня', () {
      final p = progress({});
      expect(p.totalCount, puzzlePack.length);
      expect(p.solvedCount, 0);
      expect(p.chapters.first.unlocked, isTrue);
      expect(p.chapters.first.levels.map((l) => l.unlocked).toList(), [
        true,
        true,
        false,
        false,
        false,
        false,
        false,
        false,
      ]);
      for (final ch in p.chapters.skip(1)) {
        expect(ch.unlocked, isFalse);
        expect(ch.levels.every((l) => !l.unlocked), isTrue);
      }
      expect(p.chapters[1].solvesToUnlock, puzzleChapterUnlockSolved);
    });

    test('решил уровень — открылся следующий нерешённый', () {
      final p = progress(ids(0, 1).toSet());
      expect(p.chapters.first.levels.map((l) => l.unlocked).toList(), [
        true,
        true,
        true,
        false,
        false,
        false,
        false,
        false,
      ]);
      expect(p.chapters.first.solvedCount, 1);
    });

    test('глава открывается после 6 решённых в предыдущей', () {
      expect(progress(ids(0, 5).toSet()).chapters[1].unlocked, isFalse);
      expect(progress(ids(0, 5).toSet()).chapters[1].solvesToUnlock, 1);
      final p = progress(ids(0, 6).toSet());
      expect(p.chapters[1].unlocked, isTrue);
      expect(p.chapters[1].solvesToUnlock, 0);
      expect(p.chapters[1].levels.where((l) => l.unlocked).length, 2);
      expect(p.chapters[2].unlocked, isFalse);
    });

    test('старые рекорды: решённый уровень доступен даже в закрытой главе', () {
      // Игрок до появления глав прошёл «Сердце» (теперь глава 5).
      final p = progress({'sym-heart'});
      final heart = p.level('sym-heart')!;
      expect(heart.solved, isTrue);
      expect(heart.unlocked, isTrue);
      expect(heart.stars, greaterThanOrEqualTo(1));
      expect(p.chapters[4].unlocked, isFalse);
      expect(p.chapters[4].levels.where((l) => l.unlocked).length, 1);
      // Закрытая глава не открывает следующую.
      final six = {for (final d in puzzleChapters[4].levels.take(6)) d.id};
      expect(progress(six).chapters[5].unlocked, isFalse);
    });

    test('nextPlayable: ближайший доступный нерешённый, в конце — null', () {
      final p0 = progress({});
      expect(p0.nextPlayable(puzzlePack[0].id), puzzlePack[1]);
      // Решены первые два: после 1-го следующий нерешённый — 3-й.
      final p1 = progress(ids(0, 2).toSet());
      expect(p1.nextPlayable(puzzlePack[0].id), puzzlePack[2]);
      // Всё пройдено: после последнего идти некуда, после первого — второй.
      final all = progress({for (final d in puzzlePack) d.id});
      expect(all.nextPlayable(puzzlePack.last.id), isNull);
      expect(all.nextPlayable(puzzlePack.first.id), puzzlePack[1]);
      expect(all.solvedCount, all.totalCount);
      expect(all.fraction, 1.0);
      // Глава 2 закрыта: с последнего открытого уровня главы 1 идти некуда.
      final p2 = progress({puzzlePack[0].id});
      expect(p2.nextPlayable(puzzlePack[2].id), isNull);
    });

    test(
      'PuzzleStore.progress читает сохранённые рекорды по прежним ключам',
      () async {
        final def = puzzleById('ani-cat')!;
        final best = puzzleScore(def, def.pieceCount);
        final c = await makeContainer({
          'bd_puzzle_solved': ['ani-cat'],
          'bd_puzzle_score_ani-cat': best,
          'bd_puzzle_time_ani-cat': 42,
        });
        addTearDown(c.dispose);
        final store = c.read(puzzleStoreProvider);
        final level = store.progress().level('ani-cat')!;
        expect(level.solved, isTrue);
        expect(level.bestScore, best);
        expect(level.bestTimeSeconds, 42);
        expect(level.stars, 3);
        expect(store.progress().solvedCount, 1);
        // Новое прохождение двигает прогресс.
        final first = puzzlePack.first;
        expect(store.recordSolved(first.id, puzzleScore(first, 9), 10), isTrue);
        final p = store.progress();
        expect(p.solvedCount, 2);
        expect(p.stars, 3 + p.level(first.id)!.stars);
      },
    );
  });
}
