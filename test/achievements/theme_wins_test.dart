/// theme_wins_test.dart — регрессия тематических онлайн-ачивок.
///
/// За что отвечает файл:
///   Ачивки `on_th_neutral/candy/night` («10 онлайн-побед в этой теме») раньше
///   получали ОБЩЕЕ число онлайн-побед, а `on_th_all3_w` («победи во всех 3
///   темах») — число сыгранных тем. Проверяем, что теперь считаются победы по
///   темам ([Stats.onlineWinsByTheme]), что счётчик ведётся и сохраняется, а
///   старые данные без него читаются как нули.
library;

import 'dart:convert';

import 'package:block_duel/achievements/achievement.dart';
import 'package:block_duel/achievements/engine.dart';
import 'package:block_duel/achievements/stats_controller.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

OnlineMatchInfo _match({required bool won, required String themeId}) =>
    OnlineMatchInfo(
      won: won,
      drew: false,
      scoreGap: won ? 5 : -5,
      opponentScore: 20,
      turnCount: 40,
      maxMultiClear: 0,
      bestCombo: 0,
      themeId: themeId,
      opponentId: 'op',
    );

Future<ProviderContainer> _container([
  Map<String, Object> values = const {},
]) async {
  SharedPreferences.setMockInitialValues({...values});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  return c;
}

Stats _record(
  StatsController ctrl, {
  required bool won,
  required String theme,
}) => ctrl.recordOnline(
  won: won,
  drew: false,
  matchClears: 0,
  perfects: 0,
  maxMultiClear: 0,
  bestCombo: 0,
  turnCount: 10,
  themeId: theme,
  opponentId: 'op',
  today: '2026-06-09',
);

void main() {
  group('движок', () {
    test('«10 побед в теме» считает победы в ЭТОЙ теме, а не все', () {
      // 50 онлайн-побед всего, но в candy — только 3.
      const stats = Stats(
        onlineGames: 60,
        onlineWins: 50,
        onlineWinsByTheme: {'neutral': 47, 'candy': 3},
        onlineThemesPlayed: ['neutral', 'candy'],
      );
      final r = processOnlineMatch(
        {},
        stats,
        _match(won: true, themeId: 'candy'),
        1000,
      );
      expect(r.progress['on_th_candy']!.unlocked, isFalse);
      expect(r.progress['on_th_candy']!.current, 3);
      expect(r.progress['on_th_neutral']!.unlocked, isTrue);
      expect(r.progress['on_th_night']!.current, 0);
    });

    test('10 побед в теме → разблокировка', () {
      const stats = Stats(
        onlineGames: 10,
        onlineWins: 10,
        onlineWinsByTheme: {'night': 10},
        onlineThemesPlayed: ['night'],
      );
      final r = processOnlineMatch(
        {},
        stats,
        _match(won: true, themeId: 'night'),
        1000,
      );
      expect(r.progress['on_th_night']!.unlocked, isTrue);
      expect(r.unlocked.map((d) => d.id), contains('on_th_night'));
    });

    test('«победи во всех 3 темах» считает темы с победой, а не сыгранные', () {
      // Сыграны все три темы, но победы — только в одной.
      const stats = Stats(
        onlineGames: 5,
        onlineWins: 2,
        onlineWinsByTheme: {'neutral': 2},
        onlineThemesPlayed: ['neutral', 'candy', 'night'],
      );
      final r = processOnlineMatch(
        {},
        stats,
        _match(won: true, themeId: 'neutral'),
        1000,
      );
      expect(r.progress['on_th_all3']!.unlocked, isTrue); // сыграны все 3
      expect(r.progress['on_th_all3_w']!.unlocked, isFalse);
      expect(r.progress['on_th_all3_w']!.current, 1);
    });

    test('победы во всех трёх темах → on_th_all3_w', () {
      const stats = Stats(
        onlineGames: 3,
        onlineWins: 3,
        onlineWinsByTheme: {'neutral': 1, 'candy': 1, 'night': 1},
        onlineThemesPlayed: ['neutral', 'candy', 'night'],
      );
      final r = processOnlineMatch(
        {},
        stats,
        _match(won: true, themeId: 'night'),
        1000,
      );
      expect(r.progress['on_th_all3_w']!.unlocked, isTrue);
    });
  });

  group('статистика', () {
    test('победы по темам ведутся и сохраняются', () async {
      final c = await _container();
      final ctrl = c.read(statsControllerProvider.notifier);
      _record(ctrl, won: true, theme: 'candy');
      _record(ctrl, won: false, theme: 'candy'); // поражение — не в счёт
      _record(ctrl, won: true, theme: 'candy');
      final s = _record(ctrl, won: true, theme: 'night');
      expect(s.onlineWinsByTheme, {'candy': 2, 'night': 1});
      expect(s.onlineWins, 3);

      final back = Stats.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(back.onlineWinsByTheme, {'candy': 2, 'night': 1});
    });

    test('старые данные без счётчика → нули, прочее не теряется', () async {
      final legacy = const Stats(onlineGames: 12, onlineWins: 9).toJson()
        ..remove('onlineWinsByTheme');
      final c = await _container({PrefKeys.stats: jsonEncode(legacy)});
      final s = c.read(statsControllerProvider);
      expect(s.onlineWins, 9);
      expect(s.onlineWinsByTheme, isEmpty);
    });
  });
}
