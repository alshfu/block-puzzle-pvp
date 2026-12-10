/// bot.dart — ИИ-бот трёх уровней (порт из `legacy-ts/core/index.ts`).
///
/// За что отвечает файл:
///   Выбор хода ботом ([chooseBotMove]).
///   - Easy играет почти случайно (иногда хватает очевидную очистку).
///   - Medium — жадная взвешенная эвристика поверх симуляции каждого хода.
///   - Hard — поиск с просмотром вперёд: все ходы оцениваются настоящей
///     формулой очков с текущим комбо, лучшие раскрываются на ответ соперника
///     (его рука открыта) и на собственный следующий ход. Поиск идёт на
///     битовой доске (9 чисел по 9 бит) — это быстро и целочисленно.
///   Веса [botWeights] откалиброваны bot-vs-bot прогонами (`tools/bot-sim.ts`);
///   менять их без рекалибровки нельзя. Логика, порядок перебора и порядок
///   арифметических операций совпадают с TS, иначе разойдётся выбор хода —
///   паритет Hard охраняет `test/golden/bot_hard_moves.json`.
///
/// Ключевые сущности:
///   [BotWeights] / [botWeights] — веса оценки по уровням.
///   [BotContext] — открытая информация партии для Hard (комбо, счёт, рука
///     соперника).
///   [chooseBotMove] — точка входа.
///   [boardToBits], [nearLinesBits], [threatBits], [holesBits] — битовые
///     двойники эвристик из `moves.dart` (те же значения).
///
/// Соответствие TS:
///   BotWeights / BotContext / BOT_WEIGHTS / chooseBotMove / chooseHardMove и
///   битовые помощники → этот файл. Эвристики на обычной доске
///   (nearLines/countHoles/opponentThreatGain/simulate) — в `moves.dart`.
library;

import 'board.dart';
import 'moves.dart';
import 'pieces.dart';
import 'rng.dart';
import 'scoring.dart';
import 'types.dart';

/// Веса оценочной функции бота. TS: `BotWeights`.
class BotWeights {
  /// Вес очков, заработанных ходом.
  final double gain;

  /// Вес «заготовок» (почти-готовых линий).
  final double nearLines;

  /// Штраф за «дырки».
  final double holes;

  /// Штраф за подарок сопернику простой очистки (Hard).
  final double oppThreat;

  /// Микрошум для разнообразия.
  final double noise;

  /// Вероятность для Easy схватить очевидную очистку.
  final double easyClearProb;

  /// Только Hard: сколько лучших по оценке одного хода кандидатов раскрывать
  /// вглубь.
  final int searchWidth;

  /// Только Hard: штраф за очки лучшего ответа соперника.
  final double oppReply;

  /// Только Hard: вес очков нашего лучшего следующего хода оставшейся рукой.
  final double followUp;

  /// Только Hard: бонус/штраф за ход, после которого соперник в тупике
  /// (партия кончается, победитель — по счёту).
  final double deadlock;

  /// Создаёт набор весов.
  const BotWeights({
    required this.gain,
    required this.nearLines,
    required this.holes,
    required this.oppThreat,
    required this.noise,
    required this.easyClearProb,
    this.searchWidth = 1,
    this.oppReply = 0,
    this.followUp = 0,
    this.deadlock = 0,
  });
}

/// Что бот знает о партии помимо доски и своей руки. Всё это — открытая
/// информация (руки, комбо и счёт обоих игроков видны на экране). Использует
/// только Hard; без контекста Hard считает комбо нулевыми, а ответ соперника
/// не просчитывает. TS: `BotContext`.
class BotContext {
  /// Текущее комбо бота.
  final int combo;

  /// Счёт бота.
  final int score;

  /// Рука соперника.
  final List<PieceInstance> oppHand;

  /// Текущее комбо соперника.
  final int oppCombo;

  /// Счёт соперника.
  final int oppScore;

  /// Создаёт контекст партии.
  const BotContext({
    this.combo = 0,
    this.score = 0,
    this.oppHand = const [],
    this.oppCombo = 0,
    this.oppScore = 0,
  });
}

