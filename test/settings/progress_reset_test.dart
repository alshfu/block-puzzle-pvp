/// progress_reset_test.dart — регрессия «Сбросить весь прогресс».
///
/// За что отвечает файл:
///   Раньше сброс в настройках пропускал квесты, сезонный пропуск, кастомные
///   темы и их разблокировку, рекорды «Силуэтов»/«Памяти», счётчик запроса
///   оценки и настройки уведомлений. Проверяем, что [ProgressReset.resetAll]
///   чистит всё это (и состояние контроллеров, и ключи хранилища), а также то,
///   что сбрасывалось и раньше.
library;

import 'dart:convert';

import 'package:block_duel/achievements/stats_controller.dart';
import 'package:block_duel/feedback/rating_controller.dart';
import 'package:block_duel/modes/memory_solo/memory_solo_puzzle.dart';
import 'package:block_duel/modes/memory_solo/memory_solo_store.dart';
import 'package:block_duel/modes/puzzle/puzzle_store.dart';
import 'package:block_duel/notifications/notification_prefs.dart';
import 'package:block_duel/notifications/notification_prefs_controller.dart';
import 'package:block_duel/profile/profile_controller.dart';
import 'package:block_duel/progression/season_pass_controller.dart';
import 'package:block_duel/quests/quest.dart';
import 'package:block_duel/quests/quests_controller.dart';
import 'package:block_duel/settings/progress_reset.dart';
import 'package:block_duel/shop/inventory_controller.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/theme/custom_themes_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('полный сброс чистит весь прогресс', () async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.customThemes: '{"themes":[],"equipped":null}',
      PrefKeys.themeBuilderUnlocked: '1',
      PrefKeys.memorySoloBest: jsonEncode({
        MemoryDifficulty.values.first.name: 42,
      }),
      'bd_puzzle_solved': <String>['cat'],
      'bd_puzzle_score_cat': 300,
      'bd_puzzle_time_cat': 55,
      PrefKeys.tutorialDone: '1',
      PrefKeys.profileBackup: 'old-backup',
      PrefKeys.inventory: '{"hint":3}',
    });
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);

    // ── Набираем прогресс во всех подсистемах ──
    final profile = c.read(profileControllerProvider.notifier);
    profile.addXp(400);
    profile.addCoins(250);
    profile.addCrystals(30);
    final oldId = c.read(profileControllerProvider).id;

    c
        .read(statsControllerProvider.notifier)
        .recordOffline(winner: 0, matchClears: 5, maxMulti: 2, bestScore: 90);
    c
        .read(questsControllerProvider.notifier)
        .recordEvent(const QuestEvent(won: true, clears: 12, winStreak: 3));
    final season = c.read(seasonPassControllerProvider.notifier);
    season.addXp(5000);
    season.buyPremium();
    expect(season.claimFree(1), isNotNull);
    final rating = c.read(ratingControllerProvider.notifier);
    rating.recordMatch();
    rating.recordMatch();
    rating.markDismissed();
    final notif = c.read(notificationPrefsControllerProvider.notifier);
    notif.setEnabled(!NotificationPrefs.initial.enabled);

    // Убеждаемся, что прогресс действительно есть (иначе тест ничего не ловит).
    final questsBefore = c.read(questsControllerProvider);
    expect(
      [
        ...questsBefore.weekly.progress.values,
        ...questsBefore.seasonal.progress.values,
      ].any((v) => v > 0),
      isTrue,
    );
    expect(c.read(seasonPassControllerProvider).xp, 5000);
    expect(c.read(customThemesControllerProvider).unlocked, isTrue);
    expect(c.read(puzzleStoreProvider).isSolved('cat'), isTrue);
    expect(
      c.read(memorySoloStoreProvider).best(MemoryDifficulty.values.first),
      42,
    );
    expect(c.read(inventoryControllerProvider.notifier).count('hint'), 3);

    // ── Сброс ──
    c.read(progressResetProvider).resetAll();

    // Профиль и статистика (сбрасывались и раньше).
    final p = c.read(profileControllerProvider);
    expect(p.xp, 0);
    expect(p.coins, 0);
    expect(p.crystals, 0);
    expect(p.coinsSpent, 0);
    expect(p.id, isNotEmpty);
    expect(p.id, isNot(oldId));
    expect(c.read(statsControllerProvider).games, 0);
    expect(c.read(inventoryControllerProvider.notifier).count('hint'), 0);

    // Квесты.
    final quests = c.read(questsControllerProvider);
    expect(quests.weekly.progress.values.every((v) => v == 0), isTrue);
    expect(quests.seasonal.progress.values.every((v) => v == 0), isTrue);
    expect(quests.weekly.claimed, isEmpty);
    expect(quests.seasonal.claimed, isEmpty);

    // Сезонный пропуск.
    final sp = c.read(seasonPassControllerProvider);
    expect(sp.xp, 0);
    expect(sp.premium, isFalse);
    expect(sp.claimedFree, isEmpty);
    expect(prefs.getString(PrefKeys.seasonPass), isNull);

    // Кастомные темы и разблокировка конструктора.
    final themes = c.read(customThemesControllerProvider);
    expect(themes.unlocked, isFalse);
    expect(themes.themes, isEmpty);
    expect(themes.equippedId, isNull);
    expect(prefs.getString(PrefKeys.themeBuilderUnlocked), isNull);
    expect(prefs.getString(PrefKeys.customThemes), isNull);

    // Рекорды режимов.
    expect(c.read(puzzleStoreProvider).solvedIds(), isEmpty);
    expect(c.read(puzzleStoreProvider).bestScore('cat'), 0);
    expect(c.read(puzzleStoreProvider).bestTimeSeconds('cat'), 0);
    expect(
      c.read(memorySoloStoreProvider).best(MemoryDifficulty.values.first),
      0,
    );
    expect(
      prefs.getKeys().where((k) => k.startsWith(puzzleRecordsPrefix)),
      isEmpty,
    );

    // Запрос оценки и уведомления.
    final r = c.read(ratingControllerProvider);
    expect(r.matches, 0);
    expect(r.status, RatingStatus.none);
    expect(prefs.getString(PrefKeys.rating), isNull);
    expect(
      c.read(notificationPrefsControllerProvider).toJson(),
      NotificationPrefs.initial.toJson(),
    );
    expect(prefs.getString(PrefKeys.notifications), isNull);

    // Служебное.
    expect(prefs.getString(PrefKeys.tutorialDone), isNull);
    expect(prefs.getString(PrefKeys.profileBackup), isNull);
  });

  test('состояние после сброса переживает перезапуск', () async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.themeBuilderUnlocked: '1',
    });
    final prefs = await SharedPreferences.getInstance();
    final c1 = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c1.dispose);
    c1.read(seasonPassControllerProvider.notifier).addXp(900);
    c1.read(ratingControllerProvider.notifier).recordMatch();
    c1
        .read(questsControllerProvider.notifier)
        .recordEvent(const QuestEvent(won: true, clears: 4));
    c1.read(progressResetProvider).resetAll();

    final c2 = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(c2.dispose);
    expect(c2.read(seasonPassControllerProvider).xp, 0);
    expect(c2.read(ratingControllerProvider).matches, 0);
    expect(c2.read(customThemesControllerProvider).unlocked, isFalse);
    final q = c2.read(questsControllerProvider);
    expect(q.weekly.progress.values.every((v) => v == 0), isTrue);
    expect(q.seasonal.progress.values.every((v) => v == 0), isTrue);
  });
}
