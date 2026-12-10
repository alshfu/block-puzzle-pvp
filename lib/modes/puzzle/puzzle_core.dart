/// puzzle_core.dart — pure-ядро режима «Силуэты» (Puzzle Silhouettes, Model).
///
/// За что отвечает файл:
///   Модель головоломки-силуэта (ROADMAP § 9.1): описание уровня [PuzzleDef]
///   (сетка W×H, маска-цель, эталонное решение-замощение), производные маска
///   ([PuzzleDef.mask]) и рука ([PuzzleDef.handShapeIds]), проверка постановки
///   только внутри маски ([puzzleCanPlace]), фиксация ([puzzlePlace]), проверка
///   решённости ([isPuzzleSolved]), бюджет ходов и скоринг ([puzzleScore],
///   [puzzleCoinReward], звёзды [puzzleStars]). (Де)сериализация уровня в JSON —
///   для внешних паков и будущего редактора (разбор терпим к `num` и строго
///   валидирует форму/наложения фигур). Здесь же РЕШАТЕЛЬ [solvePuzzle] —
///   поиск точного покрытия оставшейся маски оставшейся рукой (backtracking с
///   выбором самой «зажатой» клетки и лимитом узлов), подсчёт решений
///   [countPuzzleSolutions], подсказка из реального решения текущей позиции
///   [puzzleHint] и метрика сложности уровня [puzzleDifficultyMetric].
///   Всё чистое: без UI/IO/таймеров/`DateTime`/RNG.
///
/// Ключевые сущности:
///   [PuzzlePlacement] / [PuzzleDef] — данные уровня (маска кешируется один раз);
///   [PuzzleSolveStatus] / [PuzzleSolveResult] — исход решателя;
///   [PuzzleHintStatus] / [PuzzleHintResult] — исход подсказки (ход / тупик /
///   не уложились в лимит); [puzzleSolverNodeLimit] — лимит узлов поиска.
///
/// Соответствие ROADMAP: § 9.1 (игровой режим), § 9.3 (JSON-схема уровня),
///   § 9.4 (скоринг/награда по сложности).
library;

import 'package:block_duel/core/core.dart';

import 'puzzle_pieces.dart';

/// Сложность головоломки (влияет на бюджет ходов, скоринг и награду).
enum PuzzleDifficulty { easy, medium, hard, expert }

/// Категория силуэта — для группировки в списке выбора.
enum PuzzleCategory { animals, objects, symbols }

/// Одна постановка эталонного решения: id фигуры и её абсолютные клетки на сетке.
class PuzzlePlacement {
  /// Идентификатор фигуры (`puzzleBaseShapes` ключ).
  final String shapeId;

  /// Абсолютные клетки на сетке (в координатах поля).
  final List<Coord> cells;

  /// Создаёт постановку.
  const PuzzlePlacement({required this.shapeId, required this.cells});

  /// JSON: `{"s": "T", "c": [[r,c],...]}`.
  Map<String, dynamic> toJson() => {
    's': shapeId,
    'c': [for (final cell in cells) [cell.r, cell.c]],
  };

  /// Восстанавливает из JSON. Терпим к `num` (`3.0` на native-таргетах), но
  /// на нецелых/нечисловых значениях и кривой структуре бросает
  /// [FormatException] (а не `TypeError`).
  factory PuzzlePlacement.fromJson(Map<String, dynamic> json) {
    final shapeId = json['s'];
    final rawCells = json['c'];
    if (shapeId is! String || rawCells is! List) {
      throw const FormatException('PuzzlePlacement: ожидались поля "s" и "c"'); // l10n-ignore
    }
    final cells = <Coord>[];
    for (final pair in rawCells) {
      if (pair is! List || pair.length != 2) {
        throw FormatException('PuzzlePlacement "$shapeId": клетка не [r, c]'); // l10n-ignore
      }
      cells.add(Coord(_jsonInt(pair[0], 'r'), _jsonInt(pair[1], 'c')));
    }
    return PuzzlePlacement(shapeId: shapeId, cells: cells);
  }
}

/// Целое из JSON-значения: принимает `int` и целочисленный `double` (`3.0`),
/// иначе — [FormatException] с именем поля [field].
int _jsonInt(Object? value, String field) {
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw FormatException('PuzzleDef: поле "$field" не целое число ($value)'); // l10n-ignore
}

