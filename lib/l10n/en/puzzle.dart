/// puzzle.dart — английский словарь: режим «Силуэты».
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками режима «Силуэты» (`/puzzle`): экран
///   `lib/ui/screens/puzzle_screen.dart` (выбор уровня, прохождение, плашки
///   подсказки, итог) и данные кампании `lib/modes/puzzle/puzzle_pack.dart` —
///   названия 8 глав с подзаголовками и 64 уровней. Данные пака остаются на
///   русском и переводятся в месте показа: `tr(def.name)`.
///
///   Общие строки берутся из других частей и здесь не повторяются: «Назад»,
///   «Силуэты» (`menu_setup.dart`), «Подсказка» (`shop.dart`), «Заново»
///   (`tutorial_progression.dart`), формы «фигура/фигуры/фигур» (`modes.dart`).
///
/// Соглашения перевода: silhouette — силуэт, outline — контур, piece —
/// фигура, hand — рука, move — ход, chapter — глава; «нажми» → select/press.
/// Названия уровней — короткие, с заглавных букв.
library;

/// Строки режима «Силуэты».
const Map<String, String> enPuzzle = {
  // ── Выбор уровня ──────────────────────────────────────────────────────────
  'Собери силуэт из выданных фигур. Ставить можно только внутри контура.':
      'Build the silhouette from the pieces you are given. Pieces can only '
      'go inside the outline.',
  'Решено: {solved} / {total}': 'Solved: {solved} / {total}',
  'Глава {n}. {title}': 'Chapter {n}. {title}',
  'Откроется, когда в главе {chapter} будет решено ещё {n}':
      'Unlocks after {n} more solved in chapter {chapter}',
  '{name}, закрыт': '{name}, locked',

  // ── Прохождение ───────────────────────────────────────────────────────────
  'Фигуры ({n})': 'Pieces ({n})',
  '— рука пуста —': '— no pieces left —',
  'Поворот': 'Rotate',
  'Отменить ход': 'Undo',
  'Клавиши: 1–9 / Tab — фигура · R — поворот · стрелки — курсор · '
          'Enter / пробел — поставить · U — отмена · H — подсказка · '
          'Esc — назад':
      'Keys: 1–9 / Tab — piece · R — rotate · arrows — cursor · '
      'Enter / Space — place · U — undo · H — hint · Esc — back',
  'К списку': 'Level list',
  '{time}   ходы {moves}/{budget}': '{time}   moves {moves}/{budget}',

  // ── Подсказка ─────────────────────────────────────────────────────────────
  'Подсвечены фигура и место для неё.':
      'The piece and its spot are highlighted.',
  'Тупик: из этой позиции силуэт не собрать. Отмени последний ход.':
      'Dead end: the silhouette cannot be finished from here. Undo your '
      'last move.',
  'Не удалось быстро найти решение. Попробуй отменить ход.':
      'No solution found in time. Try undoing a move.',

  // ── Итог ──────────────────────────────────────────────────────────────────
  'Силуэт собран!': 'Silhouette complete!',
  'Счёт: {score}   ·   Время: {time}': 'Score: {score}   ·   Time: {time}',
  'Следующий': 'Next level',

  // ── Главы кампании ────────────────────────────────────────────────────────
  'Первые шаги': 'First Steps',
  'Пара тетромино и очевидные места': 'A few tetrominoes and obvious spots',
  'Зигзаги': 'Zigzags',
  'Появляются S и Z, силуэты растут': 'S and Z join in, silhouettes grow',
  'Мелочи': 'Small Change',
  'Домино и тримино заполняют щели': 'Dominoes and trominoes fill the gaps',
  'Пятиклеточные': 'Five Cells',
  'В руке первые пентамино': 'Your first pentominoes',
  'Зверинец': 'Menagerie',
  'Десяток фигур и длинные пентамино': 'Ten pieces and long pentominoes',
  'Тесные формы': 'Tight Fits',
  'Плюс и лесенка: ошибаться всё дороже':
      'Plus and staircase: mistakes cost more',
  'Мастерская': 'Workshop',
  'Большие силуэты, полный набор фигур': 'Big silhouettes, the full piece set',
  'Финал': 'Finale',
  'Самые крупные головоломки кампании': 'The biggest puzzles of the campaign',

  // ── Уровни (по порядку пака) ──────────────────────────────────────────────
  'Флажок': 'Pennant',
  'Арка': 'Arch',
  'Крест': 'Cross',
  'Гриб': 'Mushroom',
  'Сапог': 'Boot',
  'Буква Н': 'Letter H',
  'Ключ': 'Key',
  'Стул': 'Chair',
  'Молния': 'Lightning',
  'Ракета': 'Rocket',
  'Стрелка': 'Arrow',
  'Буква А': 'Letter A',
  'Самолёт': 'Airplane',
  'Кактус': 'Cactus',
  'Крепость': 'Fortress',
  'Гантель': 'Dumbbell',
  'Утёнок': 'Duckling',
  'Рыбка': 'Fish',
  'Кораблик': 'Sailboat',
  'Ромб': 'Diamond',
  'Зонт': 'Umbrella',
  'Птичка': 'Bird',
  'Пёсик': 'Puppy',
  'Якорь': 'Anchor',
  'Кружка': 'Mug',
  'Ёлка': 'Fir Tree',
  'Кот': 'Cat',
  'Звезда': 'Star',
  'Гитара': 'Guitar',
  'Чайник': 'Teapot',
  'Колокольчик': 'Bell',
  'Заяц': 'Hare',
  'Домик': 'Cottage',
  'Сердце': 'Heart',
  'Акула': 'Shark',
  'Бабочка': 'Butterfly',
  'Слон': 'Elephant',
  'Лебедь': 'Swan',
  'Пингвин': 'Penguin',
  'Грузовик': 'Truck',
  'Медуза': 'Jellyfish',
  'Корона': 'Crown',
  'Сова': 'Owl',
  'Лиса': 'Fox',
  'Дуб': 'Oak',
  'Улитка': 'Snail',
  'Яблоко': 'Apple',
  'Краб': 'Crab',
  'Новогодняя ёлка': 'Christmas Tree',
  'Динозавр': 'Dinosaur',
  'Кубок': 'Trophy',
  'Летучая мышь': 'Bat',
  'Замок': 'Castle',
  'Вертолёт': 'Helicopter',
  'Танк': 'Tank',
  'Мухомор': 'Toadstool',
  'Пароход': 'Steamboat',
  'Космолёт': 'Starship',
  'Тыква-фонарь': "Jack-o'-Lantern",
  'Снеговик': 'Snowman',
  'Осьминог': 'Octopus',
  'Мишка': 'Teddy Bear',
  'Андроид': 'Robot',
  'Кошка': 'Sitting Cat',
};
