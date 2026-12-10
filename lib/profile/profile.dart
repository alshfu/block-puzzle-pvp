/// profile.dart — модель профиля игрока (Model-слой).
///
/// За что отвечает файл:
///   Неизменяемые данные профиля (ник, аватар, XP, монеты, статистика) и
///   производный уровень. (Де)сериализация в JSON для хранилища. Прогрессия
///   уровня — треугольная (ROADMAP §8.2), подробную перебалансировку оставляем
///   на Фазу 8.
///
/// Устойчивость разбора:
///   [Profile.fromJson] терпим к типам: числа принимаются и как `int`, и как
///   `double`/строка-число (Firestore и JS-хранилище отдают `num`), неверный
///   тип отдельного поля заменяется дефолтом — одно битое поле не должно
///   стирать весь прогресс. Приватные помощники `_asInt`/`_asString`.
///
/// Потраченная валюта:
///   [Profile.coinsSpent]/[Profile.crystalsSpent] — монотонные счётчики всего
///   потраченного. Нужны облачному слиянию (`mergeProfiles`), чтобы трата на
///   одном устройстве не «возвращалась» при входе на другом.
///
/// Соответствие TS: `src/ui/storage/profile.ts` + `stats.ts`.
library;

/// Максимальный уровень прогрессии (ROADMAP §8.2/§8.5). Награды определены для
/// уровней 1–100, на 100-м — финальная разблокировка (зеркальный набор). Выше не
/// растём: иначе `_crystalsForLevel` фармил бы кристаллы на кратных 5/10/25
/// уровнях бесконечным гриндом.
const int maxLevel = 100;

/// XP, требуемый для достижения уровня [level] (треугольная кривая
/// `floor(50·n·(n+1)/2)`). Уровень 1 достигается при 0 XP.
int xpToReachLevel(int level) {
  final n = level - 1;
  return (50 * n * (n + 1) / 2).floor();
}

/// Вычисляет текущий уровень по накопленному [xp] (1..[maxLevel]).
int levelForXp(int xp) {
  var level = 1;
  while (level < maxLevel && xp >= xpToReachLevel(level + 1)) {
    level++;
  }
  return level;
}

/// Неизменяемый профиль игрока.
class Profile {
  /// Никнейм.
  final String nick;

  /// Эмодзи-аватар.
  final String avatar;

  /// Накопленный опыт.
  final int xp;

  /// Монеты (мягкая валюта).
  final int coins;

  /// Сыграно партий.
  final int gamesPlayed;

  /// Побед.
  final int wins;

  /// Стабильный id игрока для онлайна (UUID v4). Пустая строка — ещё не выдан
  /// (генерится лениво в `ProfileController.build`).
  final String id;

  /// Побед в онлайне.
  final int onlineWins;

  /// Поражений в онлайне.
  final int onlineLosses;

  /// Ничьих в онлайне.
  final int onlineDraws;

  /// Кристаллы (премиум-валюта для power-ups).
  final int crystals;

  /// Накопитель очков к кристаллу (1 кристалл за каждые 150 очков).
  final int scoreForCrystals;

  /// Всего потрачено монет за всё время (монотонный счётчик, для слияния).
  final int coinsSpent;

  /// Всего потрачено кристаллов за всё время (монотонный счётчик).
  final int crystalsSpent;

  /// Создаёт профиль.
  const Profile({
    required this.nick,
    required this.avatar,
    required this.xp,
    required this.coins,
    required this.gamesPlayed,
    required this.wins,
    this.id = '',
    this.onlineWins = 0,
    this.onlineLosses = 0,
    this.onlineDraws = 0,
    this.crystals = 0,
    this.scoreForCrystals = 0,
    this.coinsSpent = 0,
    this.crystalsSpent = 0,
  });

  /// Профиль по умолчанию для нового игрока. Аватар — id иконки (`avatarIds`),
  /// а не emoji; старые emoji-аватары всё ещё корректно рисуются (`AvatarView`).
  static const Profile initial = Profile(
    nick: 'Игрок',
    avatar: 'smiley',
    xp: 0,
    coins: 0,
    gamesPlayed: 0,
    wins: 0,
  );