/// Строка из JSON-значения либо [FormatException].
String _jsonString(Object? value, String field) {
  if (value is String) return value;
  throw FormatException('PuzzleDef: поле "$field" не строка ($value)'); // l10n-ignore
}

/// Описание уровня-силуэта.
class PuzzleDef {
  /// Стабильный id уровня.
  final String id;

  /// Отображаемое имя («Кот», «Домик»…).
  final String name;

  /// Категория.
  final PuzzleCategory category;

  /// Сложность.
  final PuzzleDifficulty difficulty;

  /// Ширина сетки (столбцов).
  final int width;

  /// Высота сетки (строк).
  final int height;

  /// Эталонное решение — замощение маски фигурами (гарантирует разрешимость).
  final List<PuzzlePlacement> solution;

  /// Создаёт описание уровня.
  PuzzleDef({
    required this.id,
    required this.name,
    required this.category,
    required this.difficulty,
    required this.width,
    required this.height,
    required this.solution,
  });

  /// Клетки маски-цели — объединение клеток решения. Считается ОДИН раз на
  /// уровень (раньше геттер пересобирал `Set` на каждое обращение, в т.ч. во
  /// вложенных циклах подсказки/отрисовки); множество неизменяемое.
  late final Set<Coord> mask = Set.unmodifiable({
    for (final p in solution) ...p.cells,
  });

  /// Рука игрока — мультимножество id фигур из решения (порядок решения).
  late final List<String> handShapeIds = List.unmodifiable([
    for (final p in solution) p.shapeId,
  ]);

  /// Число фигур (минимально необходимое число ходов).
  int get pieceCount => solution.length;

  /// JSON-схема уровня (§ 9.3).
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category.name,
    'difficulty': difficulty.name,
    'w': width,
    'h': height,
    'solution': [for (final p in solution) p.toJson()],
  };

  /// Восстанавливает уровень из JSON и ВАЛИДИРУЕТ его (fail-fast, всегда
  /// [FormatException], а не `TypeError`/`RangeError` позже в игре):
  ///   • числа принимаются как `num` (`3.0` → 3), нецелые отвергаются;
  ///   • размер сетки 1…[puzzleMaxGridSide];
  ///   • решение не пусто, каждая фигура — известный `shapeId`, а её клетки —
  ///     действительно одна из ориентаций этой формы;
  ///   • все клетки внутри сетки и фигуры не накладываются друг на друга.
  factory PuzzleDef.fromJson(Map<String, dynamic> json) {
    final id = _jsonString(json['id'], 'id');
    final width = _jsonInt(json['w'], 'w');
    final height = _jsonInt(json['h'], 'h');
    if (width <= 0 ||
        height <= 0 ||
        width > puzzleMaxGridSide ||
        height > puzzleMaxGridSide) {
      throw FormatException(
        'PuzzleDef: недопустимый размер сетки $width×$height', // l10n-ignore
      );
    }
    final rawSolution = json['solution'];
    if (rawSolution is! List) {
      throw FormatException('PuzzleDef "$id": поле "solution" не список'); // l10n-ignore
    }
    final solution = <PuzzlePlacement>[];
    for (final p in rawSolution) {
      if (p is! Map) {
        throw FormatException('PuzzleDef "$id": постановка не объект'); // l10n-ignore
      }
      solution.add(PuzzlePlacement.fromJson(Map<String, dynamic>.from(p)));
    }
    final name = _jsonString(json['name'], 'name');
    final category = _enumByName(
      PuzzleCategory.values,
      _jsonString(json['category'], 'category'),
      'category',
    );
    final difficulty = _enumByName(
      PuzzleDifficulty.values,
      _jsonString(json['difficulty'], 'difficulty'),
      'difficulty',
    );
    if (solution.isEmpty) {
      throw FormatException('PuzzleDef "$id": пустое решение'); // l10n-ignore
    }
    final covered = <Coord>{};
    for (final p in solution) {
      if (!puzzleBaseShapes.containsKey(p.shapeId)) {
        throw FormatException(
          'PuzzleDef "$id": неизвестная фигура "${p.shapeId}"', // l10n-ignore
        );
      }
      for (final cell in p.cells) {
        if (cell.r < 0 || cell.r >= height || cell.c < 0 || cell.c >= width) {
          throw FormatException(
            'PuzzleDef "$id": клетка (${cell.r},${cell.c}) ' // l10n-ignore
            'фигуры "${p.shapeId}" вне сетки $width×$height',
          );
        }
        if (!covered.add(cell)) {
          throw FormatException(
            'PuzzleDef "$id": клетка (${cell.r},${cell.c}) покрыта дважды ' // l10n-ignore
            '(наложение фигур)',
          );
        }
      }
      if (!puzzleCellsMatchShape(p.shapeId, p.cells)) {
        throw FormatException(
          'PuzzleDef "$id": клетки не образуют фигуру "${p.shapeId}"', // l10n-ignore
        );
      }
    }
    return PuzzleDef(
      id: id,
      name: name,
      category: category,
      difficulty: difficulty,
      width: width,
      height: height,
      solution: solution,
    );
  }
}

