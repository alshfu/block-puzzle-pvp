/// puzzle_pack.dart — кампания силуэтов: 8 глав × 8 уровней (Model, данные).
///
/// За что отвечает файл:
///   Авторский набор уровней-силуэтов (ROADMAP § 9.3), сгруппированный в главы
///   [puzzleChapters] с растущей сложностью (метрика `puzzleDifficultyMetric`
///   в среднем растёт от главы к главе — это проверяет тест пака). Плоский
///   список [puzzlePack] — те же уровни в порядке кампании.
///
///   Уровни задаются ASCII-артом двух видов:
///     • [_puzzle] — исходные 15 уровней: маска из `#`, а эталонное замощение
///       (и рука) строится детерминированно генератором `tilePuzzle` по seed.
///       Их id, seed и сложность НЕ МЕНЯТЬ: на id завязаны сохранённые рекорды
///       игроков, а от руки/сложности зависит бюджет ходов и счёт.
///     • [_tiled] — уровни кампании: замощение зашито прямо в арт, каждая буква
///       — отдельная фигура (форма определяется по клеткам буквы). Кандидаты
///       готовились `tilePuzzleExact` и отбирались вручную; при старте ничего
///       не генерируется, а решение проверяемо глазами.
///   Набор фигур вводится постепенно: главы 1–2 — тетромино, с 3-й — домино и
///   тримино, с 4-й — пентамино L/P, с 5-й — T/I, с 6-й — плюс и лесенка
///   (исключение — исходные уровни: их руки исторические).
///   Каждый уровень обязан быть разрешим, иметь уникальный id и уникальную
///   маску — всё это перебирает тест `test/modes/puzzle_campaign_test.dart`.
///
/// Соответствие ROADMAP: § 9.3 (контент-пак, расширяемый; JSON — в `PuzzleDef`).
library;

import 'package:block_duel/core/core.dart';

import 'puzzle_core.dart';
import 'puzzle_generator.dart';

/// Глава кампании: стабильный [id], заголовок, подзаголовок и уровни по порядку.
class PuzzleChapter {
  /// Стабильный id главы (`ch1`…).
  final String id;

  /// Название главы.
  final String title;

  /// Короткое описание (что нового/в чём сложность).
  final String subtitle;

  /// Уровни главы в порядке прохождения.
  final List<PuzzleDef> levels;

  /// Создаёт главу.
  const PuzzleChapter({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.levels,
  });
}

/// Маска из ASCII-арта: `#` — клетка цели, прочее — пусто. Ширина = самая
/// длинная строка, высота = число строк. Возвращает (маска, ширина, высота).
({Set<Coord> mask, int width, int height}) _maskFromAscii(List<String> rows) {
  final mask = <Coord>{};
  var width = 0;
  for (int r = 0; r < rows.length; r++) {
    final row = rows[r];
    if (row.length > width) width = row.length;
    for (int c = 0; c < row.length; c++) {
      if (row[c] == '#') mask.add(Coord(r, c));
    }
  }
  return (mask: mask, width: width, height: rows.length);
}

/// Собирает [PuzzleDef] из ASCII-силуэта: маска → детерминированное замощение
/// (seed фиксирован на уровень) → решение/рука. Чистая функция входов.
PuzzleDef _puzzle({
  required String id,
  required String name,
  required PuzzleCategory category,
  required PuzzleDifficulty difficulty,
  required int seed,
  required List<String> art,
}) {
  final m = _maskFromAscii(art);
  final solution = tilePuzzle(m.mask, difficulty, seed);
  return PuzzleDef(
    id: id,
    name: name,
    category: category,
    difficulty: difficulty,
    width: m.width,
    height: m.height,
    solution: solution,
  );
}

