/// game_glyphs.dart — emoji-ключ из данных → векторная Material-иконка (View).
///
/// За что отвечает файл:
///   В Model-данных (достижения, квесты, ежедневные задания, скины, power-ups,
///   реестр режимов) поле `icon` исторически хранит emoji-строку (порт TS 1:1).
///   Рисовать её через `Text` нельзя: глиф берётся из системного emoji-шрифта,
///   поэтому выглядит по-разному на каждой ОС, а на Linux / Steam Deck может
///   превратиться в пустые квадраты. Здесь emoji трактуется как СТАБИЛЬНЫЙ КЛЮЧ
///   и переводится в [IconData] из шрифта Material Icons, который бандлится с
///   приложением (`uses-material-design: true`) и одинаков на всех платформах.
///
/// Ключевые сущности:
///   [glyphIcons]        — таблица «emoji-ключ → иконка» (единый источник правды);
///   [glyphFallbackIcon] — нейтральная иконка для неизвестного ключа;
///   [normalizeGlyphKey] — убирает variation selector U+FE0F, чтобы `⚔️` и `⚔`
///                         были одним ключом;
///   [glyphIconOrNull]   — иконка по ключу либо `null` (для тестов-сторожей и
///                         мест, где нужен собственный фолбэк);
///   [glyphIcon]         — иконка по ключу с фолбэком [glyphFallbackIcon];
///   [isPictographic]    — содержит ли строка emoji-пиктограмму (сторож тестов
///                         «в UI нет emoji-текста»).
///
/// Как добавить новую иконку: при появлении в данных нового emoji добавь строку
/// в [glyphIcons] — иначе упадёт `test/ui/game_glyphs_test.dart`. Данные (Model)
/// Flutter не импортируют и остаются как есть.
library;

import 'package:flutter/material.dart';

/// Нейтральная иконка для неизвестного emoji-ключа.
const IconData glyphFallbackIcon = Icons.category_outlined;