/// Максимальная сторона сетки уровня (защита от мусорных внешних паков).
const int puzzleMaxGridSide = 32;

/// Образуют ли абсолютные клетки [cells] фигуру [shapeId] (в любой ориентации).
bool puzzleCellsMatchShape(String shapeId, List<Coord> cells) {
  if (!puzzleBaseShapes.containsKey(shapeId) || cells.isEmpty) return false;
  if (cells.length != puzzleShapeSize(shapeId)) return false;
  final key = normalize(cells).toString();
  for (final orient in puzzleOrientations(shapeId)) {
    if (orient.toString() == key) return true;
  }
  return false;
}

/// Id фигуры, которую образуют клетки [cells] (в любой ориентации), или `null`.
String? puzzleShapeIdOf(List<Coord> cells) {
  for (final id in puzzleBaseShapes.keys) {
    if (puzzleCellsMatchShape(id, cells)) return id;
  }
  return null;
}

/// Ищет enum-значение по имени, но бросает [FormatException] (а не
/// `ArgumentError`) на неизвестном имени — единый тип ошибки разбора пака.
T _enumByName<T extends Enum>(List<T> values, String name, String field) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  throw FormatException('PuzzleDef: недопустимое $field «$name»'); // l10n-ignore
}

/// Создаёт пустое поле [height]×[width].
Board puzzleEmptyBoard(int width, int height) => [
  for (int r = 0; r < height; r++)
    [for (int c = 0; c < width; c++) Cell()],
];

/// Можно ли поставить фигуру [cells] с якорем `(r, c)`: каждая клетка лежит
/// ВНУТРИ маски [mask] и не занята. Клетки вне маски — заблокированы (§ 9.1).
bool puzzleCanPlace(
  Board board,
  Set<Coord> mask,
  List<Coord> cells,
  int r,
  int c,
) {
  for (final cell in cells) {
    final coord = Coord(r + cell.r, c + cell.c);
    if (!mask.contains(coord)) return false;
    if (coord.r < 0 || coord.r >= board.length) return false;
    if (coord.c < 0 || coord.c >= board[0].length) return false;
    if (board[coord.r][coord.c].filled) return false;
  }
  return true;
}

/// Ставит фигуру [cells] с якорем `(r, c)` от имени [owner] (цвет). Мутирует.
void puzzlePlace(Board board, List<Coord> cells, int r, int c, int owner) {
  for (final cell in cells) {
    board[r + cell.r][c + cell.c] = Cell(filled: true, owner: owner);
  }
}

/// Решена ли головоломка: каждая клетка маски [mask] заполнена. (Постановка
/// допускается только внутри маски, поэтому проверять «лишнее» не нужно.)
bool isPuzzleSolved(Board board, Set<Coord> mask) {
  for (final coord in mask) {
    if (!board[coord.r][coord.c].filled) return false;
  }
  return true;
}

/// Базовые очки за решённый уровень по сложности.
int _difficultyBase(PuzzleDifficulty d) => switch (d) {
  PuzzleDifficulty.easy => 100,
  PuzzleDifficulty.medium => 200,
  PuzzleDifficulty.hard => 350,
  PuzzleDifficulty.expert => 500,
};

