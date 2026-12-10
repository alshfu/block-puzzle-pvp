/// quests_daily.dart — английский словарь: квесты и ежедневные задания.
///
/// За что отвечает файл:
///   Часть [enTranslations] с заголовками ежедневных, недельных и сезонных
///   квестов (`lib/daily/daily.dart`, `lib/quests/quest.dart`) и подписями
///   экранов `/quests` и `/daily`. Каталоги квестов остаются `const` на
///   русском — переводятся в момент показа через `tr(quest.title)`.
library;

/// Строки квестов: каталоги + экраны `/quests` и `/daily`.
const Map<String, String> enQuestsDaily = {
  // ── Экраны ──
  'Квесты': 'Quests',
  'Ежедневные квесты': 'Daily quests',
  'День': 'Day',
  'Неделя': 'Week',
  'Сезон': 'Season',
  'Обновляются каждый день в 00:00.': 'Refresh every day at 00:00.',
  'Обновляются каждый день в 00:00': 'Refresh every day at 00:00',
  'Обновляются раз в неделю.': 'Refresh once a week.',
  'Сезон длится 90 дней.': 'A season lasts 90 days.',
  'Награда получена': 'Reward claimed',
  'Забрать награду': 'Claim reward',
  'Забрать': 'Claim',

  // ── Ежедневные ──
  'Сыграй 3 партии': 'Play 3 games',
  'Сыграй 5 партий': 'Play 5 games',
  'Выиграй партию': 'Win a game',
  'Выиграй 3 партии': 'Win 3 games',
  'Заработай 50 монет': 'Earn 50 coins',

  // ── Недельные ──
  'Выиграй 10 партий': 'Win 10 games',
  'Серия из 5 побед': '5-win streak',
  'Очисти 150 линий': 'Clear 150 lines',
  'Победи Hard-бота 3 раза': 'Beat the Hard bot 3 times',
  'Сыграй 20 партий': 'Play 20 games',

  // ── Сезонные ──
  '25 побед в онлайне': '25 online wins',
  '100 побед за сезон': '100 wins this season',
  'Серия из 10 побед': '10-win streak',
};
