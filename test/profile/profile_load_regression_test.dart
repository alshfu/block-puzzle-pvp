/// profile_load_regression_test.dart — регрессии загрузки профиля.
///
/// За что отвечает файл:
///   Профиль с одним полем «не того типа» раньше молча заменялся на
///   `Profile.initial` с новым UUID и сразу перезаписывался — терялся весь
///   прогресс и онлайн-идентичность. Проверяем: [Profile.fromJson] терпим к
///   num/double/строке/мусору; невосстановимое значение перед сбросом
///   копируется в [PrefKeys.profileBackup]; траты ведут счётчики потраченного.
library;

import 'dart:convert';

import 'package:block_duel/profile/profile.dart';
import 'package:block_duel/profile/profile_controller.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(ProviderContainer, SharedPreferences)> _container(
  Map<String, Object> values,
) async {
  SharedPreferences.setMockInitialValues(values);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  return (c, prefs);
}

void main() {
  group('Profile.fromJson терпим к типам', () {
    test('double и строки-числа читаются как int', () {
      final p = Profile.fromJson({
        'nick': 'Аня',
        'avatar': 'fox',
        'xp': 1250.0,
        'coins': '300',
        'gamesPlayed': 12.9,
        'wins': 7,
        'id': 'stable-id',
        'crystals': 4.0,
      });
      expect(p.xp, 1250);
      expect(p.coins, 300);
      expect(p.gamesPlayed, 12);
      expect(p.wins, 7);
      expect(p.crystals, 4);
      expect(p.id, 'stable-id');
    });

    test('поле неверного типа → дефолт, остальные сохраняются', () {
      final p = Profile.fromJson({
        'nick': 42,
        'avatar': null,
        'xp': 'мусор',
        'coins': [1, 2],
        'wins': {'a': 1},
        'gamesPlayed': 5,
        'id': 'keep-me',
        'onlineWins': -3,
      });
      expect(p.nick, Profile.initial.nick);
      expect(p.avatar, Profile.initial.avatar);
      expect(p.xp, 0);
      expect(p.coins, 0);
      expect(p.wins, 0);
      expect(p.gamesPlayed, 5);
      expect(p.id, 'keep-me');
      expect(p.onlineWins, 0);
    });

    test('пустой объект → initial', () {
      final p = Profile.fromJson({});
      expect(p.nick, Profile.initial.nick);
      expect(p.xp, 0);
      expect(p.coinsSpent, 0);
    });
  });

  group('ProfileController.build', () {
    test('одно битое поле не стирает прогресс и id', () async {
      final (c, prefs) = await _container({
        PrefKeys.profile: jsonEncode({
          'nick': 'Аня',
          'avatar': 'fox',
          'xp': 5000.0, // double вместо int — раньше ронял разбор
          'coins': 'сломано',
          'gamesPlayed': 80,
          'wins': 41,
          'id': 'online-identity',
        }),
      });
      final p = c.read(profileControllerProvider);
      expect(p.id, 'online-identity');
      expect(p.xp, 5000);
      expect(p.gamesPlayed, 80);
      expect(p.wins, 41);
      expect(p.nick, 'Аня');
      expect(prefs.getString(PrefKeys.profileBackup), isNull);
    });

    test('невосстановимое значение сохраняется в резервный ключ', () async {
      const raw = '{"nick":"Аня","xp":50'; // оборванный JSON
      final (c, prefs) = await _container({PrefKeys.profile: raw});
      final p = c.read(profileControllerProvider);
      expect(p.xp, 0);
      expect(p.id, isNotEmpty);
      expect(prefs.getString(PrefKeys.profileBackup), raw);
    });

    test('не-объект (JSON-массив) тоже уходит в резервную копию', () async {
      const raw = '[1,2,3]';
      final (c, prefs) = await _container({PrefKeys.profile: raw});
      c.read(profileControllerProvider);
      expect(prefs.getString(PrefKeys.profileBackup), raw);
    });
  });

  test('траты наращивают счётчики потраченного', () async {
    final (c, _) = await _container({});
    final ctrl = c.read(profileControllerProvider.notifier);
    ctrl.addCoins(100);
    ctrl.addCrystals(50);
    expect(ctrl.spendCoins(30), isTrue);
    expect(ctrl.spendCrystals(20), isTrue);
    expect(ctrl.spendCoins(1000), isFalse); // не хватило — не считается
    ctrl.addCrystals(-10); // трата «отрицательным начислением»
    final p = c.read(profileControllerProvider);
    expect(p.coins, 70);
    expect(p.coinsSpent, 30);
    expect(p.crystals, 20);
    expect(p.crystalsSpent, 30);
    // И переживают сериализацию.
    final back = Profile.fromJson(p.toJson());
    expect(back.coinsSpent, 30);
    expect(back.crystalsSpent, 30);
  });
}