/// Допустимый «люфт» лишних ходов (промахов) сверх минимума по сложности.
int _difficultySlack(PuzzleDifficulty d) => switch (d) {
  PuzzleDifficulty.easy => 6,
  PuzzleDifficulty.medium => 4,
  PuzzleDifficulty.hard => 3,
  PuzzleDifficulty.expert => 2,
};

/// Бюджет ходов уровня: минимум (число фигур) + люфт по сложности (§ 9.1).
int puzzleMoveBudget(PuzzleDef def) =>
    def.pieceCount + _difficultySlack(def.difficulty);

/// Очки за прохождение: база по сложности + бонус за неиспользованные ходы
/// (эффективность). [movesUsed] — сколько постановок сделано (промахи их тратят).
int puzzleScore(PuzzleDef def, int movesUsed) {
  final base = _difficultyBase(def.difficulty);
  final remaining = puzzleMoveBudget(def) - movesUsed;
  final bonus = remaining > 0 ? remaining * 20 : 0;
  return base + bonus;
}

/// Награда монетами за ПЕРВОЕ прохождение уровня (10–100 по сложности, § 9.4).
int puzzleCoinReward(PuzzleDifficulty d) => switch (d) {
  PuzzleDifficulty.easy => 10,
  PuzzleDifficulty.medium => 25,
  PuzzleDifficulty.hard => 50,
  PuzzleDifficulty.expert => 100,
};

/// Звёзды за лучший счёт [bestScore] на уровне [def] (0 — не пройден):
/// 3 — без единого лишнего хода, 2 — потрачено не больше половины люфта,
/// 1 — просто пройден. Выводится из уже хранимого рекорда счёта, отдельного
/// ключа в хранилище не требует (старые рекорды получают звёзды автоматически).
int puzzleStars(PuzzleDef def, int bestScore) {
  if (bestScore <= 0) return 0;
  final base = _difficultyBase(def.difficulty);
  final slack = _difficultySlack(def.difficulty);
  final saved = ((bestScore - base) / 20).floor();
  if (saved >= slack) return 3;
  if (saved * 2 >= slack) return 2;
  return 1;
}

/// Метрика сложности уровня — на ней держится кривая кампании (в среднем не
/// убывает от главы к главе, см. тест пака): число клеток силуэта + 3 за каждую
/// «настоящую» фигуру (3+ клеток). Мини и домино ставятся почти куда угодно и
/// сложности не добавляют, поэтому в счёт фигур не идут.
int puzzleDifficultyMetric(PuzzleDef def) {
  var big = 0;
  for (final id in def.handShapeIds) {
    if (puzzleShapeSize(id) >= 3) big++;
  }
  return def.mask.length + 3 * big;
}

// ── Решатель ─────────────────────────────────────────────────────────────────

/// Лимит узлов поиска решателя по умолчанию. Подобран замером: самый тяжёлый
/// уровень пака решается с пустого поля на порядки быстрее, а лимит держит
/// вызов «по тапу» в десятках миллисекунд даже на патологических позициях.
const int puzzleSolverNodeLimit = 50000;

/// Исход решателя.
enum PuzzleSolveStatus {
  /// Найдено точное покрытие оставшейся маски.
  solved,

  /// Доказано: из текущей позиции решения нет (тупик).
  unsolvable,

  /// Поиск упёрся в лимит узлов — ответ неизвестен.
  limit,
}

/// Результат [solvePuzzle].
class PuzzleSolveResult {
  /// Исход.
  final PuzzleSolveStatus status;

  /// Постановки, докрывающие маску (в порядке поиска); пусто, если не `solved`.
  final List<PuzzlePlacement> placements;

  /// Сколько узлов поиска посещено (для замеров/тестов производительности).
  final int nodes;

  /// Создаёт результат.
  const PuzzleSolveResult(this.status, this.placements, this.nodes);

  /// Удобный флаг: решение найдено.
  bool get isSolved => status == PuzzleSolveStatus.solved;
}