  /// Текущий уровень (производное от [xp]).
  int get level => levelForXp(xp);

  /// XP, накопленный внутри текущего уровня.
  int get xpInLevel => xp - xpToReachLevel(level);

  /// XP, нужный для перехода на следующий уровень (ширина текущего уровня).
  int get xpForNextLevel => xpToReachLevel(level + 1) - xpToReachLevel(level);

  /// Копия с изменёнными полями.
  Profile copyWith({
    String? nick,
    String? avatar,
    int? xp,
    int? coins,
    int? gamesPlayed,
    int? wins,
    String? id,
    int? onlineWins,
    int? onlineLosses,
    int? onlineDraws,
    int? crystals,
    int? scoreForCrystals,
    int? coinsSpent,
    int? crystalsSpent,
  }) => Profile(
    nick: nick ?? this.nick,
    avatar: avatar ?? this.avatar,
    xp: xp ?? this.xp,
    coins: coins ?? this.coins,
    gamesPlayed: gamesPlayed ?? this.gamesPlayed,
    wins: wins ?? this.wins,
    id: id ?? this.id,
    onlineWins: onlineWins ?? this.onlineWins,
    onlineLosses: onlineLosses ?? this.onlineLosses,
    onlineDraws: onlineDraws ?? this.onlineDraws,
    crystals: crystals ?? this.crystals,
    scoreForCrystals: scoreForCrystals ?? this.scoreForCrystals,
    coinsSpent: coinsSpent ?? this.coinsSpent,
    crystalsSpent: crystalsSpent ?? this.crystalsSpent,
  );

  /// JSON-представление для хранилища.
  Map<String, dynamic> toJson() => {
    'nick': nick,
    'avatar': avatar,
    'xp': xp,
    'coins': coins,
    'gamesPlayed': gamesPlayed,
    'wins': wins,
    'id': id,
    'onlineWins': onlineWins,
    'onlineLosses': onlineLosses,
    'onlineDraws': onlineDraws,
    'crystals': crystals,
    'scoreForCrystals': scoreForCrystals,
    'coinsSpent': coinsSpent,
    'crystalsSpent': crystalsSpent,
  };

  /// Восстанавливает профиль из JSON. Отсутствующие поля и поля неверного
  /// типа берутся из [initial]; числа принимаются как `int`/`double`/строка.
  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    nick: _asString(json['nick'], initial.nick),
    avatar: _asString(json['avatar'], initial.avatar),
    xp: _asInt(json['xp']),
    coins: _asInt(json['coins']),
    gamesPlayed: _asInt(json['gamesPlayed']),
    wins: _asInt(json['wins']),
    id: _asString(json['id'], ''),
    crystals: _asInt(json['crystals']),
    scoreForCrystals: _asInt(json['scoreForCrystals']),
    onlineWins: _asInt(json['onlineWins']),
    onlineLosses: _asInt(json['onlineLosses']),
    onlineDraws: _asInt(json['onlineDraws']),
    coinsSpent: _asInt(json['coinsSpent']),
    crystalsSpent: _asInt(json['crystalsSpent']),
  );
}

/// Неотрицательное целое из произвольного JSON-значения: `int`, `double`
/// (усекается), строка-число; всё остальное (и NaN/бесконечность) → 0.
int _asInt(Object? v) {
  int out = 0;
  if (v is int) {
    out = v;
  } else if (v is double) {
    out = v.isFinite ? v.truncate() : 0;
  } else if (v is String) {
    out = int.tryParse(v) ?? double.tryParse(v)?.truncate() ?? 0;
  }
  return out < 0 ? 0 : out;
}

/// Непустая строка из JSON-значения, иначе [fallback].
String _asString(Object? v, String fallback) =>
    v is String && v.isNotEmpty ? v : fallback;
