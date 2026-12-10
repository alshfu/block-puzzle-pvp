/// sync_regression_test.dart — регрессии облачной синхронизации.
///
/// За что отвечает файл:
///   1) пользователь УЖЕ вошёл к моменту создания [SyncController] — облако
///      должно быть подтянуто и слито ДО любого push (раньше pull шёл только на
///      переходе «не вошёл → вошёл», и локальный профиль затирал облачный);
///   2) пока pull не удался, локальные изменения не пушатся (повторяется pull);
///   3) [mergeProfiles] не «возвращает» потраченную валюту при входе на
///      устройстве со старым балансом.
library;

import 'package:block_duel/auth/auth_controller.dart';
import 'package:block_duel/auth/cloud_repo.dart';
import 'package:block_duel/auth/cloud_snapshot.dart';
import 'package:block_duel/auth/sync_controller.dart';
import 'package:block_duel/profile/profile.dart';
import 'package:block_duel/profile/profile_controller.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Облако в памяти; может «падать» на fetch заданное число раз.
class _Repo implements CloudRepo {
  _Repo({this.stored, this.failFetches = 0});

  Map<String, dynamic>? stored;
  int failFetches;
  int fetchCount = 0;
  final List<Map<String, dynamic>> saves = [];

  @override
  bool get available => true;

  @override
  Future<Map<String, dynamic>?> fetch(String uid) async {
    fetchCount++;
    if (failFetches > 0) {
      failFetches--;
      throw StateError('network down');
    }
    return stored;
  }

  @override
  Future<void> save(String uid, Map<String, dynamic> data) async {
    stored = data;
    saves.add(data);
  }
}

/// Auth, в котором пользователь вошёл ещё до первого чтения sync-провайдера.
class _SignedInAuth extends AuthController {
  @override
  AuthState build() =>
      const AuthState(available: true, user: AuthUser(uid: 'u1'));
}

Future<ProviderContainer> _container(_Repo repo) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      cloudRepoProvider.overrideWithValue(repo),
      authControllerProvider.overrideWith(_SignedInAuth.new),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Profile _profileOf(Map<String, dynamic> doc) =>
    Profile.fromJson((doc['profile'] as Map).cast<String, dynamic>());

void main() {
  group('pull при старте, когда уже вошли', () {
    test('облако подтягивается и сливается до первого push', () async {
      final repo = _Repo(
        stored: CloudSnapshot(
          profile: Profile.initial.copyWith(xp: 900, gamesPlayed: 40, id: 'c'),
          achievements: const {'first_blood'},
          updatedAt: 1,
        ).toJson(),
      );
      final c = await _container(repo);

      c.read(syncControllerProvider); // сборка контроллера
      await Future<void>.delayed(Duration.zero);

      expect(repo.fetchCount, 1);
      expect(c.read(profileControllerProvider).xp, 900);
      expect(c.read(profileControllerProvider).gamesPlayed, 40);
      // Ни одна запись в облако не понизила облачный прогресс.
      expect(repo.saves, isNotEmpty);
      for (final doc in repo.saves) {
        expect(_profileOf(doc).xp, 900);
        expect(doc['achievements'], contains('first_blood'));
      }
      expect(c.read(syncControllerProvider), SyncStatus.synced);
    });

    test(
      'pull не удался → локальное изменение НЕ пушится, pull повторяется',
      () async {
        final repo = _Repo(
          stored: CloudSnapshot(
            profile: Profile.initial.copyWith(xp: 900, id: 'c'),
            updatedAt: 1,
          ).toJson(),
          failFetches: 1,
        );
        final c = await _container(repo);
        fakeAsync((async) {
          c.read(syncControllerProvider);
          async.flushMicrotasks();
          expect(c.read(syncControllerProvider), SyncStatus.error);
          expect(repo.saves, isEmpty);

          // Локальное изменение устаревшего профиля (xp 0 → небольшой прирост).
          c.read(profileControllerProvider.notifier).addXp(10);
          async.elapse(const Duration(seconds: 2));
          async.flushMicrotasks();

          expect(repo.fetchCount, 2, reason: 'вместо push — повторный pull');
          expect(c.read(profileControllerProvider).xp, 900);
          for (final doc in repo.saves) {
            expect(_profileOf(doc).xp, 900, reason: 'облако не затёрто');
          }
        });
      },
    );
  });

  group('mergeProfiles: тратимая валюта', () {
    test('трата на устройстве A не возвращается на устройстве B', () {
      // Общая точка: 100 монет, 20 кристаллов.
      final base = Profile.initial.copyWith(coins: 100, crystals: 20);
      // A потратил 60 монет и 15 кристаллов → это уже в облаке.
      final cloud = base.copyWith(
        coins: 40,
        coinsSpent: 60,
        crystals: 5,
        crystalsSpent: 15,
      );
      // B входит со старым балансом.
      final merged = mergeProfiles(base, cloud);
      expect(merged.coins, 40);
      expect(merged.crystals, 5);
      expect(merged.coinsSpent, 60);
      expect(merged.crystalsSpent, 15);
      // Симметрично: локально потратили, в облаке старое.
      final merged2 = mergeProfiles(cloud, base);
      expect(merged2.coins, 40);
      expect(merged2.crystals, 5);
    });

    test('заработок одной стороны и трата другой учитываются оба', () {
      // Облако: потратили 30 из 100. Локально: с тех же 100 заработали ещё 50.
      final cloud = Profile.initial.copyWith(coins: 70, coinsSpent: 30);
      final local = Profile.initial.copyWith(coins: 150);
      expect(mergeProfiles(local, cloud).coins, 120);
    });

    test('старые данные без счётчиков — прежнее поведение (максимум)', () {
      final local = Profile.initial.copyWith(coins: 10, crystals: 7);
      final cloud = Profile.initial.copyWith(coins: 25, crystals: 3);
      final merged = mergeProfiles(local, cloud);
      expect(merged.coins, 25);
      expect(merged.crystals, 7);
    });

    test('монотонный прогресс по-прежнему сливается максимумом', () {
      final local = Profile.initial.copyWith(xp: 300, wins: 2, gamesPlayed: 9);
      final cloud = Profile.initial.copyWith(xp: 120, wins: 5, gamesPlayed: 6);
      final merged = mergeProfiles(local, cloud);
      expect(merged.xp, 300);
      expect(merged.wins, 5);
      expect(merged.gamesPlayed, 9);
    });

    test('счётчики потраченного переживают round-trip документа', () {
      final snap = CloudSnapshot(
        profile: Profile.initial.copyWith(coinsSpent: 12, crystalsSpent: 4),
      );
      final back = CloudSnapshot.fromJson(snap.toJson()).profile!;
      expect(back.coinsSpent, 12);
      expect(back.crystalsSpent, 4);
    });
  });
}