/// Внутренний поиск точного покрытия: общий для [solvePuzzle] и
/// [countPuzzleSolutions].
class _Solver {
  _Solver(
    Set<Coord> mask,
    Iterable<Coord> filled,
    List<String> hand,
    this.nodeLimit,
    this.maxSolutions,
  ) {
    for (final cell in mask) {
      if (cell.r + 1 > height) height = cell.r + 1;
      if (cell.c + 1 > width) width = cell.c + 1;
    }
    grid = List<int>.filled(width * height, 0);
    for (final cell in mask) {
      if (cell.r < 0 || cell.c < 0) continue;
      grid[cell.r * width + cell.c] = 1;
    }
    for (final cell in filled) {
      if (cell.r < 0 || cell.r >= height || cell.c < 0 || cell.c >= width) {
        continue;
      }
      grid[cell.r * width + cell.c] = 0;
    }
    for (final v in grid) {
      if (v == 1) empties++;
    }
    // Различные формы руки (крупные — первыми: быстрее упираемся в тупик).
    final counts = <String, int>{};
    for (final id in hand) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
    shapeIds = counts.keys.toList()
      ..sort((a, b) {
        final d = puzzleShapeSize(b) - puzzleShapeSize(a);
        return d != 0 ? d : a.compareTo(b);
      });
    remaining = [for (final id in shapeIds) counts[id]!];
    orients = [for (final id in shapeIds) puzzleOrientations(id)];
    for (final id in hand) {
      handCells += puzzleShapeSize(id);
    }
  }

  final int nodeLimit;
  final int maxSolutions;
  int width = 0;
  int height = 0;

  /// 1 — свободная клетка маски, 0 — вне маски/занята.
  late final List<int> grid;
  int empties = 0;
  int handCells = 0;
  late final List<String> shapeIds;
  late final List<int> remaining;
  late final List<List<List<Coord>>> orients;

  /// Рабочие буферы обхода областей (переиспользуются между узлами).
  late final List<bool> _seen = List<bool>.filled(grid.length, false);
  late final List<int> _queue = List<int>.filled(grid.length, 0);

  int nodes = 0;
  int solutions = 0;
  bool hitLimit = false;
  final List<PuzzlePlacement> stack = [];
  List<PuzzlePlacement>? first;

  bool _free(int r, int c) =>
      r >= 0 && r < height && c >= 0 && c < width && grid[r * width + c] == 1;

  /// Сколько постановок оставшихся фигур накрывает клетку `(tr, tc)`; счёт
  /// обрывается на [stopAt] (больше знать не нужно).
  int _countCovering(int tr, int tc, int stopAt) {
    var n = 0;
    for (int s = 0; s < shapeIds.length; s++) {
      if (remaining[s] == 0) continue;
      for (final orient in orients[s]) {
        for (final pivot in orient) {
          final ar = tr - pivot.r;
          final ac = tc - pivot.c;
          var ok = true;
          for (final cell in orient) {
            if (!_free(ar + cell.r, ac + cell.c)) {
              ok = false;
              break;
            }
          }
          if (ok && ++n >= stopAt) return n;
        }
      }
    }
    return n;
  }

  /// Самая «зажатая» свободная клетка: сначала по числу свободных соседей
  /// (изолированные дырки всплывают сразу), а среди самых тесных — та, которую
  /// накрывает меньше всего постановок (MRV). Так тупик доказывается за
  /// считаные узлы, а не перебором всех замощений до него. Порядок обхода —
  /// row-major, поэтому выбор детерминирован. `-1` — клетку накрыть нечем.
  int _pickTarget() {
    var minFree = 5;
    for (int r = 0; r < height && minFree > 0; r++) {
      for (int c = 0; c < width; c++) {
        if (grid[r * width + c] != 1) continue;
        final n = _freeNeighbours(r, c);
        if (n < minFree) {
          minFree = n;
          if (n == 0) break;
        }
      }
    }
    var best = -1;
    var bestCount = 1 << 30;
    for (int r = 0; r < height; r++) {
      for (int c = 0; c < width; c++) {
        if (grid[r * width + c] != 1) continue;
        if (_freeNeighbours(r, c) > minFree + 1) continue;
        final n = _countCovering(r, c, bestCount);
        if (n < bestCount) {
          bestCount = n;
          best = r * width + c;
          if (n == 0) return -1;
          if (n == 1) return best;
        }
      }
    }
    return best;
  }

  int _freeNeighbours(int r, int c) {
    var n = 0;
    if (_free(r - 1, c)) n++;
    if (_free(r + 1, c)) n++;
    if (_free(r, c - 1)) n++;
    if (_free(r, c + 1)) n++;
    return n;
  }

