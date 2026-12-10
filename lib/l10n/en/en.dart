/// en.dart — английский словарь интерфейса (сборка частей).
///
/// За что отвечает файл:
///   Собирает [enTranslations] — словарь «русская строка → английский перевод»
///   из частей по областям приложения. Каждая область лежит в своём файле,
///   чтобы переводы разных экранов правились независимо.
///
/// Как добавить перевод: найди файл области (или создай новый и подключи его
/// здесь), добавь запись `'Русская строка': 'English text'`. Плейсхолдеры
/// `{имя}` в ключе и значении должны совпадать.
library;

import 'achievements.dart';
import 'common.dart';
import 'game.dart';
import 'game_input.dart';
import 'menu_setup.dart';
import 'modes.dart';
import 'online_ui.dart';
import 'profile_stats.dart';
import 'puzzle.dart';
import 'quests_daily.dart';
import 'settings_misc.dart';
import 'shop.dart';
import 'themes.dart';
import 'tutorial_progression.dart';
import 'widgets.dart';

/// Полный английский словарь. Одинаковый ключ в двух частях — ошибка
/// (ловит тест `test/l10n/dictionary_test.dart`).
final Map<String, String> enTranslations = {
  for (final part in enParts) ...part,
};

/// Части словаря по областям (для теста на дубли ключей).
const List<Map<String, String>> enParts = [
  enCommon,
  enModes,
  enMenuSetup,
  enProfileStats,
  enOnlineUi,
  enWidgets,
  enThemes,
  enAchievements,
  enQuestsDaily,
  enShop,
  enTutorialProgression,
  enSettingsMisc,
  enPuzzle,
  enGameInput,
  enGame,
];