/// Веса по уровням. Значения 1:1 с TS `BOT_WEIGHTS` (откалиброваны на 1000
/// партий на пару, очки по полной формуле [scoreMoveDetailed]). Easy/Medium не
/// менялись. Все веса Hard — двоично-рациональные (кратны 1/4): арифметика
/// оценки точная, поэтому Dart и TS дают один и тот же ход.
const Map<BotLevel, BotWeights> botWeights = {
  BotLevel.easy: BotWeights(
    gain: 6,
    nearLines: 0.0,
    holes: 0.0,
    oppThreat: 0.0,
    noise: 0,
    easyClearProb: 0.30,
  ),
  BotLevel.medium: BotWeights(
    gain: 10,
    nearLines: 1.0,
    holes: 4.0,
    oppThreat: 0.0,
    noise: 0.01,
    easyClearProb: 0,
  ),
  BotLevel.hard: BotWeights(
    gain: 16,
    nearLines: 1.75,
    holes: 6.0,
    oppThreat: 1.25,
    noise: 0,
    easyClearProb: 0,
    searchWidth: 24,
    oppReply: 16,
    followUp: 8,
    deadlock: 100000,
  ),
};

/// Выбирает ход бота заданного [level]. Возвращает `null`, если ходов нет.
///
/// Easy: с вероятностью `easyClearProb` берёт случайную очищающую постановку,
/// иначе — любую случайную. Medium: максимизирует взвешенную сумму одного хода
/// (очки + заготовки − дырки + шум); при равенстве побеждает первый по порядку
/// перебора (строгое `>`). Hard: поиск с просмотром вперёд, см.
/// [_chooseHardMove]; [rng] ему не нужен, а [context] передаёт открытую
/// информацию партии (комбо, счёт, рука соперника).
/// [weightsOverride] позволяет подменить веса (для калибровки). TS:
/// `chooseBotMove`.
CandidateMove? chooseBotMove(
  Board board,
  List<PieceInstance> hand,
  BotLevel level,
  RuleConfig cfg,
  RandomSource rng, {
  BotWeights? weightsOverride,
  BotContext? context,
}) {
  final w = weightsOverride ?? botWeights[level]!;
  if (level == BotLevel.hard) {
    return _chooseHardMove(board, hand, cfg, w, context ?? const BotContext());
  }

  final moves = enumerateMoves(board, hand, cfg);
  if (moves.isEmpty) return null;

  if (level == BotLevel.easy) {
    if (rng() < w.easyClearProb) {
      final scoring = moves
          .where((m) => simulate(board, m, 1).clears.count > 0)
          .toList();
      if (scoring.isNotEmpty) {
        return scoring[(rng() * scoring.length).floor()];
      }
    }
    return moves[(rng() * moves.length).floor()];
  }

  CandidateMove? best;
  var bestScore = double.negativeInfinity;
  for (final m in moves) {
    final sim = simulate(board, m, 1);
    final gain = scoreForMove(sim.clears.count, 0, sim.perfect, cfg);
    var s =
        w.gain * gain +
        w.nearLines * nearLines(sim.board) -
        w.holes * countHoles(sim.board);
    if (w.oppThreat > 0) {
      s -= w.oppThreat * opponentThreatGain(sim.board);
    }
    if (w.noise > 0) s += (rng() - 0.5) * w.noise;
    if (s > bestScore) {
      bestScore = s;
      best = m;
    }
  }
  return best;
}

// ── Hard: поиск с просмотром вперёд на битовой доске ────────────────────────
//
// Доска для поиска — 9 чисел по 9 бит (бит c строки r = клетка занята). Все
// операции целочисленные и помещаются в 32 бита, поэтому одинаковы в Dart VM,
// dart2js и TS. Порядок перебора ходов совпадает с enumerateMoves (фигура →
// ориентация → строка → столбец): от него зависит выбор при равных оценках.

/// Маска полной строки (9 бит).
const int _fullRow = 511;

/// Число единичных бит для каждого 9-битного числа.
final List<int> _pop9 = [
  for (int i = 0; i < 512; i++)
    [
      for (int b = 0; b < boardSize; b++) (i >> b) & 1,
    ].fold<int>(0, (a, x) => a + x),
];

/// Доска → битовые строки. TS: `boardToBits`.
List<int> boardToBits(Board board) {
  final rows = <int>[];
  for (int r = 0; r < boardSize; r++) {
    var m = 0;
    for (int c = 0; c < boardSize; c++) {
      if (board[r][c].filled) m |= 1 << c;
    }
    rows.add(m);
  }
  return rows;
}