/// Таблица «emoji-ключ (без U+FE0F) → Material-иконка».
///
/// Разные ключи могут делить иконку, но близкие по смыслу группы разведены
/// (звёзды, календари, медали, повторы), чтобы плитки оставались различимыми.
const Map<String, IconData> glyphIcons = {
  // ── Победы, награды, ранги ──
  '🏆': Icons.emoji_events,
  '👑': Icons.workspace_premium,
  '🥇': Icons.looks_one,
  '🏅': Icons.military_tech_outlined,
  '🎖': Icons.military_tech,
  '💯': Icons.verified,
  '🛡': Icons.shield,
  '⚔': Icons.sports_kabaddi,
  '🤺': Icons.sports_martial_arts,
  '💪': Icons.fitness_center,
  '🦾': Icons.precision_manufacturing,
  '🏛': Icons.account_balance,
  '🏰': Icons.castle,
  '🎓': Icons.school,

  // ── Огонь, энергия, скорость ──
  '🔥': Icons.local_fire_department,
  '⚡': Icons.bolt,
  '💥': Icons.new_releases,
  '☄': Icons.flare,
  '🌋': Icons.volcano,
  '🌪': Icons.tornado,
  '🌀': Icons.cyclone,
  '🚀': Icons.rocket_launch,
  '🏃': Icons.directions_run,
  '💣': Icons.crisis_alert,
  '💢': Icons.sentiment_very_dissatisfied,

  // ── Звёзды, блеск, драгоценности ──
  '✨': Icons.auto_awesome,
  '🌟': Icons.star,
  '💫': Icons.stars,
  '✴': Icons.star_outline,
  '💎': Icons.diamond,
  '💠': Icons.diamond_outlined,
  '🔷': Icons.hexagon,
  '🪙': Icons.monetization_on_outlined,
  '🩸': Icons.water_drop,
  '🧊': Icons.ac_unit,

  // ── Игра, блоки, режимы ──
  '🎮': Icons.sports_esports,
  '🕹': Icons.videogame_asset,
  '🧱': Icons.grid_view,
  '🟧': Icons.square_rounded,
  '🟦': Icons.square_rounded,
  '🎯': Icons.track_changes,
  '🎰': Icons.casino,
  '🃏': Icons.style,
  '🎬': Icons.movie,
  '📺': Icons.live_tv,
  '🍬': Icons.icecream,
  '🔫': Icons.adjust,
  '💡': Icons.lightbulb,

  // ── Ум, мастерство, магия ──
  '🧠': Icons.psychology,
  '🧙': Icons.auto_fix_high,
  '🎩': Icons.auto_fix_normal,
  '🧘': Icons.self_improvement,
  '🕵': Icons.policy,
  '🤏': Icons.pinch,
  '📐': Icons.square_foot,
  '📏': Icons.straighten,
  '🪓': Icons.carpenter,

  // ── Очистка ──
  '🧹': Icons.cleaning_services,
  '🧽': Icons.soap,

  // ── Повторы, рост, статистика ──
  '🔁': Icons.repeat,
  '🔄': Icons.sync,
  '♾': Icons.all_inclusive,
  '⛓': Icons.link,
  '📈': Icons.trending_up,
  '📊': Icons.bar_chart,
  '↔': Icons.swap_horiz,
  '↕': Icons.swap_vert,
  '🛣': Icons.route,

  // ── Люди, соперники, онлайн ──
  '🌐': Icons.public,
  '🤝': Icons.handshake,
  '👥': Icons.people_alt,
  '👤': Icons.person,
  '🙂': Icons.sentiment_satisfied,
  '🤖': Icons.smart_toy,
  '🏙': Icons.location_city,
  '🌆': Icons.apartment,
  '🎭': Icons.theater_comedy,
  '🏳': Icons.flag_outlined,

  // ── Существа и «страшилки» ──
  '🦅': Icons.flutter_dash,
  '🐉': Icons.whatshot,
  '🐲': Icons.whatshot_outlined,
  '🐺': Icons.pets,
  '🐱': Icons.pets,
  '💀': Icons.dangerous,
  '👹': Icons.mood_bad,
  '👻': Icons.visibility_off,

  // ── Время, календарь, темы оформления ──
  '⏳': Icons.hourglass_bottom,
  '⏱': Icons.timer_outlined,
  '📅': Icons.calendar_today,
  '🗓': Icons.calendar_month,
  '📆': Icons.event,
  '🌅': Icons.wb_twilight,
  '🌙': Icons.nightlight_round,
  '🎨': Icons.palette,
  '🌈': Icons.looks,
};

/// Нормализует emoji-ключ: убирает variation selector U+FE0F и пробелы по краям.
String normalizeGlyphKey(String key) => key.replaceAll('️', '').trim();

/// Иконка по emoji-ключу либо `null`, если ключ не описан в [glyphIcons].
IconData? glyphIconOrNull(String key) => glyphIcons[normalizeGlyphKey(key)];

/// Иконка по emoji-ключу; неизвестный ключ → [glyphFallbackIcon].
IconData glyphIcon(String key) => glyphIconOrNull(key) ?? glyphFallbackIcon;

/// Содержит ли [text] emoji-пиктограмму (символ, который рисуется системным
/// emoji-шрифтом, а не бандленными текстовыми шрифтами). Типографика вроде
/// `×`, `·`, `—`, `→`, `✓` пиктограммой НЕ считается.
bool isPictographic(String text) {
  for (final rune in text.runes) {
    if (rune == 0x2713 || rune == 0x2714) continue; // ✓ ✔ — типографика
    final emoji =
        (rune >= 0x1F000 && rune <= 0x1FAFF) || // основной emoji-блок
        (rune >= 0x2600 && rune <= 0x27BF) || // символы и дингбаты
        (rune >= 0x2B00 && rune <= 0x2BFF) || // звёзды/квадраты
        (rune >= 0x2300 && rune <= 0x23FF) || // часы/техника (⏱ ⏳)
        rune == 0xFE0F || // variation selector: «рисуй как emoji»
        rune == 0x200D; // zero-width joiner
    if (emoji) return true;
  }
  return false;
}
