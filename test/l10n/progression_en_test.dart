/// progression_en_test.dart — английский язык на экранах прогрессии.
///
/// За что отвечает файл:
///   Проверяет перевод области «данные и прогрессия»: достижения, квесты,
///   ежедневные задания, магазин, сезонный пропуск, обучение.
///
/// Тесты:
///   - у каждой строки `const`-каталогов (достижения, квесты, power-ups,
///     скины, шаги обучения, реестр режимов) есть английский перевод;
///   - на экранах `/achievements`, `/quests`, `/daily`, `/shop`, `/season`,
///     `/tutorial` при языке `en` ни один видимый `Text`/`RichText` не
///     содержит кириллицы (вкладки квестов и магазина пролистываются);
///   - подсказки обучения, собранные во ViewModel, переводятся.
library;

import 'package:block_duel/achievements/definitions.dart';
import 'package:block_duel/daily/daily.dart';
import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/modes/game_mode_descriptor.dart';
import 'package:block_duel/quests/quest.dart';
import 'package:block_duel/shop/powerups.dart';
import 'package:block_duel/shop/skins.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/tutorial/tutorial_steps.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');

/// Настройки с английским языком (без звука и декоративных анимаций).
const String _englishSettings =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

/// Тексты на экране, в которых осталась кириллица.
List<String> _cyrillicTexts(WidgetTester tester) {
  final found = <String>{};
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    final s = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    final s = w.text.toPlainText();
    if (_cyrillic.hasMatch(s)) found.add(s);
  }
  return found.toList();
}

/// Открывает [route] на английском.
Future<void> _pumpEnglish(WidgetTester tester, String route) => pumpApp(
  tester,
  route: route,
  prefsValues: {PrefKeys.settings: _englishSettings},
);

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  test('каталоги: у каждой русской строки есть английский перевод', () {
    final strings = <String>[
      for (final a in achievementDefinitions) ...[a.title, a.description],
      for (final q in dailyPool) q.title,
      for (final q in weeklyPool) q.title,
      for (final q in seasonalPool) q.title,
      for (final p in powerupDefs) ...[p.name, p.description, p.hint],
      for (final s in skinDefs) ...[s.name, s.description],
      for (final s in tutorialSteps) ...[s.title, s.description, s.hint],
      for (final m in gameModes) ...[m.title, m.subtitle],
    ];
    final missing = [
      for (final s in strings)
        // Строки без кириллицы («1100 ELO», «Memory Duel») перевода не требуют.
        if (_cyrillic.hasMatch(s) && translationFor(s, AppLanguage.en) == null)
          s,
    ];
    expect(missing, isEmpty, reason: 'нет перевода: ${missing.join(' | ')}');
  });

  for (final route in const [
    '/achievements',
    '/daily',
    '/season',
    '/tutorial',
  ]) {
    testWidgets('en: на экране $route нет русского текста', (tester) async {
      await _pumpEnglish(tester, route);
      expect(currentLanguage, AppLanguage.en);
      expect(find.byType(Text), findsWidgets);
      expect(_cyrillicTexts(tester), isEmpty);
      await disposeApp(tester);
    });
  }

  testWidgets('en: достижения переведены по всему списку', (tester) async {
    await _pumpEnglish(tester, '/achievements');
    expect(find.text('First Blood'), findsOneWidget);
    // Прокручиваем длинный список: ленивые плитки строятся по мере показа.
    final list = find.byType(Scrollable).first;
    for (int i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, -1500));
      await settle(tester, 2);
      expect(_cyrillicTexts(tester), isEmpty);
    }
    await disposeApp(tester);
  });

  testWidgets('en: квесты — вкладки День/Неделя/Сезон без русского текста', (
    tester,
  ) async {
    await _pumpEnglish(tester, '/quests');
    expect(find.text('Quests'), findsOneWidget);
    expect(_cyrillicTexts(tester), isEmpty);
    for (final tab in const ['Week', 'Season']) {
      await tester.tap(find.text(tab));
      await settle(tester, 6);
      expect(_cyrillicTexts(tester), isEmpty, reason: 'вкладка $tab');
    }
    await disposeApp(tester);
  });

  testWidgets('en: магазин — вкладки бонусов и скинов без русского текста', (
    tester,
  ) async {
    await _pumpEnglish(tester, '/shop');
    expect(find.text('Shop'), findsOneWidget);
    expect(find.text('Hint'), findsOneWidget);
    expect(_cyrillicTexts(tester), isEmpty);
    await tester.tap(find.text('Skins'));
    await settle(tester);
    expect(find.text('Gems'), findsOneWidget);
    expect(_cyrillicTexts(tester), isEmpty);
    // Вкладка пакетов кристаллов есть не на всех платформах (в Steam скрыта).
    final crystals = find.text('Crystals');
    if (crystals.evaluate().isNotEmpty) {
      await tester.tap(crystals.first);
      await settle(tester);
      expect(_cyrillicTexts(tester), isEmpty);
    }
    await disposeApp(tester);
  });

  testWidgets('en: обучение показывает переведённые шаг и подсказку', (
    tester,
  ) async {
    await _pumpEnglish(tester, '/tutorial');
    expect(find.text('Step 1 · Place a piece'), findsOneWidget);
    expect(find.text('select a piece and place it'), findsOneWidget);
    await disposeApp(tester);
  });
}
