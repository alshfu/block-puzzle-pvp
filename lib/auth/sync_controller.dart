/// sync_controller.dart — синхронизация прогресса с Firestore (ViewModel/сервис).
///
/// За что отвечает файл:
///   При входе пользователя тянет документ `users/{uid}`, сливает его с
///   локальным состоянием ([mergeProfiles] + объединение ачивок + настройки из
///   облака) и пишет результат обратно; при последующих изменениях профиля/
///   ачивок/настроек делает debounced-push. Если Firebase не поднят или юзер не
///   вошёл — ничего не делает. Единственное место с `cloud_firestore`.
///
/// Инвариант «сначала pull, потом push»:
///   локальное состояние НИКОГДА не пишется в облако, пока для текущего uid не
///   прошёл успешный pull+merge ([SyncController._seededUid]). Это касается и
///   случая, когда пользователь УЖЕ вошёл к моменту создания контроллера
///   (восстановленная сессия Firebase): раньше pull шёл только на переходе
///   «не вошёл → вошёл», и первое локальное изменение затирало более свежие
///   облачные данные устаревшим локальным профилем. Если pull упал (сеть),
///   следующее локальное изменение повторяет pull, а не делает push.
///
/// Активируется чтением [syncControllerProvider] в `app.dart` (как music).
///
/// Соответствие TS: `src/ui/auth/sync.ts` (pullCloud/pushCloud) + интеграция в
/// `App.tsx`.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../achievements/achievements_controller.dart';
import '../profile/profile_controller.dart';
import '../settings/settings_controller.dart';
import '../util/log.dart';
import 'auth_controller.dart';
import 'cloud_repo.dart';
import 'cloud_snapshot.dart';

/// Статус синхронизации (для возможной индикации в UI).
enum SyncStatus { disabled, idle, syncing, synced, error }

/// Задержка debounced-push после изменения локального состояния.
const Duration _pushDebounce = Duration(milliseconds: 1500);

/// ViewModel синхронизации прогресса.
class SyncController extends Notifier<SyncStatus> {
  Timer? _pushTimer;
  bool _pulling = false;

  /// uid, для которого уже прошёл успешный pull+merge (после него разрешён
  /// push). `null` — pull ещё не делали / он не удался / пользователь вышел.
  String? _seededUid;

  @override
  SyncStatus build() {
    if (!ref.read(cloudRepoProvider).available) return SyncStatus.disabled;

    ref.onDispose(() => _pushTimer?.cancel());

    // Реакция на вход/выход (и смену аккаунта).
    ref.listen(authControllerProvider, (prev, next) {
      final uid = next.user?.uid;
      if (next.signedIn && uid != null) {
        if (uid != prev?.user?.uid) {
          _pushTimer?.cancel();
          _seededUid = null;
          _pullAndSeed(uid);
        }
      } else {
        _pushTimer?.cancel();
        _seededUid = null;
      }
    });

    // Изменения локального состояния → debounced push (если вошли).
    ref.listen(profileControllerProvider, (_, _) => _onLocalChange());
    ref.listen(achievementsControllerProvider, (_, _) => _onLocalChange());
    ref.listen(settingsControllerProvider, (_, _) => _onLocalChange());

    // Уже вошли к моменту создания контроллера (сессия восстановлена до
    // первого чтения провайдера): listener выше на это не сработает, поэтому
    // тянем облако сами. `_pulling` взводим синхронно — чтобы локальные
    // изменения до старта pull не запланировали push; сам pull — микрозадачей
    // (внутри build менять state нельзя).
    final current = ref.read(authControllerProvider).user;
    if (current != null) {
      _pulling = true;
      Future.microtask(() => _pullAndSeed(current.uid));
    }

    return SyncStatus.idle;
  }

  /// Тянет облако и сливает с локальным; если документа нет — заливает локальное.
  Future<void> _pullAndSeed(String uid) async {
    if (!ref.mounted) return;
    _pulling = true;
    state = SyncStatus.syncing;
    try {
      final data = await ref.read(cloudRepoProvider).fetch(uid);
      if (!ref.mounted) return;
      // Пока тянули, пользователь вышел или сменил аккаунт — результат чужой.
      if (ref.read(authControllerProvider).user?.uid != uid) return;
      if (data != null) {
        final cloud = CloudSnapshot.fromJson(data);
        final localProfile = ref.read(profileControllerProvider);
        if (cloud.profile != null) {
          ref
              .read(profileControllerProvider.notifier)
              .replace(mergeProfiles(localProfile, cloud.profile!));
        }
        ref
            .read(achievementsControllerProvider.notifier)
            .mergeUnlocked(cloud.achievements);
        if (cloud.settings != null) {
          ref
              .read(settingsControllerProvider.notifier)
              .replace(cloud.settings!);
        }
      }
      _seededUid = uid;
      await _push(uid);
      if (!ref.mounted) return;
      if (state == SyncStatus.syncing) state = SyncStatus.synced;
    } catch (e, st) {
      logSwallowed('sync', e, st);
      if (ref.mounted) state = SyncStatus.error;
    } finally {
      _pulling = false;
    }
  }

  void _onLocalChange() {
    if (_pulling) return; // изменения от самого pull не гоняем обратно сразу
    final user = ref.read(authControllerProvider).user;
    if (user == null) return;
    final uid = user.uid;
    _pushTimer?.cancel();
    // Пока облако для этого uid не слито — повторяем pull, а не пушим локальное.
    _pushTimer = Timer(
      _pushDebounce,
      () => _seededUid == uid ? _push(uid) : _pullAndSeed(uid),
    );
  }

  /// Пишет текущее локальное состояние в облако (merge).
  Future<void> _push(String uid) async {
    if (!ref.mounted) return;
    try {
      final snap = CloudSnapshot(
        profile: ref.read(profileControllerProvider),
        achievements: ref
            .read(achievementsControllerProvider.notifier)
            .unlocked,
        settings: ref.read(settingsControllerProvider),
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await ref.read(cloudRepoProvider).save(uid, snap.toJson());
      if (!ref.mounted) return;
      if (state != SyncStatus.syncing) state = SyncStatus.synced;
    } catch (e, st) {
      logSwallowed('sync#2', e, st);
      if (ref.mounted) state = SyncStatus.error;
    }
  }
}

/// Провайдер синхронизации прогресса (активируется чтением в `app.dart`).
final syncControllerProvider = NotifierProvider<SyncController, SyncStatus>(
  SyncController.new,
);
