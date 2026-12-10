/// menu_setup.dart — английский словарь: главное меню и настройка матча.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками экранов `menu_screen.dart` (кнопки,
///   группы и названия режимов, карточка «Продолжить партию», диалог оценки)
///   и `setup_screen.dart` (сложность бота, правила, таймер).
///
/// Названия режимов здесь же: остальные экраны показывают их теми же
/// русскими ключами.
library;

/// Строки главного меню и экрана настройки матча.
const Map<String, String> enMenuSetup = {
  // --- Главное меню: диалог оценки и служебные сообщения ---
  'Нравится BlockDuel?': 'Enjoying BlockDuel?',
  'Оценка в магазине приложений помогает проекту развиваться.':
      'A review on the store page helps the game grow.',
  'Не предлагать': "Don't ask again",
  'Позже': 'Later',
  'Оценить': 'Rate',
  'Режим разработчика выключен': 'Developer mode off',
  'Pilot включён': 'Pilot enabled',

  // --- Главное меню: hero и верхняя панель ---
  'дуэль на поле 9×9 · ставь, очищай, побеждай':
      'a duel on a 9×9 board · place, clear, win',
  'ур. {level}': 'Lv. {level}',
  'Настройки': 'Settings',
  'Играть': 'Play',
  'Назад': 'Back',

  // --- Главное меню: группы и режимы ---
  'Дуэли': 'Duels',
  'С ботом': 'Vs Bot',
  'быстрая партия против ИИ': 'a quick match against the AI',
  'Вдвоём': 'Two Players',
  'hot-seat на одном устройстве': 'hot-seat on one device',
  'расставь · запомни · повтори': 'arrange · memorize · repeat',
  'три в ряд, ходы по очереди': 'match three, take turns',
  'поле 10×20, ходы по очереди': '10×20 board, take turns',
  'Соло и головоломки': 'Solo & Puzzles',
  'Аркада': 'Arcade',
  'один на доске — на рекорд': 'play solo and chase a high score',
  'Память: соло': 'Memory: Solo',
  'запомни раскладку и собери её': 'memorize the layout, then rebuild it',
  'Силуэты': 'Silhouettes',
  'собери фигуру по контуру': 'fill the outline with pieces',
  'Ещё': 'More',
  'Бот × бот': 'Bot vs Bot',
  'смотри как ИИ играет с ИИ': 'watch the AI play against itself',
  'Авто-шоу': 'Auto Show',
  'ИИ играет сам · формат Shorts + запись':
      'the AI plays itself · Shorts format + recording',
  'Обучение': 'Tutorial',
  '5 шагов · награда +50 монет': '5 steps · +50 coins reward',

  // --- Главное меню: быстрые переходы и карточка «Продолжить» ---
  'Онлайн': 'Online',
  'Квесты': 'Quests',
  'Сезон': 'Season',
  'Награды': 'Achievements',
  'Продолжить партию': 'Resume match',
  '{mode} · счёт {score}': '{mode} · score {score}',
  'Продолжить': 'Resume',
  'Сбросить': 'Discard',

  // --- Настройка матча ---
  'Настройка матча': 'Match Setup',
  'Сложность бота': 'Bot difficulty',
  'Тупой': 'Easy',
  'Умный': 'Medium',
  'Сложный': 'Hard',
  'Правила': 'Rules',
  'Повороты': 'Rotation',
  'фигуру можно вращать перед постановкой': 'rotate a piece before placing it',
  'Отражения': 'Flipping',
  'зеркальные варианты фигур': 'mirrored versions of the pieces',
  'Рука 1': 'Hand: 1',
  'Рука 2': 'Hand: 2',
  'Рука 3': 'Hand: 3',
  'Таймер': 'Timer',
  'Блиц включён': 'Blitz on',
  'Без таймера': 'No timer',
  'время на ход сокращается с каждым раундом': 'turn time shrinks every round',
  'Хардкор': 'Hardcore',
  'Норма': 'Normal',
  'Казуал': 'Casual',
  'Начать': 'Start',
};
