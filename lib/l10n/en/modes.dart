/// modes.dart — английский словарь: дополнительные режимы.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками режимов-платформы: «Co-op Blocks»
///   (`/coop`), «Match-3 PvP» (`/match3`), «Память: соло» (`/memory`) и
///   дуэль на память (`/memory-duel`) — экраны `lib/ui/screens/` этих режимов
///   и данные их модулей в `lib/modes/` (имена игроков, уровни сложности).
///
/// Соглашения перевода: piece — фигура, layout — раскладка, cell — клетка,
/// turn — очередь игрока, move — ход-действие; «нажми» → select/click.
library;

/// Строки дополнительных режимов.
const Map<String, String> enModes = {
  // ── Общее для режимов ─────────────────────────────────────────────────────
  'В меню': 'Main menu',
  'Новая партия': 'New game',
  'Ещё раз': 'Play again',
  'Готово': 'Done',
  'Ничья!': 'Draw!',
  '{name} победил': '{name} wins',
  'Счёт {score}': 'Score {score}',
  'Счёт': 'Score',
  'Игрок {n}': 'Player {n}',
  'Игрок 1': 'Player 1',
  'Игрок 2': 'Player 2',
  '{n} с': '{n}s',
  'Идеально!': 'Perfect!',

  // Формы числа (подставляются в строки ниже).
  'фигура': 'piece',
  'фигуру': 'piece',
  'фигуры': 'pieces',
  'фигур': 'pieces',
  'секунду': 'second',
  'секунды': 'seconds',
  'секунд': 'seconds',
  'очко': 'point',
  'очка': 'points',
  'очков': 'points',

  // ── Co-op Blocks ──────────────────────────────────────────────────────────
  'Ход: {name} · выбери фигуру и нажми на доску':
      'Turn: {name} · select a piece and click the board',

  // ── Match-3 PvP ───────────────────────────────────────────────────────────
  'Поменяй местами две соседние фишки, чтобы собрать ряд из трёх и больше.':
      'Swap two adjacent tiles to match three or more in a row.',
  'Партия завершена': 'Game over',
  'Ход: Игрок {n} · осталось ходов: {left}':
      'Turn: Player {n} · moves left: {left}',

  // ── Память: соло ──────────────────────────────────────────────────────────
  'Память: соло': 'Memory: Solo',
  'Запомни раскладку за несколько секунд, затем собери её по памяти теми же '
          'фигурами. Чем точнее и быстрее — тем выше счёт.':
      'Memorize the layout in a few seconds, then rebuild it from memory '
      'with the same pieces. The faster and more accurate you are, the '
      'higher your score.',
  'Разминка': 'Warm-up',
  'Лёгкий': 'Easy',
  'Средний': 'Medium',
  'Сложный': 'Hard',
  'Эксперт': 'Expert',
  '{n} {pieces} · показ {show} с · сборка {build} с':
      '{n} {pieces} · shown for {show}s · {build}s to rebuild',
  'рекорд': 'best',
  'Запомни раскладку': 'Memorize the layout',
  'Собери по памяти': 'Rebuild from memory',
  'Запоминай позиции фигур — доска вот-вот очистится.':
      'Memorize where the pieces are — the board is about to clear.',
  'Осталось фигур: {n} · выбери и нажми на доску':
      'Pieces left: {n} · select one and click the board',
  'Отлично!': 'Great!',
  'Неплохо': 'Not bad',
  'Тренируйся ещё': 'Keep practicing',
  'Точность': 'Accuracy',
  'Клетки': 'Cells',
  'Новый рекорд!': 'New best!',
  'Целевая раскладка:': 'Target layout:',

  // ── Дуэль на память ───────────────────────────────────────────────────────
  '{name} расставляет': '{name} arranges',
  'Раунд {round}. {name} не подсматривает! Расставь {n} {pieces} — соперник '
          'будет их запоминать.':
      'Round {round}. {name}, no peeking! Arrange {n} {pieces} — your '
      'opponent will have to memorize them.',
  'Я готов расставлять': 'Ready to arrange',
  '{name}: расставь узор': '{name}: arrange a pattern',
  'Поставь фигуры как хочешь — это нужно будет повторить.':
      'Place the pieces any way you like — your opponent will have to '
      'repeat the layout.',
  '{name}, приготовься': '{name}, get ready',
  'Сейчас покажем раскладку на {n} {seconds} — запомни и повтори её теми же '
          'фигурами.':
      'The layout will be shown for {n} {seconds} — memorize it and repeat '
      'it with the same pieces.',
  'Показать раскладку': 'Show layout',
  '{name}: повтори': '{name}: repeat the layout',
  'Воспроизведи раскладку по памяти.': 'Rebuild the layout from memory.',
  'Осталось фигур: {n} · {hint}': 'Pieces left: {n} · {hint}',
  'Запоминай!': 'Memorize!',
  'Запомни расположение — сейчас доска очистится и нужно будет повторить.':
      'Memorize the layout — the board is about to clear, and you will have '
      'to repeat it.',
  'Раунд {n} сыгран': 'Round {n} complete',
  '{name} воспроизвёл на {pct}%\n({correct}/{total} клеток) · {score} {points}':
      '{name} matched {pct}%\n({correct}/{total} cells) · {score} {points}',
  'Показать итог': 'Show results',
  'Дальше — меняемся ролями': 'Next — swap roles',
};