/// Ориентация фигуры в битовом виде. TS: `BitShape`.
class _BitShape {
  /// Фигура руки, которой принадлежит ориентация.
  final PieceInstance piece;

  /// Клетки ориентации (как в [CandidateMove.cells]).
  final List<Coord> cells;

  /// Маска каждой строки фигуры (бит dc).
  final List<int> masks;

  /// Высота.
  final int h;

  /// Ширина.
  final int w;

  const _BitShape(this.piece, this.cells, this.masks, this.h, this.w);
}

/// Все ориентации руки в порядке [enumerateMoves]. TS: `handShapes`.
List<_BitShape> _handShapes(List<PieceInstance> hand, RuleConfig cfg) {
  final out = <_BitShape>[];
  for (final piece in hand) {
    for (final cells in orientations(
      piece.type,
      cfg.rotationEnabled,
      cfg.flipEnabled,
    )) {
      var maxR = 0;
      var maxC = 0;
      for (final cell in cells) {
        if (cell.r > maxR) maxR = cell.r;
        if (cell.c > maxC) maxC = cell.c;
      }
      final masks = List<int>.filled(maxR + 1, 0);
      for (final cell in cells) {
        masks[cell.r] |= 1 << cell.c;
      }
      out.add(_BitShape(piece, cells, masks, maxR + 1, maxC + 1));
    }
  }
  return out;
}

/// Встаёт ли фигура якорем в `(r, c)`. Границы проверяет вызывающий.
bool _fitsBits(List<int> rows, List<int> masks, int r, int c) {
  for (int i = 0; i < masks.length; i++) {
    if ((rows[r + i] & (masks[i] << c)) != 0) return false;
  }
  return true;
}

/// Ставит фигуру и применяет очистки; результат пишет в [out] (9 чисел).
/// Возвращает упакованный итог: строки | столбцы << 4 | боксы << 8 |
/// perfect << 12. Ноль — очисток не было. TS: `simBits`.
int _simBits(List<int> rows, List<int> masks, int r, int c, List<int> out) {
  for (int i = 0; i < boardSize; i++) {
    out[i] = rows[i];
  }
  for (int i = 0; i < masks.length; i++) {
    out[r + i] |= masks[i] << c;
  }

  var rowFull = 0;
  var nRows = 0;
  var colFull = _fullRow;
  for (int i = 0; i < boardSize; i++) {
    final v = out[i];
    if (v == _fullRow) {
      rowFull |= 1 << i;
      nRows++;
    }
    colFull &= v;
  }
  var boxFull = 0;
  var nBoxes = 0;
  for (int k = 0; k < 3; k++) {
    final a = out[k * 3] & out[k * 3 + 1] & out[k * 3 + 2];
    if (a == 0) continue;
    for (int j = 0; j < 3; j++) {
      if (((a >> (j * 3)) & 7) == 7) {
        boxFull |= 1 << (k * 3 + j);
        nBoxes++;
      }
    }
  }
  final nCols = _pop9[colFull];
  if (nRows + nCols + nBoxes == 0) return 0;

  final keep = _fullRow ^ colFull;
  for (int i = 0; i < boardSize; i++) {
    out[i] = ((rowFull >> i) & 1) == 1 ? 0 : out[i] & keep;
  }
  for (int b = 0; b < boardSize; b++) {
    if (((boxFull >> b) & 1) == 0) continue;
    final br = (b ~/ 3) * 3;
    final boxKeep = _fullRow ^ (7 << ((b % 3) * 3));
    for (int i = 0; i < 3; i++) {
      out[br + i] &= boxKeep;
    }
  }
  var any = 0;
  for (int i = 0; i < boardSize; i++) {
    any |= out[i];
  }
  return nRows | (nCols << 4) | (nBoxes << 8) | (any == 0 ? 1 << 12 : 0);
}

/// Очки за ход по настоящей формуле игры ([scoreMoveDetailed]): типы линий,
/// multi-clear, текущее комбо, placement-бонус, perfect. Speed-бонус не
/// учитывается (он от таймера, а не от позиции). [packed] — итог [_simBits].
/// TS: `hardGain`.
int _hardGain(int packed, PieceType type, int combo, RuleConfig cfg) {
  if (packed == 0) return cfg.placementBonus[type] ?? 0;
  return scoreMoveDetailed(
    ScoreInput(
      rows: packed & 15,
      cols: (packed >> 4) & 15,
      boxes: (packed >> 8) & 15,
      pieceType: type,
      combo: combo,
      perfect: ((packed >> 12) & 1) == 1,
      cfg: cfg,
    ),
  ).total;
}

