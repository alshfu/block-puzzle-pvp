/// tutorial_progression.dart — английский словарь: обучение, сезонный
/// пропуск и каталог режимов.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками шагов обучения
///   (`lib/tutorial/`), экрана `/tutorial`, экрана сезонного пропуска
///   `/season` и названиями/подзаголовками режимов из реестра
///   (`lib/modes/game_mode_descriptor.dart`). Данные шагов и реестра остаются
///   на русском — переводятся в момент показа через `tr(...)`.
library;

/// Строки обучения, сезонного пропуска и реестра режимов.
const Map<String, String> enTutorialProgression = {
  // ── Обучение: экран и статусы ──
  'Обучение · {step} / {total}': 'Tutorial · {step} / {total}',
  'Завершить · +{coins} монет': 'Finish · +{coins} coins',
  'Дальше': 'Next',
  'Заново': 'Retry',
  'В меню': 'Back to menu',
  'Ты': 'You',
  'Сюда не помещается': "It doesn't fit here",
  'Готово! Жми «Дальше».': 'Done! Press Next.',
  'Не вышло. Жми «Заново», чтобы попробовать снова.':
      "That didn't work. Press Retry to try again.",
  'Очистка! Продолжай ({hint}).': 'Cleared! Keep going ({hint}).',

  // ── Обучение: шаги ──
  'Шаг 1 · Поставь фигуру': 'Step 1 · Place a piece',
  'Выбери фигуру в руке и поставь её на любую клетку доски. '
          'На десктопе — мышью, на телефоне — пальцем.':
      'Select a piece from your hand and place it on any cell of the board. '
      'Use the mouse on desktop or your finger on a touchscreen.',
  'выбери фигуру и поставь': 'select a piece and place it',
  'Шаг 2 · Закрой строку': 'Step 2 · Complete a row',
  'Строка почти полная — поставь I-фигуру горизонтально в правый край, '
          'чтобы заполнить её. Целая строка = очистка!':
      'The row is almost full — place the I piece horizontally at the right '
      'edge to fill it. A full row gets cleared!',
  'поставь I в строку 4': 'place the I piece in row 4',
  'Шаг 3 · Поверни и закрой столбец': 'Step 3 · Rotate and complete a column',
  'Сейчас почти полный столбец 3. Поверни I в вертикальное положение '
          '(нажми на выбранную фигуру) и поставь.':
      'Column 3 is almost full. Rotate the I piece to vertical (press the '
      'selected piece) and place it.',
  'поверни и закрой столбец 3': 'rotate and complete column 3',
  'Шаг 4 · Закрой бокс 3×3': 'Step 4 · Complete a 3×3 box',
  'Верхний-левый квадрат 3×3 заполнен на 5 клеток — поставь O '
          '(квадрат 2×2) в его свободный угол, чтобы закрыть.':
      'The top-left 3×3 box has 5 cells filled — place the O piece (a 2×2 '
      'square) in its empty corner to complete it.',
  'поставь O в угол бокса': 'place the O piece in the corner of the box',
  'Шаг 5 · Сделай комбо': 'Step 5 · Make a combo',
  'Два хода подряд с очисткой = комбо ×2. Используй обе фигуры — '
          'каждая закрывает свою строку.':
      'Two clearing moves in a row make a ×2 combo. Use both pieces — each '
      'one completes its own row.',
  'оба хода должны очистить — добьёшься комбо':
      'both moves must clear a line to get the combo',

  // ── Сезонный пропуск ──
  'Сезонный пропуск': 'Season pass',
  'Уровень {tier} / {total}': 'Level {tier} / {total}',
  'Пропуск пройден полностью': 'Season pass completed',
  'XP: {xp} / {perTier} до уровня {next}':
      'XP: {xp} / {perTier} to level {next}',
  'XP начисляется за матчи. Сезон — {days} дней.':
      'Earn XP by playing matches. A season lasts {days} days.',
  'Нужно {price} кристаллов (у тебя {have})':
      'You need {price} crystals (you have {have})',
  'Купить премиум-трек — {price} кристаллов':
      'Buy premium track — {price} crystals',
  'Премиум-трек активен': 'Premium track active',
  'Уровень': 'Level',
  'Бесплатно': 'Free',
  'Премиум': 'Premium',
  'Забрать награду уровня {tier}': 'Claim level {tier} reward',

  // ── Реестр режимов ──
  'С ботом': 'Vs Bot',
  'быстрая партия против ИИ': 'a quick game against the AI',
  'Вдвоём': 'Two Players',
  'hot-seat на одном устройстве': 'hot-seat on one device',
  'Аркада': 'Arcade',
  'один на доске — на рекорд': 'solo on the board — chase a high score',
  'Бот × бот': 'Bot vs Bot',
  'смотри как ИИ играет с ИИ': 'watch the AI play itself',
  'Память: соло': 'Memory: Solo',
  'запомни раскладку и собери её': 'memorize the layout and rebuild it',
  'расставь · запомни · повтори': 'arrange · memorize · repeat',
  'поле 10×20, ходы по очереди': '10×20 board, take turns',
  'три в ряд, ходы по очереди': 'match three, take turns',
  'Силуэты': 'Silhouettes',
  'собери фигуру по контуру': 'fill the outline with pieces',
  'Авто-шоу': 'Auto Show',
  'ИИ играет сам · формат Shorts + запись':
      'the AI plays itself · Shorts format + recording',
  'Обучение': 'Tutorial',
  '5 шагов · награда +50 🪙': '5 steps · +50 🪙 reward',
};
