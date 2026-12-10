/// game.dart — английские строки экрана партии (офлайн и онлайн).
///
/// За что отвечает файл:
///   Часть английского словаря: подсказки под доской, разбивка очков,
///   экран конца партии и статусы соединения онлайн-матча.
library;

/// Строки экранов партии.
const Map<String, String> enGame = {
  'Новая': 'New',
  'Ход бота…': 'Bot is thinking…',
  'Ход соперника…': 'Opponent\'s turn…',
  'выбери фигуру, затем нажми на доску': 'select a piece, then click the board',
  'База': 'Base',
  'Бонусы (комбо/мульти/скорость)': 'Bonuses (combo / multi / speed)',
  'Итого (ты)': 'Your total',
  'Игра окончена': 'Game over',
  'Победил {name}': '{name} won',
  'счёт {a}': 'score {a}',
  'Серия побед ×{n}': 'Win streak ×{n}',
  'Новые ачивки': 'New achievements',
  'Не удалось подключиться к матчу': 'Could not connect to the match',
  'Подключение к матчу…': 'Connecting to the match…',
  'Переподключение…': 'Reconnecting…',
  'Нет связи': 'No connection',
  'Сдаться': 'Resign',
  'Бот 1': 'Bot 1',
  'Бот 2': 'Bot 2',
};
