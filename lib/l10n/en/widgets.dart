/// widgets.dart — английский словарь: общие виджеты и декор.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками переиспользуемых виджетов
///   (`lib/ui/widgets/`: рука, панель управления фигурой, скорборд, таймер
///   хода, панель power-up'ов, pilot-HUD) и декора (`lib/ui/decor/`: пауза,
///   вспышка комбо с сообщениями тем).
library;

/// Строки общих виджетов и декора.
const Map<String, String> enWidgets = {
  // --- Рука и управление фигурой ---
  'Фигура': 'Piece',
  'Фигура выбрана, нажми — повернуть': 'Piece selected, press to rotate',
  'Выбери фигуру и нажми на доску, чтобы поставить':
      'Select a piece, then click the board to place it',
  'Повернуть': 'Rotate',
  'Снять': 'Deselect',

  // --- Скорборд, таймер хода, power-up'ы ---
  'ход': 'turn',
  'хода': 'turns',
  'ходов': 'turns',
  'Время на ход': 'Turn time',
  'секунда': 'second',
  'секунды': 'seconds',
  'секунд': 'seconds',
  '{t} с': '{t}s',
  '{name}, осталось {count}': '{name}, {count} left',

  // --- Пауза и pilot-HUD ---
  'Пауза': 'Pause',
  'Новая игра': 'New game',
  'Остановить': 'Stop',

  // --- Вспышка комбо ---
  'комбо ×{combo}': 'combo ×{combo}',
  'Молодец!': 'Well done!',
  'Волшебно!': 'Magical!',
  'Здорово!': 'Lovely!',
  'Невероятно!': 'Incredible!',
  'Магия!': 'Pure magic!',
  'Сладко!': 'So sweet!',
  'Магистр карамели!': 'Candy master!',
  'Звёздное чудо!': 'Starry wonder!',
  'Радужный шторм!': 'Rainbow storm!',
  'Жестоко': 'Brutal',
  'Холодно': 'Ice cold',
  'Тень одобряет': 'The Shadow approves',
  'Безжалостно': 'Ruthless',
  'Идеальный удар': 'Perfect strike',
  'Чистая ночь': 'Clean night',
  'Ты — тьма': 'You are the dark',
  'Чемпион ночи': 'Champion of the night',
  'Бесконечность': 'Infinity',
};
