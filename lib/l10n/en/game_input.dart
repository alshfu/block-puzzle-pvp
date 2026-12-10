/// game_input.dart — английский словарь: управление партией 9×9.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками десктопного ввода: подсказка по
///   клавишам и мыши в оверлее паузы (`lib/ui/input/key_hints.dart`) и
///   подтверждения «сдаться» / «выйти из матча» на онлайн-экране.
library;

/// Строки управления и подтверждений игрового экрана.
const Map<String, String> enGameInput = {
  'Управление': 'Controls',
  'выбрать фигуру': 'select a piece',
  'R · колесо · правая кнопка': 'R · wheel · right click',
  'повернуть': 'rotate',
  'F · средняя кнопка': 'F · middle click',
  'отразить': 'flip',
  'Стрелки · WASD': 'Arrows · WASD',
  'двигать цель': 'move the target',
  'Enter · Пробел · клик': 'Enter · Space · click',
  'поставить': 'place',
  'снять выбор / пауза': 'deselect / pause',
  'снять выбор': 'deselect',
  'пауза / продолжить': 'pause / resume',
  'Сдаться в этом матче?': 'Resign this match?',
  'Матч сразу закончится твоим поражением.':
      'The match will end immediately as your loss.',
  'Да, сдаться': 'Yes, resign',
  'Выйти из матча?': 'Leave the match?',
  'Матч ещё идёт. Если не вернуться, он будет проигран.':
      'The match is still in progress. If you do not come back, it will be '
      'lost.',
  'Да, выйти': 'Yes, leave',
  'Остаться в игре': 'Keep playing',
};
