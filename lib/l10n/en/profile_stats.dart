/// profile_stats.dart — английский словарь: профиль и статистика.
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками экранов `profile_screen.dart`
///   (ник, сводка, награда следующего уровня) и `stats_screen.dart`
///   (онлайн/офлайн-статистика, частые соперники).
library;

/// Строки экранов профиля и подробной статистики.
const Map<String, String> enProfileStats = {
  // --- Профиль ---
  'Профиль': 'Profile',
  '{nick} · ур. {level}': '{nick} · Lv. {level}',
  'Ник': 'Nickname',
  'Уровень': 'Level',
  'Монеты': 'Coins',
  'Серия побед': 'Win streak',
  'Лучшая серия': 'Best streak',
  'Подробная статистика': 'Detailed statistics',
  'Аватар {value}': 'Avatar {value}',
  'Максимальный уровень достигнут': 'Max level reached',
  '+{n} монет': '+{n} coins',
  '+{n} кристаллов': '+{n} crystals',
  'зеркальный набор фигур': 'mirrored piece set',
  'До уровня {next}: {xp} XP': '{xp} XP to level {next}',
  'Награда: {reward}': 'Reward: {reward}',

  // --- Общие строки профиля и статистики ---
  'Партий': 'Games',
  'Побед': 'Wins',
  'Винрейт': 'Win rate',
  'Рекорд за партию': 'Best score',
  'Лучшая мульти-очистка': 'Best multi-clear',
  'Очищено линий/боксов': 'Lines/boxes cleared',

  // --- Статистика: онлайн ---
  'Статистика': 'Statistics',
  'Сыграй онлайн-матч, чтобы здесь появилась статистика PvP и начали '
          'открываться соответствующие достижения.':
      'Play an online match to see your PvP stats here and start unlocking '
      'online achievements.',
  'Онлайн — сводка': 'Online — Summary',
  'Матчей сыграно': 'Matches played',
  'Поражений': 'Losses',
  'Ничьих': 'Draws',
  'Онлайн — серии': 'Online — Streaks',
  'Текущая серия побед': 'Current win streak',
  'Лучшая серия побед': 'Best win streak',
  'Серия без поражений': 'Unbeaten streak',
  'Лучшая без поражений': 'Best unbeaten streak',
  'Дней подряд': 'Days in a row',
  'Макс. дней подряд': 'Most days in a row',
  'Серия реваншей': 'Rematch win streak',
  'Онлайн — достижения в матчах': 'Online — Match Records',
  'Perfect-очисток': 'Perfect clears',
  'Лучшее комбо': 'Best combo',
  'Самый долгий матч': 'Longest match',
  'Онлайн — соперники': 'Online — Opponents',
  'Уникальных соперников': 'Unique opponents',
  'Больше всего матчей с одним': 'Most matches vs one opponent',
  'Тем сыграно': 'Themes played',
  'Темы': 'Themes',

  // --- Статистика: офлайн и соперники ---
  'Офлайн — сводка': 'Offline — Summary',
  'Соперник {id}': 'Opponent {id}',
  '{count} матч., {wins} поб.': '{count} played, {wins} won',
  'Частые соперники': 'Frequent opponents',
};