/// Собирает [PuzzleDef] из «буквенного» арта: `.` — пусто, каждая буква —
/// клетки одной фигуры эталонного замощения. Форма фигуры определяется по её
/// клеткам; неизвестная форма — ошибка данных ([StateError] при загрузке пака).
/// Порядок решения/руки — по первому появлению буквы (row-major).
PuzzleDef _tiled({
  required String id,
  required String name,
  required PuzzleCategory category,
  required PuzzleDifficulty difficulty,
  required List<String> art,
}) {
  final groups = <String, List<Coord>>{};
  var width = 0;
  for (int r = 0; r < art.length; r++) {
    final row = art[r];
    if (row.length > width) width = row.length;
    for (int c = 0; c < row.length; c++) {
      if (row[c] == '.') continue;
      groups.putIfAbsent(row[c], () => []).add(Coord(r, c));
    }
  }
  final solution = <PuzzlePlacement>[];
  for (final entry in groups.entries) {
    final shapeId = puzzleShapeIdOf(entry.value);
    if (shapeId == null) {
      throw StateError('puzzle_pack: "$id" — буква "${entry.key}" не фигура'); // l10n-ignore
    }
    solution.add(PuzzlePlacement(shapeId: shapeId, cells: entry.value));
  }
  return PuzzleDef(
    id: id,
    name: name,
    category: category,
    difficulty: difficulty,
    width: width,
    height: art.length,
    solution: solution,
  );
}

/// Глава 1 — «Первые шаги».
final List<PuzzleDef> _chapter1 = [
  _tiled(
    id: 'obj-flag',
    name: 'Флажок',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'aaa',
      'bba',
      'b..',
      'b..',
    ],
  ),
  _tiled(
    id: 'obj-arch',
    name: 'Арка',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'aabb',
      'a..b',
      'a..b',
    ],
  ),
  _puzzle(
    id: 'sym-cross',
    name: 'Крест',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.easy,
    seed: 1001,
    art: const [
      '..#..',
      '..#..',
      '#####',
      '..#..',
      '..#..',
    ],
  ),
  _tiled(
    id: 'obj-mushroom',
    name: 'Гриб',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'aaab',
      'abbb',
      '.cc.',
      '.cc.',
    ],
  ),
  _tiled(
    id: 'obj-boot',
    name: 'Сапог',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'aa..',
      'ba..',
      'bacc',
      'bbcc',
    ],
  ),
  _tiled(
    id: 'sym-letter-h',
    name: 'Буква Н',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'a..b',
      'aaab',
      'cccb',
      'c..b',
    ],
  ),
  _puzzle(
    id: 'obj-key',
    name: 'Ключ',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    seed: 2006,
    art: const [
      '.###.',
      '#...#',
      '#...#',
      '.###.',
      '..#..',
      '..##.',
      '..#..',
      '..##.',
    ],
  ),
  _tiled(
    id: 'obj-chair',
    name: 'Стул',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'aa..',
      'aa..',
      'bbbb',
      'ccdd',
      'c..d',
      'c..d',
    ],
  ),
];

/// Глава 2 — «Зигзаги».
final List<PuzzleDef> _chapter2 = [
  _tiled(
    id: 'sym-bolt',
    name: 'Молния',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      '...aa',
      '..aa.',
      '.bccc',
      '.bc..',
      'bb...',
    ],
  ),
  _puzzle(
    id: 'obj-rocket',
    name: 'Ракета',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.hard,
    seed: 2005,
    art: const [
      '..#..',
      '.###.',
      '.###.',
      '.###.',
      '#####',
      '#.#.#',
    ],
  ),
  _puzzle(
    id: 'sym-arrow',
    name: 'Стрелка',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.medium,
    seed: 1003,
    art: const [
      '...#...',
      '..###..',
      '.#####.',
      '#######',
      '...#...',
      '...#...',
      '...#...',
    ],
  ),
  _puzzle(
    id: 'sym-letter-a',
    name: 'Буква А',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.expert,
    seed: 1006,
    art: const [
      '..###..',
      '.#...#.',
      '.#...#.',
      '.#####.',
      '.#...#.',
      '.#...#.',
    ],
  ),
  _tiled(
    id: 'obj-plane',
    name: 'Самолёт',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      '..aa..',
      'bbcaad',
      'bbcddd',
      '..cc..',
      '.eeee.',
    ],
  ),
  _tiled(
    id: 'obj-cactus',
    name: 'Кактус',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      '..ab..',
      'c.ab.d',
      'c.ab.d',
      'ccabdd',
      '..ee..',
      '..ee..',
    ],
  ),
  _tiled(
    id: 'obj-tower',
    name: 'Крепость',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'a.bb.c',
      'aaabbc',
      'ddeeec',
      'dd..ec',
    ],
  ),
  _tiled(
    id: 'obj-dumbbell',
    name: 'Гантель',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    art: const [
      'ab....cc',
      'abddeeec',
      'abddeffc',
      'ab....ff',
    ],
  ),
];