  /// Отсечение по связным областям: каждая свободная область должна набираться
  /// суммой размеров каких-то оставшихся фигур (иначе её нечем закрыть ровно).
  /// Один обход поля (flood fill) + маленькая задача о сумме подмножества.
  bool _regionsFeasible() {
    // Достижимые суммы размеров оставшихся фигур: reach[k] — можно набрать k.
    final reach = List<bool>.filled(empties + 1, false);
    reach[0] = true;
    for (int s = 0; s < shapeIds.length; s++) {
      final size = orients[s].first.length;
      for (int n = 0; n < remaining[s]; n++) {
        var changed = false;
        for (int k = empties; k >= size; k--) {
          if (!reach[k] && reach[k - size]) {
            reach[k] = true;
            changed = true;
          }
        }
        if (!changed) break;
      }
    }
    final seen = _seen..fillRange(0, _seen.length, false);
    final queue = _queue;
    for (int start = 0; start < grid.length; start++) {
      if (grid[start] != 1 || seen[start]) continue;
      var head = 0;
      var tail = 0;
      queue[tail++] = start;
      seen[start] = true;
      while (head < tail) {
        final cur = queue[head++];
        final r = cur ~/ width;
        final c = cur % width;
        if (r > 0 && grid[cur - width] == 1 && !seen[cur - width]) {
          seen[cur - width] = true;
          queue[tail++] = cur - width;
        }
        if (r < height - 1 && grid[cur + width] == 1 && !seen[cur + width]) {
          seen[cur + width] = true;
          queue[tail++] = cur + width;
        }
        if (c > 0 && grid[cur - 1] == 1 && !seen[cur - 1]) {
          seen[cur - 1] = true;
          queue[tail++] = cur - 1;
        }
        if (c < width - 1 && grid[cur + 1] == 1 && !seen[cur + 1]) {
          seen[cur + 1] = true;
          queue[tail++] = cur + 1;
        }
      }
      if (!reach[tail]) return false;
    }
    return true;
  }

  /// Возвращает `true`, когда поиск пора останавливать (набрали решений/лимит).
  bool search() {
    if (empties == 0) {
      solutions++;
      first ??= List.of(stack);
      return solutions >= maxSolutions;
    }
    if (handCells < empties) return false;
    if (++nodes > nodeLimit) {
      hitLimit = true;
      return true;
    }
    if (!_regionsFeasible()) return false;
    final target = _pickTarget();
    if (target < 0) return false;
    final tr = target ~/ width;
    final tc = target % width;
    for (int s = 0; s < shapeIds.length; s++) {
      if (remaining[s] == 0) continue;
      final size = orients[s].first.length;
      for (final orient in orients[s]) {
        for (final pivot in orient) {
          final ar = tr - pivot.r;
          final ac = tc - pivot.c;
          var ok = true;
          for (final cell in orient) {
            if (!_free(ar + cell.r, ac + cell.c)) {
              ok = false;
              break;
            }
          }
          if (!ok) continue;
          for (final cell in orient) {
            grid[(ar + cell.r) * width + ac + cell.c] = 0;
          }
          remaining[s]--;
          empties -= size;
          handCells -= size;
          stack.add(
            PuzzlePlacement(
              shapeId: shapeIds[s],
              cells: [
                for (final cell in orient) Coord(ar + cell.r, ac + cell.c),
              ],
            ),
          );
          final stop = search();
          stack.removeLast();
          handCells += size;
          empties += size;
          remaining[s]++;
          for (final cell in orient) {
            grid[(ar + cell.r) * width + ac + cell.c] = 1;
          }
          if (stop) return true;
        }
      }
    }
    return false;
  }
}

/// Ищет точное покрытие ещё свободных клеток маски [mask] (занятые — [filled])
/// фигурами руки [hand] (мультимножество id; лишние фигуры допустимы).
/// Детерминирован; посещает не более [nodeLimit] узлов — при превышении
/// возвращает статус [PuzzleSolveStatus.limit].
PuzzleSolveResult solvePuzzle({
  required Set<Coord> mask,
  Iterable<Coord> filled = const [],
  required List<String> hand,
  int nodeLimit = puzzleSolverNodeLimit,
}) {
  final solver = _Solver(mask, filled, hand, nodeLimit, 1)..search();
  final found = solver.first;
  if (found != null) {
    return PuzzleSolveResult(PuzzleSolveStatus.solved, found, solver.nodes);
  }
  return PuzzleSolveResult(
    solver.hitLimit ? PuzzleSolveStatus.limit : PuzzleSolveStatus.unsolvable,
    const [],
    solver.nodes,
  );
}

