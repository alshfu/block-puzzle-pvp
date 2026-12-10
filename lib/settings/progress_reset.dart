/// progress_reset.dart — полный сброс прогресса игрока (MVVM, слой ViewModel).
///
/// За что отвечает файл:
///   Единственная точка «Сбросить весь прогресс» (экран настроек только
///   вызывает [ProgressReset.resetAll]). Раньше сброс собирался прямо в виджете
///   и пропускал часть данных — после «удалить всё» оставались квесты, сезонный
///   пропуск, кастомные темы и их разблокировка, рекорды режимов, счётчик
///   запроса оценки и настройки уведомлений.
///
/// Что сбрасывается ([ProgressReset.resetAll]):
///   профиль (новый онлайн-id) и его резервная копия, настройки, ачивки,
///   статистика, скины, инвентарь, дейли-квесты, недельные/сезонные квесты,
///   сезонный пропуск, кастомные темы + разблокировка конструктора, рекорды
///   «Силуэтов» и «Памяти: соло», счётчик запроса оценки, настройки
///   уведомлений, флаг награды за обучение, сохранённая партия.
///
/// Что НЕ трогается: выбранная тема-пресет и флаг режима разработчика — это
/// не прогресс, а предпочтения устройства.
///
/// Рекорды режимов (`lib/modes/`) своих контроллеров сброса не имеют — их
/// хранилища читают prefs напрямую, поэтому здесь удаляются ключи
/// ([puzzleRecordsPrefix], [PrefKeys.memorySoloBest]) и инвалидируются
/// провайдеры режимов (чтобы открытое состояние не держало старый рекорд).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../achievements/achievements_controller.dart';
import '../achievements/stats_controller.dart';
import '../daily/daily_controller.dart';
import '../feedback/rating_controller.dart';
import '../game/saved_game_store.dart';
import '../modes/memory_solo/memory_solo_notifier.dart';
import '../modes/puzzle/puzzle_notifier.dart';
import '../notifications/notification_prefs_controller.dart';
import '../online/uuid.dart';
import '../profile/profile.dart';
import '../profile/profile_controller.dart';
import '../progression/season_pass_controller.dart';
import '../quests/quests_controller.dart';
import '../shop/inventory_controller.dart';
import '../shop/skins_controller.dart';
import '../storage/prefs.dart';
import '../ui/theme/custom_themes_controller.dart';
import 'settings.dart';
import 'settings_controller.dart';

/// Префикс ключей рекордов режима «Силуэты» (`bd_puzzle_solved`,
/// `bd_puzzle_score_<id>`, `bd_puzzle_time_<id>` — см. `puzzle_store.dart`).
const String puzzleRecordsPrefix = 'bd_puzzle_';

/// Сервис полного сброса прогресса.
class ProgressReset {
  final Ref _ref;

  /// Создаёт сервис поверх [_ref].
  ProgressReset(this._ref);

  /// Сбрасывает весь прогресс игрока (см. перечень в шапке файла).
  void resetAll() {
    final prefs = _ref.read(sharedPreferencesProvider);

    // Профиль — с новым онлайн-id (старая идентичность не переносится).
    _ref
        .read(profileControllerProvider.notifier)
        .replace(Profile.initial.copyWith(id: newUuidV4()));
    prefs.remove(PrefKeys.profileBackup);
    _ref.read(settingsControllerProvider.notifier).replace(Settings.initial);
    _ref.read(achievementsControllerProvider.notifier).reset();
    _ref.read(statsControllerProvider.notifier).reset();
    _ref.read(skinsControllerProvider.notifier).reset();
    _ref.read(inventoryControllerProvider.notifier).reset();
    _ref.read(dailyControllerProvider.notifier).resetToday();
    _ref.read(questsControllerProvider.notifier).reset();
    _ref.read(seasonPassControllerProvider.notifier).reset();
    _ref.read(customThemesControllerProvider.notifier).reset();
    _ref.read(ratingControllerProvider.notifier).reset();
    _ref.read(notificationPrefsControllerProvider.notifier).reset();
    _ref.read(savedGameStoreProvider).clear();

    // Награда за обучение снова доступна (монеты обнулены вместе с профилем).
    prefs.remove(PrefKeys.tutorialDone);

    // Рекорды режимов: ключи хранилищ + сброс открытых состояний режимов.
    prefs.remove(PrefKeys.memorySoloBest);
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(puzzleRecordsPrefix)) prefs.remove(key);
    }
    _ref.invalidate(memorySoloProvider);
    _ref.invalidate(puzzleProvider);
  }
}

/// Провайдер сервиса полного сброса прогресса.
final progressResetProvider = Provider<ProgressReset>(ProgressReset.new);
