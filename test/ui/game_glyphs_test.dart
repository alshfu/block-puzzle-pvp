/// game_glyphs_test.dart — сторож «в UI нет emoji-иконок» (подготовка к Steam).
///
/// За что отвечает файл:
///   1. Каждый emoji-ключ из Model-данных (достижения, квесты недели/сезона,
///      ежедневные задания, скины, power-ups, реестр режимов) имеет СВОЮ запись
///      в `glyphIcons` — не фолбэк. Добавил достижение с новым emoji и забыл
///      иконку → тест падает и называет ключ.
///   2. Таблица не выродилась в пару одинаковых значков (различимость плиток).
///   3. `GameGlyph` / `AvatarView` рисуют [Icon], а не emoji-текст.
///   4. Экран достижений (все ~120 плиток) и тост достижения не содержат ни
///      одного [Text] / [RichText] с emoji-пиктограммой.
///
/// reduceMotion:true — чтобы фоновый декор не держал Ticker и pumpAndSettle
/// сходился (как в `stats_screen_test.dart`).
library;

import 'package:block_duel/achievements/definitions.dart';
import 'package:block_duel/daily/daily.dart';
import 'package:block_duel/modes/game_mode_descriptor.dart';
import 'package:block_duel/quests/quest.dart';
import 'package:block_duel/shop/powerups.dart';
import 'package:block_duel/shop/skins.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/decor/toast_stack.dart';
import 'package:block_duel/ui/design_tokens.dart';
import 'package:block_duel/ui/icons/game_glyphs.dart';
import 'package:block_duel/ui/icons/game_icons.dart';
import 'package:block_duel/ui/screens/achievements_screen.dart';
import 'package:block_duel/ui/widgets/avatar_view.dart';
import 'package:block_duel/ui/widgets/game_glyph.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Все emoji-ключи из данных: «источник → ключ».
Map<String, String> _dataGlyphs() => {
  for (final a in achievementDefinitions) 'achievement ${a.id}': a.icon,
  for (final q in weeklyPool) 'weekly quest ${q.id}': q.icon,
  for (final q in seasonalPool) 'seasonal quest ${q.id}': q.icon,
  for (final q in dailyPool) 'daily quest ${q.id}': q.icon,
  for (final s in skinDefs) 'skin ${s.id}': s.icon,
  for (final p in powerupDefs) 'powerup ${p.id}': p.icon,
  for (final m in gameModes) 'mode ${m.id}': m.icon,
};

/// Все строки, реально отрисованные текстом (Text и RichText/EditableText).
Iterable<String> _renderedTexts(WidgetTester tester) => tester
    .widgetList<RichText>(find.byType(RichText))
    .map((w) => w.text.toPlainText());

void main() {
  test('каждый emoji-ключ из данных имеет собственную иконку', () {
    final data = _dataGlyphs();
    expect(data.length, greaterThan(140), reason: 'данные не подхватились');
    final missing = [
      for (final e in data.entries)
        if (glyphIconOrNull(e.value) == null) '${e.key}: "${e.value}"',
    ];
    expect(
      missing,
      isEmpty,
      reason: 'добавь эти ключи в glyphIcons (lib/ui/icons/game_glyphs.dart)',
    );
    for (final e in data.entries) {
      expect(glyphIcon(e.value), isNot(glyphFallbackIcon), reason: e.key);
    }
  });

  test('ключи таблицы нормализованы, фолбэк в неё не входит', () {
    for (final k in glyphIcons.keys) {
      expect(normalizeGlyphKey(k), k, reason: 'ключ "$k" содержит U+FE0F');
    }
    expect(glyphIcons.values, isNot(contains(glyphFallbackIcon)));
    expect(glyphIcon('⚔️'), glyphIcon('⚔'));
    expect(glyphIcon('нет такого'), glyphFallbackIcon);
    expect(glyphIconOrNull(''), isNull);
  });

  test('достижения остаются различимыми: много разных иконок', () {
    final keys = {
      for (final a in achievementDefinitions) normalizeGlyphKey(a.icon),
    };
    final icons = {for (final k in keys) glyphIcon(k)};
    // Допускаем единичные совпадения, но не «всё в два-три значка».
    expect(icons.length, greaterThanOrEqualTo(keys.length - 3));
  });

  test('isPictographic отличает emoji от типографики', () {
    for (final a in achievementDefinitions) {
      expect(isPictographic(a.icon), isTrue, reason: a.id);
    }
    for (final s in ['Серия побед ×3', '5 шагов · награда', 'a → b', '✓ ок']) {
      expect(isPictographic(s), isFalse, reason: s);
    }
  });

  testWidgets('GameGlyph и AvatarView рисуют Icon, а не текст', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Row(
          children: [
            GameGlyph('🏆', size: 20),
            GameGlyph('неизвестно'),
            AvatarView(value: 'robot'),
            AvatarView(value: '🙂'),
            AvatarView(value: '🦄'),
          ],
        ),
      ),
    );
    final icons = tester.widgetList<Icon>(find.byType(Icon)).toList();
    expect(icons.map((i) => i.icon), [
      Icons.emoji_events,
      glyphFallbackIcon,
      avatarIcon('robot'),
      Icons.sentiment_satisfied,
      Icons.person,
    ]);
    expect(icons.first.size, 20);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('экран достижений: ни одного emoji-текста', (tester) async {
    // Высокое окно — чтобы ленивый список отрисовал все ~120 плиток сразу.
    tester.view.physicalSize = const Size(900, 14000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'bd_settings': '{"soundOn":false,"musicOn":false,"reduceMotion":true}',
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: ThemeData(extensions: [blockDuelThemes[ThemeId.neutral]!]),
          home: const AchievementsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Все нескрытые достижения на экране и нарисованы через GameGlyph.
    final visible = achievementDefinitions.where((a) => !a.hidden).length;
    expect(find.byType(GameGlyph), findsNWidgets(visible));

    final texts = _renderedTexts(tester).toList();
    expect(texts, isNotEmpty);
    expect(texts.where(isPictographic), isEmpty);
  });

  testWidgets('тост достижения: иконка вместо emoji-текста', (tester) async {
    final def = achievementDefinitions.first;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [blockDuelThemes[ThemeId.neutral]!]),
        home: Scaffold(
          body: ToastStack(
            theme: blockDuelThemes[ThemeId.neutral]!,
            toasts: [def],
            onDismiss: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(GameGlyph), findsOneWidget);
    expect(_renderedTexts(tester).where(isPictographic), isEmpty);
    // Дать тосту отработать автоскрытие, чтобы не осталось висящих таймеров.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