/// Сколько пустых клеток в линии [k]: 0..8 строки, 9..17 столбцы, 18..26
/// боксы. TS: `missingInLine`.
int _missingInLine(List<int> rows, int k) {
  if (k < boardSize) return boardSize - _pop9[rows[k]];
  if (k < 2 * boardSize) {
    final c = k - boardSize;
    var filled = 0;
    for (int r = 0; r < boardSize; r++) {
      filled += (rows[r] >> c) & 1;
    }
    return boardSize - filled;
  }
  final b = k - 2 * boardSize;
  final br = (b ~/ 3) * 3;
  final bc = (b % 3) * 3;
  var filled = 0;
  for (int i = 0; i < 3; i++) {
    filled += _pop9[(rows[br + i] >> bc) & 7];
  }
  return boardSize - filled;
}

/// [nearLines] на битовой доске (то же значение). TS: `nearLinesBits`.
int nearLinesBits(List<int> rows) {
  var score = 0;
  for (int k = 0; k < 3 * boardSize; k++) {
    final missing = _missingInLine(rows, k);
    if (missing == 1) {
      score += 3;
    } else if (missing == 2) {
      score += 1;
    }
  }
  return score;
}

/// [opponentThreatGain] на битовой доске (то же значение). TS: `threatBits`.
int threatBits(List<int> rows) {
  var n = 0;
  for (int k = 0; k < 3 * boardSize; k++) {
    if (_missingInLine(rows, k) == 1) n++;
  }
  return n;
}

/// [countHoles] на битовой доске (то же значение). TS: `holesBits`.
int holesBits(List<int> rows) {
  var holes = 0;
  for (int r = 0; r < boardSize; r++) {
    final v = rows[r];
    final up = r == 0 ? _fullRow : rows[r - 1];
    final down = r == boardSize - 1 ? _fullRow : rows[r + 1];
    final left = ((v << 1) | 1) & _fullRow;
    final right = (v >> 1) | (1 << (boardSize - 1));
    holes += _pop9[(_fullRow ^ v) & up & down & left & right];
  }
  return holes;
}

/// Лучший по очкам ход набора фигур [shapes] на доске [rows] при комбо
/// [combo]. Возвращает очки (−1, если ходов нет). При равенстве берётся первый
/// по порядку перебора; доска после него копируется в [outBoard]. Фигура с id
/// [skipPieceId] пропускается. TS: `bestGainBits`.
int _bestGainBits(
  List<int> rows,
  List<_BitShape> shapes,
  String? skipPieceId,
  int combo,
  RuleConfig cfg,
  List<int> scratch,
  List<int> outBoard,
) {
  var best = -1;
  for (final sh in shapes) {
    if (skipPieceId != null && sh.piece.id == skipPieceId) continue;
    for (int r = 0; r + sh.h <= boardSize; r++) {
      for (int c = 0; c + sh.w <= boardSize; c++) {
        if (!_fitsBits(rows, sh.masks, r, c)) continue;
        final packed = _simBits(rows, sh.masks, r, c, scratch);
        final g = _hardGain(packed, sh.piece.type, combo, cfg);
        if (g > best) {
          best = g;
          for (int i = 0; i < boardSize; i++) {
            outBoard[i] = scratch[i];
          }
        }
      }
    }
  }
  return best;
}