/// Глава 3 — «Мелочи».
final List<PuzzleDef> _chapter3 = [
  _tiled(
    id: 'ani-duck',
    name: 'Утёнок',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '.aa...',
      'bba...',
      '.ba..c',
      '.bddcc',
      '.ddefc',
      '..eef.',
    ],
  ),
  _puzzle(
    id: 'ani-fish',
    name: 'Рыбка',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.easy,
    seed: 3001,
    art: const [
      '.####.#',
      '#######',
      '#######',
      '.####.#',
    ],
  ),
  _puzzle(
    id: 'obj-boat',
    name: 'Кораблик',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.hard,
    seed: 2004,
    art: const [
      '...#....',
      '...##...',
      '...###..',
      '...#....',
      '########',
      '.######.',
    ],
  ),
  _puzzle(
    id: 'sym-diamond',
    name: 'Ромб',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.easy,
    seed: 1002,
    art: const [
      '...#...',
      '..###..',
      '.#####.',
      '#######',
      '.#####.',
      '..###..',
      '...#...',
    ],
  ),
  _tiled(
    id: 'obj-umbrella',
    name: 'Зонт',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '..aaa..',
      '.bacdd.',
      'bbbccdd',
      '...e...',
      '...e...',
      '.f.e...',
      '.fff...',
    ],
  ),
  _puzzle(
    id: 'ani-bird',
    name: 'Птичка',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    seed: 3003,
    art: const [
      '.##.....',
      '####....',
      '######..',
      '.#######',
      '..####..',
      '...#.#..',
    ],
  ),
  _tiled(
    id: 'ani-dog',
    name: 'Пёсик',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      'a....bb',
      'a...cbb',
      'aaddce.',
      'fddcce.',
      'f....e.',
      'f....e.',
    ],
  ),
  _tiled(
    id: 'obj-anchor',
    name: 'Якорь',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '..aab..',
      '..a.b..',
      '..ccb..',
      '...c...',
      'd..c..e',
      'd..f..e',
      'ddfffgg',
      '.hhhgg.',
    ],
  ),
];

/// Глава 4 — «Пятиклеточные».
final List<PuzzleDef> _chapter4 = [
  _puzzle(
    id: 'obj-cup',
    name: 'Кружка',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.easy,
    seed: 2001,
    art: const [
      '######.',
      '#####.#',
      '#####.#',
      '######.',
      '.####..',
    ],
  ),
  _puzzle(
    id: 'obj-tree',
    name: 'Ёлка',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    seed: 2003,
    art: const [
      '...##...',
      '..####..',
      '.######.',
      '########',
      '.######.',
      '...##...',
      '...##...',
    ],
  ),
  _puzzle(
    id: 'ani-cat',
    name: 'Кот',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.medium,
    seed: 3002,
    art: const [
      '#.....#',
      '##...##',
      '#######',
      '#######',
      '.#####.',
      '.#####.',
    ],
  ),
  _puzzle(
    id: 'sym-star',
    name: 'Звезда',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.hard,
    seed: 1005,
    art: const [
      '...#...',
      '..###..',
      '#######',
      '.#####.',
      '..###..',
      '.##.##.',
      '##...##',
    ],
  ),
  _tiled(
    id: 'obj-guitar',
    name: 'Гитара',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '......aa',
      '.....aa.',
      '....bb..',
      '.ccdb...',
      'eecdbf..',
      'eecdbf..',
      'egghff..',
      '.gghh...',
    ],
  ),
  _tiled(
    id: 'obj-teapot',
    name: 'Чайник',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '....a....',
      '..baacc..',
      'd.baccc.e',
      'ddbffggee',
      '..bffhg.e',
      '..hhhhg..',
    ],
  ),
  _tiled(
    id: 'obj-bell',
    name: 'Колокольчик',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '...a...',
      '..bac..',
      '.bbacd.',
      '.beaad.',
      '.feedd.',
      'ffeeghh',
      'iiigghh',
      '...g...',
    ],
  ),
  _tiled(
    id: 'ani-rabbit',
    name: 'Заяц',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.medium,
    art: const [
      '.a..b..',
      '.a..b..',
      '.ccbb..',
      '.dcee..',
      'ddceef.',
      'dgcheff',
      'gghhiif',
      '.gh.ii.',
    ],
  ),
];

