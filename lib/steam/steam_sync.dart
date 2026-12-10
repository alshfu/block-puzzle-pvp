/// steam_sync.dart — стартовая синхронизация прогресса со Steam (ViewModel).
///
/// За что отвечает файл:
///   При запуске в Steam отправляет уже открытые ачивки в достижения Steam и
///   выставляет статус в списке друзей. Отдельный провайдер нужен, чтобы
///   сделать это ровно один раз за запуск и не связывать контроллер ачивок
///   с жизненным циклом приложения. Вне Steam ничего не делает.
///
/// Ключевые элементы:
///   [steamStartupSyncProvider] — `app.dart` «поднимает» его через `watch`.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../achievements/achievements_controller.dart';
import 'steam_service.dart';

/// Разовая синхронизация со Steam при старте. Значение — был ли Steam
/// доступен (удобно тестам).
final steamStartupSyncProvider = Provider<bool>((ref) {
  final steam = ref.watch(steamServiceProvider);
  if (!steam.available) return false;
  ref.read(achievementsControllerProvider.notifier).syncUnlockedToSteam();
  steam.setRichPresence('status', 'BlockDuel 9×9');
  return true;
});