/// Считает различные замощения маски [mask] рукой [hand] (одинаковые фигуры
/// неразличимы), но не больше [cap] и не дольше [nodeLimit] узлов. Нужен для
/// оценки «прощающести» уровня (много решений — лёгкий) в тестах/инструментах.
int countPuzzleSolutions({
  required Set<Coord> mask,
  required List<String> hand,
  int cap = 1000,
  int nodeLimit = puzzleSolverNodeLimit,
}) {
  final solver = _Solver(mask, const [], hand, nodeLimit, cap)..search();
  return solver.solutions;
}

// ── Подсказка ────────────────────────────────────────────────────────────────

/// Исход подсказки.
enum PuzzleHintStatus {
  /// Подсказки нет (не запрашивалась либо уровень уже решён).
  none,

  /// Есть ход из настоящего решения текущей позиции.
  move,

  /// Позиция — тупик: решения нет, нужно отменить ход(ы).
  deadEnd,

  /// Решатель не уложился в лимит — честно не знаем.
  unknown,
}

/// Результат [puzzleHint]: статус и (для [PuzzleHintStatus.move]) постановка.
class PuzzleHintResult {
  /// Исход.
  final PuzzleHintStatus status;

  /// Подсказанная постановка (только при `move`).
  final PuzzlePlacement? move;

  /// Создаёт результат.
  const PuzzleHintResult(this.status, [this.move]);
}

/// Канонический ключ постановки: форма + отсортированные клетки.
String _placementKey(PuzzlePlacement p) =>
    '${p.shapeId}:${(List.of(p.cells)..sort()).join()}';

/// Подсказка из РЕАЛЬНОГО решения текущей позиции уровня [def], где игрок уже
/// сделал постановки [placed]:
///   1. если все постановки игрока совпадают с эталонным решением уровня —
///      следующая ещё не поставленная фигура эталона (без поиска);
///   2. иначе — решатель по оставшейся маске и оставшейся руке; его первый ход;
///   3. если решения нет — [PuzzleHintStatus.deadEnd] (а не «законный, но
///      проигрышный» ход); при исчерпании [nodeLimit] — `unknown`.
PuzzleHintResult puzzleHint(
  PuzzleDef def,
  List<PuzzlePlacement> placed, {
  int nodeLimit = puzzleSolverNodeLimit,
}) {
  final filled = <Coord>{for (final p in placed) ...p.cells};
  if (filled.length >= def.mask.length) {
    return const PuzzleHintResult(PuzzleHintStatus.none);
  }
  // 1. Эталон ещё согласован с ходами игрока?
  final pending = <String, int>{};
  for (final p in def.solution) {
    final k = _placementKey(p);
    pending[k] = (pending[k] ?? 0) + 1;
  }
  var consistent = true;
  for (final p in placed) {
    final k = _placementKey(p);
    final left = pending[k] ?? 0;
    if (left == 0) {
      consistent = false;
      break;
    }
    pending[k] = left - 1;
  }
  if (consistent) {
    for (final p in def.solution) {
      if (!filled.contains(p.cells.first)) {
        return PuzzleHintResult(PuzzleHintStatus.move, p);
      }
    }
  }
  // 2. Ищем решение из текущей позиции.
  final hand = List.of(def.handShapeIds);
  for (final p in placed) {
    hand.remove(p.shapeId);
  }
  final result = solvePuzzle(
    mask: def.mask,
    filled: filled,
    hand: hand,
    nodeLimit: nodeLimit,
  );
  return switch (result.status) {
    PuzzleSolveStatus.solved => PuzzleHintResult(
      PuzzleHintStatus.move,
      result.placements.first,
    ),
    PuzzleSolveStatus.unsolvable => const PuzzleHintResult(
      PuzzleHintStatus.deadEnd,
    ),
    PuzzleSolveStatus.limit => const PuzzleHintResult(PuzzleHintStatus.unknown),
  };
}