/// Глава 5 — «Зверинец».
final List<PuzzleDef> _chapter5 = [
  _puzzle(
    id: 'obj-house',
    name: 'Домик',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.medium,
    seed: 2002,
    art: const [
      '...###...',
      '..#####..',
      '.#######.',
      '#########',
      '.#######.',
      '.##...##.',
      '.##...##.',
    ],
  ),
  _puzzle(
    id: 'sym-heart',
    name: 'Сердце',
    category: PuzzleCategory.symbols,
    difficulty: PuzzleDifficulty.medium,
    seed: 1004,
    art: const [
      '.##..##.',
      '########',
      '########',
      '########',
      '.######.',
      '..####..',
      '...##...',
    ],
  ),
  _tiled(
    id: 'ani-shark',
    name: 'Акула',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '.....a.....',
      '....ba.....',
      '...bbc....d',
      '.efbbcggg.d',
      'eefffcgghhd',
      '.efiicchh.d',
      '...ii.....d',
    ],
  ),
  _tiled(
    id: 'ani-butterfly',
    name: 'Бабочка',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      'aa...bb',
      'cad.ebb',
      'cfddegb',
      '.fhdeg.',
      'ffhhhgi',
      'jjh.ggi',
      'jj...ii',
    ],
  ),
  _tiled(
    id: 'ani-elephant',
    name: 'Слон',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '.abccc...',
      'aabbbdd..',
      'aeeeddffg',
      'heiiiii.g',
      'hh.jj...g',
      'hh.jj..gg',
    ],
  ),
  _tiled(
    id: 'ani-swan',
    name: 'Лебедь',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '.aa.......',
      'bbb.......',
      '.bc.......',
      '..c.......',
      '..c...ddd.',
      '..c.eeffdg',
      '..ceeefggg',
      '..hhhhfiig',
      '...jjjfii.',
    ],
  ),
  _tiled(
    id: 'ani-penguin',
    name: 'Пингвин',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '..aaa..',
      '.bcaad.',
      '.bcccd.',
      'ebcffdg',
      'ebffddg',
      'eehhhhh',
      '.iijjj.',
      '.ii.jj.',
    ],
  ),
  _tiled(
    id: 'obj-truck',
    name: 'Грузовик',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      'aaabc....',
      'adebc.ff.',
      'gdebc.ffh',
      'ggebciifh',
      'gjjbiikhh',
      '.jj...kk.',
    ],
  ),
];

/// Глава 6 — «Тесные формы».
final List<PuzzleDef> _chapter6 = [
  _tiled(
    id: 'ani-jellyfish',
    name: 'Медуза',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '..aabbb..',
      '.ccaabdd.',
      'ccceabfdd',
      'ggheeefii',
      'g.h.j.f.i',
      'g.h.j.f.i',
      '..h...f..',
    ],
  ),
  _tiled(
    id: 'obj-crown',
    name: 'Корона',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      'a...b...c',
      'ad.ebf.cc',
      'addefffgh',
      'aideefggh',
      'iijjjggkh',
      '.ijjkkkk.',
    ],
  ),
  _tiled(
    id: 'ani-owl',
    name: 'Сова',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      'a.....b',
      'aa...bb',
      'caaddbe',
      'c.ddd.e',
      'cfgghhe',
      'cffghhe',
      'iiighje',
      '.kigjj.',
      '.k...j.',
    ],
  ),
  _tiled(
    id: 'ani-fox',
    name: 'Лиса',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      'a.......b',
      'ac.....db',
      'acc...ddb',
      'aecffddgg',
      'aehhffigg',
      '.eeiiiig.',
      '..jjkkk..',
      '...jjk...',
      '....j....',
    ],
  ),
  _tiled(
    id: 'obj-oak',
    name: 'Дуб',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '..aaaab..',
      '.ccddabb.',
      'efccddbbg',
      'efhhhhhgg',
      '.ffiijgg.',
      '...iij...',
      '...kkj...',
      '..kkkjj..',
    ],
  ),
  _tiled(
    id: 'ani-snail',
    name: 'Улитка',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '..abbc....',
      '.aaabcd..e',
      'ffagbcdd.e',
      'ffgghhii.j',
      '.ggkhii.jj',
      'kkkkhllllj',
    ],
  ),
  _tiled(
    id: 'obj-apple',
    name: 'Яблоко',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      '....aa..',
      '....b...',
      '.cd.bef.',
      'ccdgbeff',
      'ccdgbefh',
      'ijjgbehh',
      'iijgkkll',
      '.ijkkll.',
      '..j..l..',
    ],
  ),
  _tiled(
    id: 'ani-crab',
    name: 'Краб',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.hard,
    art: const [
      'aa.....bb',
      'a.......b',
      'ac.dde.ff',
      '.cddeeff.',
      'gcdhhefii',
      'gcjhkklii',
      '.jjhkkll.',
      '.j.h.k.l.',
    ],
  ),
];

