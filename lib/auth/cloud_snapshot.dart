/// cloud_snapshot.dart — облачный снимок прогресса + слияние (Model, чистый).
///
/// За что отвечает файл:
///   Описывает документ `users/{uid}` в Firestore (минимальная схема:
///   профиль + разблокированные ачивки + настройки + метка времени) и чистую
///   логику слияния облака с локальным состоянием. Без Firebase-зависимостей —
///   тестируется без сети.
///
/// Стратегия слияния (нет легаси-данных TS, поэтому без поля-в-поле LWW):
///   • монотонный прогресс (XP, партии, победы, онлайн W/L/D) — максимум (не
///     теряем прогресс ни одной из сторон);
///   • ТРАТИМАЯ валюта (монеты, кристаллы) — НЕ максимум баланса: иначе трата
///     на устройстве A «возвращалась» при входе на устройстве B со старым
///     балансом. Сливаем два монотонных счётчика: «всего заработано»
///     (= баланс + потрачено) и «всего потрачено» — каждый максимумом, а баланс
///     выводим как `заработано − потрачено` (см. [mergeProfiles]);
///   • ник/аватар — предпочитаем не-дефолтные (облако при равенстве);
///   • id — облачный, если задан (единая идентичность игрока в онлайне);
///   • ачивки — объединение; • настройки — облачные (следуют за аккаунтом).
///
/// Форма документа Firestore не меняется: счётчики потраченного лежат ВНУТРИ
/// карты `profile` (`coinsSpent`/`crystalsSpent`), а `firestore.rules`
/// ограничивает в ней только `nick`/`avatar`.
///
/// Известные ограничения слияния валюты:
///   • траты, сделанные ДО появления счётчиков (старые версии клиента), не
///     учтены — для таких данных слияние вырождается в прежний «максимум»;
///   • если два устройства офлайн НЕЗАВИСИМО заработали/потратили валюту,
///     берётся максимум каждого счётчика, а не сумма: меньшая из параллельных
///     трат (или заработков) теряется. Точное решение потребовало бы журнала
///     операций по устройствам — это уже смена схемы документа.
///
/// Соответствие TS: `src/ui/auth/sync.ts` (CloudSnapshot), но схема минимальная.
library;

import '../profile/profile.dart';
import '../settings/settings.dart';

/// Снимок прогресса для синхронизации.
class CloudSnapshot {
  /// Профиль (или null, если в облаке его нет).
  final Profile? profile;

  /// Разблокированные ачивки.
  final Set<String> achievements;

  /// Настройки (или null).
  final Settings? settings;

  /// Метка последнего обновления (мс epoch).
  final int updatedAt;

  const CloudSnapshot({
    this.profile,
    this.achievements = const {},
    this.settings,
    this.updatedAt = 0,
  });

  /// JSON документа Firestore.
  Map<String, dynamic> toJson() => {
    if (profile != null) 'profile': profile!.toJson(),
    'achievements': achievements.toList(),
    if (settings != null) 'settings': settings!.toJson(),
    'updatedAt': updatedAt,
  };

  /// Восстанавливает из документа Firestore.
  factory CloudSnapshot.fromJson(Map<String, dynamic> json) => CloudSnapshot(
    profile: json['profile'] == null
        ? null
        : Profile.fromJson((json['profile'] as Map).cast<String, dynamic>()),
    achievements:
        (json['achievements'] as List<dynamic>?)?.cast<String>().toSet() ??
        const {},
    settings: json['settings'] == null
        ? null
        : Settings.fromJson((json['settings'] as Map).cast<String, dynamic>()),
    updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
  );
}

/// Сливает локальный профиль с облачным (см. стратегию в шапке файла).
Profile mergeProfiles(Profile local, Profile cloud) {
  String pickName(String localV, String cloudV, String fallback) {
    if (cloudV != fallback) return cloudV;
    if (localV != fallback) return localV;
    return cloudV;
  }

  int max(int a, int b) => a > b ? a : b;

  // Валюта: сливаем «всего заработано» и «всего потрачено» (оба монотонны),
  // баланс — их разность. Трата одной стороны переживает слияние.
  final coinsSpent = max(local.coinsSpent, cloud.coinsSpent);
  final coinsEarned = max(
    local.coins + local.coinsSpent,
    cloud.coins + cloud.coinsSpent,
  );
  final crystalsSpent = max(local.crystalsSpent, cloud.crystalsSpent);
  final crystalsEarned = max(
    local.crystals + local.crystalsSpent,
    cloud.crystals + cloud.crystalsSpent,
  );

  return local.copyWith(
    id: cloud.id.isNotEmpty ? cloud.id : local.id,
    nick: pickName(local.nick, cloud.nick, Profile.initial.nick),
    avatar: pickName(local.avatar, cloud.avatar, Profile.initial.avatar),
    xp: max(local.xp, cloud.xp),
    coins: max(0, coinsEarned - coinsSpent),
    coinsSpent: coinsSpent,
    gamesPlayed: max(local.gamesPlayed, cloud.gamesPlayed),
    wins: max(local.wins, cloud.wins),
    onlineWins: max(local.onlineWins, cloud.onlineWins),
    onlineLosses: max(local.onlineLosses, cloud.onlineLosses),
    onlineDraws: max(local.onlineDraws, cloud.onlineDraws),
    crystals: max(0, crystalsEarned - crystalsSpent),
    crystalsSpent: crystalsSpent,
    scoreForCrystals: max(local.scoreForCrystals, cloud.scoreForCrystals),
  );
}
