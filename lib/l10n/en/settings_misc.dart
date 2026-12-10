/// settings_misc.dart — английский словарь: настройки, аккаунт и общие остатки.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками экрана `settings_screen.dart` (вкладки,
///   звук, вид, игра, аккаунт, уведомления, сброс прогресса, «о приложении»),
///   ошибками входа (`auth_controller.dart`), причинами отказа онлайна
///   (`lobby_notifier.dart`, `online_game_notifier.dart`, `lobby_reason.dart`)
///   и ником по умолчанию (`profile.dart`, показ — `display_nick.dart`).
///
/// Строки настроек, общие с экраном настройки матча (сложность бота, рука,
/// блиц), лежат в `menu_setup.dart` — здесь их нет.
library;

/// Строки настроек, аккаунта, онлайн-ошибок и ника по умолчанию.
const Map<String, String> enSettingsMisc = {
  // --- Настройки: вкладки ---
  'Звук': 'Sound',
  'Вид': 'Display',
  'Игра': 'Game',
  'Аккаунт': 'Account',

  // --- Настройки: звук и вибрация ---
  'Звуковые эффекты': 'Sound effects',
  'Громкость эффектов': 'Effects volume',
  'Музыка': 'Music',
  'Громкость музыки': 'Music volume',
  'Вибрация': 'Vibration',
  'Выкл': 'Off',
  'Лёгкая': 'Light',
  'Сильная': 'Strong',

  // --- Настройки: вид ---
  'Тема': 'Theme',
  'Анимации и эффекты': 'Animations and effects',
  'Конфетти на perfect': 'Confetti on a perfect clear',
  'Маскоты и пони-декор': 'Mascots and pony decor',
  'Подсветка цели (призрак)': 'Placement preview (ghost)',
  'Меньше анимаций': 'Reduce motion',
  'Нейтральные клетки (без скинов)': 'Neutral blocks (no skins)',
  'Нужно {price} кристаллов (у тебя {crystals})':
      'You need {price} crystals (you have {crystals})',
  'Конструктор тем — {price} кристаллов': 'Theme Builder — {price} crystals',

  // --- Настройки: игра ---
  'Геймплей': 'Gameplay',
  'Задержка хода бота': 'Bot move delay',
  '{ms} мс': '{ms} ms',
  'Матч по умолчанию': 'Default match',
  'Зеркальный набор фигур': 'Mirrored piece set',
  'Зеркальный набор фигур — откроется на 100-м уровне':
      'Mirrored piece set — unlocks at level 100',

  // --- Настройки: уведомления ---
  'Уведомления': 'Notifications',
  'Push-уведомления': 'Push notifications',
  'Приглашения в матч': 'Match invites',
  'Старт сезона': 'Season start',
  'Ход соперника': "Opponent's turn",
  'Напоминание о ежедневках': 'Daily quest reminder',

  // --- Настройки: аккаунт ---
  'Облачная синхронизация недоступна на этой платформе.':
      'Cloud sync is not available on this platform.',
  'синхронизация прогресса включена': 'progress sync is on',
  'Выйти': 'Sign out',
  'Войди, чтобы синхронизировать прогресс между устройствами.':
      'Sign in to sync your progress across devices.',
  'Вход…': 'Signing in…',
  'Войти через Google': 'Sign in with Google',
  'вход отменён': 'sign-in canceled',
  'ошибка входа': 'sign-in failed',

  // --- Настройки: данные и «о приложении» ---
  'Данные': 'Data',
  'Сбросить весь прогресс': 'Reset all progress',
  'Удалит профиль, статистику, ачивки, квесты, покупки, рекорды и '
          'сохранёнку. Необратимо.':
      'This deletes your profile, stats, achievements, quests, purchases, '
      'records and saved game. It cannot be undone.',
  'Да, удалить всё': 'Yes, delete everything',
  'О приложении': 'About',
  'BlockDuel 9×9 · v2.0.0\nСоревновательный блок-пазл на поле 9×9.':
      'BlockDuel 9×9 · v2.0.0\nA competitive block puzzle on a 9×9 board.',

  // --- Ник по умолчанию ---
  'Игрок': 'Player',

  // --- Онлайн: причины ошибок от клиента ---
  'соединение потеряно': 'connection lost',
  'не удалось подключиться к серверу': 'could not connect to the server',
  'ошибка': 'error',
  'ход отклонён': 'move rejected',
  'Не удалось восстановить соединение с сервером':
      'Could not restore the connection to the server',
  'Нет соединения с сервером — реванш недоступен':
      'No connection to the server — rematch unavailable',

  // --- Онлайн: причины отказа сервера (`lobby_reason.dart`) ---
  'Для онлайн-игры нужно войти в аккаунт': 'Sign in to play online',
  'Не удалось подтвердить аккаунт — войди заново':
      'Could not verify your account — sign in again',
  'Проверка аккаунта сейчас недоступна — попробуй позже':
      'Account verification is unavailable right now — try again later',
  'Этот идентификатор игрока занят — войди в аккаунт':
      'This player ID is taken — sign in to your account',
  'Поиск матча запущен в другом окне':
      'Matchmaking is already running in another window',
  'Сервер перезапускается — попробуй через минуту':
      'The server is restarting — try again in a minute',
  'Очередь переполнена — попробуй позже': 'The queue is full — try again later',
};