/// Глава 7 — «Мастерская».
final List<PuzzleDef> _chapter7 = [
  _tiled(
    id: 'obj-xmas-tree',
    name: 'Новогодняя ёлка',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '....a....',
      '...aaa...',
      '..bbacc..',
      '...dcc...',
      '..edfff..',
      '.eedfggg.',
      '..ddhgi..',
      '.jjhhiii.',
      'jjjhkkkkk',
      '....l....',
      '...lll...',
    ],
  ),
  _tiled(
    id: 'ani-dino',
    name: 'Динозавр',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '......aaa.',
      '......aabb',
      '......cbb.',
      'd.....ce..',
      'd....fce..',
      'dg.hfffii.',
      'dgghhfjki.',
      '.gghjjjki.',
      '..ll..jk..',
      '..ll..kk..',
    ],
  ),
  _tiled(
    id: 'obj-trophy',
    name: 'Кубок',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '.abccccc.',
      'aabbddeee',
      'a.fbddg.e',
      'fffhhggii',
      '..jjhhg..',
      '...jkh...',
      '....k....',
      '...kkk...',
      '.lllmmmm.',
    ],
  ),
  _tiled(
    id: 'ani-bat',
    name: 'Летучая мышь',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      'a...b.c...d',
      'aa..bbc..dd',
      'aaeefggggdh',
      'iijefkkhhhh',
      '.ijeflkkmm.',
      '.ij.fll.mm.',
      '....f.l....',
    ],
  ),
  _tiled(
    id: 'obj-castle',
    name: 'Замок',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      'a.b.c.d.e',
      'afbccgdee',
      '.fbcggde.',
      '.fbbhgdi.',
      '.fj.h.di.',
      '.jjhhkii.',
      '.jjl.kmm.',
      '.lll.kmm.',
    ],
  ),
  _tiled(
    id: 'obj-helicopter',
    name: 'Вертолёт',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      'aaaabbccccc',
      '.....b.....',
      '...ddbee..f',
      '..gddbehh.f',
      '.gggiiehjjf',
      '..gkiiihj..',
      '...k...l...',
      '..kkmmlll..',
    ],
  ),
  _tiled(
    id: 'obj-tank',
    name: 'Танк',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '...abbc....',
      '...aadc....',
      '..effdcgggg',
      '..eefdcg...',
      'hheifdcjjjk',
      'hhliimmjjkk',
      '.llliimmkk.',
    ],
  ),
  _tiled(
    id: 'obj-amanita',
    name: 'Мухомор',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '...aaaa...',
      '.bccccade.',
      'bbffddddee',
      'gggfhhhhhe',
      '..gf..ii..',
      '...jjii...',
      '...jjik...',
      '...llkk...',
      '..lllkmm..',
    ],
  ),
];