/// Ход уровня Hard. Два этапа:
///
/// 1. Все ходы оцениваются на один ход вперёд:
///      gain·очки + nearLines·заготовки − holes·дырки − oppThreat·угрозы,
///    где очки — по настоящей формуле с текущим комбо бота.
/// 2. `searchWidth` лучших раскрываются вглубь:
///      − oppReply · очки лучшего ответа соперника (его рука, его комбо);
///      + followUp · очки нашего лучшего следующего хода оставшейся рукой на
///        доске после этого ответа (комбо +1, если ход очищал, иначе 0);
///      ± deadlock, если соперник после хода в тупике: партия кончается, и
///        бот выигрывает или проигрывает по счёту.
///
/// Rng не используется: ход полностью определён входами. Равные оценки
/// разрешает порядок перебора (раньше — лучше). TS: `chooseHardMove`.
CandidateMove? _chooseHardMove(
  Board board,
  List<PieceInstance> hand,
  RuleConfig cfg,
  BotWeights w,
  BotContext ctx,
) {
  final rows = boardToBits(board);
  final myCombo = ctx.combo;
  final oppCombo = ctx.oppCombo;
  final myShapes = _handShapes(hand, cfg);
  final oppShapes = _handShapes(ctx.oppHand, cfg);
  final b1 = List<int>.filled(boardSize, 0);
  final b2 = List<int>.filled(boardSize, 0);
  final b3 = List<int>.filled(boardSize, 0);
  final scratch = List<int>.filled(boardSize, 0);

  // Этап 1. Параллельные списки: кандидат i = (shape, r, c, оценка, очки,
  // очищал ли).
  final cShape = <int>[];
  final cR = <int>[];
  final cC = <int>[];
  final cScore = <double>[];
  final cGain = <int>[];
  final cCleared = <bool>[];
  for (int si = 0; si < myShapes.length; si++) {
    final sh = myShapes[si];
    for (int r = 0; r + sh.h <= boardSize; r++) {
      for (int c = 0; c + sh.w <= boardSize; c++) {
        if (!_fitsBits(rows, sh.masks, r, c)) continue;
        final packed = _simBits(rows, sh.masks, r, c, b1);
        final gain = _hardGain(packed, sh.piece.type, myCombo, cfg);
        var s =
            w.gain * gain +
            w.nearLines * nearLinesBits(b1) -
            w.holes * holesBits(b1);
        s -= w.oppThreat * threatBits(b1);
        cShape.add(si);
        cR.add(r);
        cC.add(c);
        cScore.add(s);
        cGain.add(gain);
        cCleared.add(packed != 0);
      }
    }
  }
  final n = cScore.length;
  if (n == 0) return null;

  // Отбор лучших: по оценке, при равенстве — по порядку перебора. Компаратор
  // полный (равных элементов нет), так что нестабильность List.sort не важна.
  final order = [for (int i = 0; i < n; i++) i];
  order.sort(
    (a, b) => cScore[a] != cScore[b] ? (cScore[a] > cScore[b] ? -1 : 1) : a - b,
  );
  final wide = w.searchWidth > 1 ? w.searchWidth : 1;
  final width = n < wide ? n : wide;

  // Этап 2.
  final haveOpp = oppShapes.isNotEmpty;
  var best = -1;
  var bestScore = double.negativeInfinity;
  for (int k = 0; k < width; k++) {
    final i = order[k];
    final sh = myShapes[cShape[i]];
    _simBits(rows, sh.masks, cR[i], cC[i], b1);
    var s = cScore[i];

    // Ответ соперника. b2 — доска после него (или b1, если отвечать нечем).
    for (int j = 0; j < boardSize; j++) {
      b2[j] = b1[j];
    }
    var deadlocked = false;
    if (haveOpp) {
      final oppGain = _bestGainBits(
        b1,
        oppShapes,
        null,
        oppCombo,
        cfg,
        scratch,
        b2,
      );
      if (oppGain < 0) {
        deadlocked = true;
        final diff = ctx.score + cGain[i] - ctx.oppScore;
        if (diff > 0) {
          s += w.deadlock;
        } else if (diff < 0) {
          s -= w.deadlock;
        }
      } else {
        s -= w.oppReply * oppGain;
      }
    }

    // Наш следующий ход оставшейся рукой.
    if (!deadlocked && w.followUp != 0) {
      final nextCombo = cCleared[i] ? myCombo + 1 : 0;
      final follow = _bestGainBits(
        b2,
        myShapes,
        sh.piece.id,
        nextCombo,
        cfg,
        scratch,
        b3,
      );
      if (follow > 0) s += w.followUp * follow;
    }

    if (s > bestScore || (s == bestScore && i < best)) {
      bestScore = s;
      best = i;
    }
  }

  final sh = myShapes[cShape[best]];
  return CandidateMove(
    pieceId: sh.piece.id,
    type: sh.piece.type,
    cells: sh.cells,
    r: cR[best],
    c: cC[best],
  );
}