/// Глава 8 — «Финал».
final List<PuzzleDef> _chapter8 = [
  _tiled(
    id: 'obj-steamship',
    name: 'Пароход',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '....aa.....',
      '....bc.dd..',
      '....bc.dd..',
      '..ebbcfffg.',
      'hheeicjjjgg',
      'hkkeillljmg',
      '.kkiiinlmm.',
      '..knnnnmm..',
    ],
  ),
  _tiled(
    id: 'obj-shuttle',
    name: 'Космолёт',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '....a....',
      '...baa...',
      '...bac...',
      '..bbccd..',
      '..eccdd..',
      '..eeeff..',
      '.gehhiff.',
      'jggggikkk',
      'jlllmiknn',
      'jl.mmm.nn',
      'j...m...n',
    ],
  ),
  _tiled(
    id: 'obj-pumpkin',
    name: 'Тыква-фонарь',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '.....a....',
      '....aa....',
      '.bccaddde.',
      'fbcggghdee',
      'fb.ighh.ee',
      'fbiihhjjjk',
      'fbi....jkk',
      '.llllmmjk.',
      '..nnlmmm..',
    ],
  ),
  _tiled(
    id: 'obj-snowman',
    name: 'Снеговик',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '...abb...',
      '...abb...',
      '..aaacc..',
      '...dcc...',
      'eeddcfggg',
      '..hdffi..',
      '.jhhffik.',
      'jjhhliikk',
      'jjmmllllk',
      '.mmnnnnn.',
    ],
  ),
  _tiled(
    id: 'ani-octopus',
    name: 'Осьминог',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '...aaabb...',
      '..caddbbe..',
      '.fcdddggee.',
      '.fchhggiej.',
      '.fckhglijj.',
      '.ffkhmlijn.',
      '.o.k.m.i.n.',
      'oo.k.m.i.nn',
    ],
  ),
  _tiled(
    id: 'ani-bear',
    name: 'Мишка',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      'ab.....cc',
      'abb...dcc',
      '.bbedddc.',
      'fgeeehdii',
      'fggejhiik',
      'fjjjjhikk',
      '.llllhmk.',
      '.nnooomm.',
      '..nn.om..',
    ],
  ),
  _tiled(
    id: 'obj-android',
    name: 'Андроид',
    category: PuzzleCategory.objects,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      '..abbbbc..',
      '..a.dd.c..',
      '..addecc..',
      '.aaeeefff.',
      'ghhiiefjkk',
      'g.hhillj.k',
      'g.mhillj.k',
      '..mmiljj..',
      '..nm..oo..',
      '.nnn..opp.',
    ],
  ),
  _tiled(
    id: 'ani-cat-sitting',
    name: 'Кошка',
    category: PuzzleCategory.animals,
    difficulty: PuzzleDifficulty.expert,
    art: const [
      'a...b.....',
      'aa.bb.....',
      'acccb.....',
      'ddcee...f.',
      '.dce....ff',
      '.dgggh...f',
      '.digjhh..k',
      '.liijmhh.k',
      '.llijmmmkk',
      '.llnnnnoo.',
    ],
  ),
];

/// Главы кампании по порядку (8 × 8 = 64 уровня).
final List<PuzzleChapter> puzzleChapters = [
  PuzzleChapter(
    id: 'ch1',
    title: 'Первые шаги',
    subtitle: 'Пара тетромино и очевидные места',
    levels: _chapter1,
  ),
  PuzzleChapter(
    id: 'ch2',
    title: 'Зигзаги',
    subtitle: 'Появляются S и Z, силуэты растут',
    levels: _chapter2,
  ),
  PuzzleChapter(
    id: 'ch3',
    title: 'Мелочи',
    subtitle: 'Домино и тримино заполняют щели',
    levels: _chapter3,
  ),
  PuzzleChapter(
    id: 'ch4',
    title: 'Пятиклеточные',
    subtitle: 'В руке первые пентамино',
    levels: _chapter4,
  ),
  PuzzleChapter(
    id: 'ch5',
    title: 'Зверинец',
    subtitle: 'Десяток фигур и длинные пентамино',
    levels: _chapter5,
  ),
  PuzzleChapter(
    id: 'ch6',
    title: 'Тесные формы',
    subtitle: 'Плюс и лесенка: ошибаться всё дороже',
    levels: _chapter6,
  ),
  PuzzleChapter(
    id: 'ch7',
    title: 'Мастерская',
    subtitle: 'Большие силуэты, полный набор фигур',
    levels: _chapter7,
  ),
  PuzzleChapter(
    id: 'ch8',
    title: 'Финал',
    subtitle: 'Самые крупные головоломки кампании',
    levels: _chapter8,
  ),
];

/// Все уровни в порядке кампании (плоский список глав).
final List<PuzzleDef> puzzlePack = [
  for (final chapter in puzzleChapters) ...chapter.levels,
];

/// Уровни заданной сложности (для выборок/статистики).
List<PuzzleDef> puzzlesByDifficulty(PuzzleDifficulty d) => [
  for (final p in puzzlePack)
    if (p.difficulty == d) p,
];

/// Уровень по id (или `null`).
PuzzleDef? puzzleById(String id) {
  for (final p in puzzlePack) {
    if (p.id == id) return p;
  }
  return null;
}
