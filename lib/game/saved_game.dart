/// saved_game.dart — сериализуемый снимок партии для resume (Model-слой).
///
/// За что отвечает файл:
///   Полное состояние партии, достаточное для точного продолжения: режим,
///   доска, игроки с руками, чей ход, таймер и — главное — внутреннее состояние
///   мешков (очередь + счётчик + состояние PRNG). Последнее даёт
///   детерминистичный resume 7-bag без replay по drawCounts. Плюс накопители
///   матча ([SavedGame.tally]): без них продолженная партия занижала бы
///   статистику/ачивки/квесты, а разбивка очков не сходилась бы со счётом.
///
/// Кодировка доски — 81 символ ('.'/'0'/'1'), как в golden-дампе.
///
/// Соответствие TS: `src/ui/storage/saveGame.ts` (snapshot + drawCounts).
library;

import 'package:block_duel/core/core.dart';

import 'game_state.dart' show MatchTally;
import 'match_config.dart';

/// Снимок состояния одного мешка для resume.
class BagSnapshot {
  /// Остаток очереди текущего мешка (имена типов).
  final List<PieceType> queue;

  /// Счётчик выданных фигур (для id).
  final int counter;

  /// Внутреннее состояние PRNG.
  final int rngState;

  /// Создаёт снимок мешка.
  const BagSnapshot({
    required this.queue,
    required this.counter,
    required this.rngState,
  });

  /// Снимает состояние живого [bag].
  factory BagSnapshot.of(Bag bag) => BagSnapshot(
    queue: bag.queueSnapshot,
    counter: bag.counter,
    rngState: bag.rngState,
  );

  /// Воссоздаёт мешок из снимка.
  Bag toBag() =>
      Bag.fromState(queue: queue, counter: counter, rngState: rngState);

  /// JSON-представление.
  Map<String, dynamic> toJson() => {
    'queue': [for (final t in queue) t.name],
    'counter': counter,
    'rngState': rngState,
  };

  /// Восстанавливает снимок из JSON.
  factory BagSnapshot.fromJson(Map<String, dynamic> json) => BagSnapshot(
    queue: [
      for (final t in (json['queue'] as List<dynamic>).cast<String>())
        PieceType.values.byName(t),
    ],
    counter: json['counter'] as int,
    rngState: json['rngState'] as int,
  );
}

/// Снимок игрока в сохранёнке (рука — пары id+тип, клетки выводятся из типа).
class SavedPlayer {
  /// Счёт.
  final int score;

  /// Комбо.
  final int combo;

  /// Имя.
  final String name;

  /// Рука: список (id, тип).
  final List<({String id, PieceType type})> hand;

  /// Создаёт снимок игрока.
  const SavedPlayer({
    required this.score,
    required this.combo,
    required this.name,
    required this.hand,
  });

  /// JSON-представление.
  Map<String, dynamic> toJson() => {
    'score': score,
    'combo': combo,
    'name': name,
    'hand': [
      for (final p in hand) {'id': p.id, 'type': p.type.name},
    ],
  };

  /// Восстанавливает из JSON.
  factory SavedPlayer.fromJson(Map<String, dynamic> json) => SavedPlayer(
    score: json['score'] as int,
    combo: json['combo'] as int,
    name: json['name'] as String,
    hand: [
      for (final h in (json['hand'] as List<dynamic>).cast<Map>())
        (
          id: h['id'] as String,
          type: PieceType.values.byName(h['type'] as String),
        ),
    ],
  );
}

/// Настраиваемые пользователем правила партии (подмножество [RuleConfig],
/// которое меняет SetupScreen). Остальные поля правил — всегда из
/// `defaultConfig`, поэтому в сохранёнку не пишутся.
class SavedRules {
  /// Разрешены ли повороты.
  final bool rotationEnabled;

  /// Разрешены ли отражения.
  final bool flipEnabled;

  /// Размер руки.
  final int handSize;

  /// Включён ли blitz-таймер хода.
  final bool turnTimerEnabled;

  /// Стартовое время хода (секунды).
  final double turnTimeStart;

  /// Минимальное время хода (секунды).
  final double turnTimeMin;

  /// Создаёт снимок правил.
  const SavedRules({
    required this.rotationEnabled,
    required this.flipEnabled,
    required this.handSize,
    required this.turnTimerEnabled,
    required this.turnTimeStart,
    required this.turnTimeMin,
  });

  /// Снимает настраиваемые поля из [cfg].
  factory SavedRules.of(RuleConfig cfg) => SavedRules(
    rotationEnabled: cfg.rotationEnabled,
    flipEnabled: cfg.flipEnabled,
    handSize: cfg.handSize,
    turnTimerEnabled: cfg.turnTimerEnabled,
    turnTimeStart: cfg.turnTimeStart,
    turnTimeMin: cfg.turnTimeMin,
  );

  /// Накладывает сохранённые поля на [base].
  RuleConfig applyTo(RuleConfig base) => base.copyWith(
    rotationEnabled: rotationEnabled,
    flipEnabled: flipEnabled,
    handSize: handSize,
    turnTimerEnabled: turnTimerEnabled,
    turnTimeStart: turnTimeStart,
    turnTimeMin: turnTimeMin,
  );

  /// Сериализация в JSON.
  Map<String, dynamic> toJson() => {
    'rot': rotationEnabled,
    'flip': flipEnabled,
    'hand': handSize,
    'timer': turnTimerEnabled,
    'tStart': turnTimeStart,
    'tMin': turnTimeMin,
  };

  /// Десериализация из JSON.
  factory SavedRules.fromJson(Map<String, dynamic> json) => SavedRules(
    rotationEnabled: json['rot'] as bool,
    flipEnabled: json['flip'] as bool,
    handSize: json['hand'] as int,
    turnTimerEnabled: json['timer'] as bool,
    turnTimeStart: (json['tStart'] as num).toDouble(),
    turnTimeMin: (json['tMin'] as num).toDouble(),
  );
}

/// Полный снимок партии для сохранения/продолжения.
class SavedGame {
  /// Режим партии.
  final MatchMode mode;

  /// Уровень бота.
  final BotLevel botLevel;

  /// Seed партии (ключ соответствия конфигу при resume).
  final int seed;

  /// Доска, закодированная строкой 81 символ.
  final String board;

  /// Снимки игроков.
  final List<SavedPlayer> players;

  /// Снимки мешков.
  final List<BagSnapshot> bags;

  /// Чей ход.
  final int current;

  /// Номер раунда.
  final int round;

  /// Внутреннее состояние PRNG бота на момент снимка (для строгого resume).
  /// `null` в старых сохранёнках — тогда RNG воссоздаётся от seed (прежнее
  /// поведение, допустимая микро-расхождение).
  final int? botRngState;

  /// Внутреннее состояние PRNG force-place на момент снимка. См. [botRngState].
  final int? forceRngState;

  /// Правила партии, выбранные на SetupScreen (повороты/отражения/размер
  /// руки/блиц). Без них resume шёл бы по `defaultConfig` — партия без таймера
  /// после возврата становилась бы «на время». Null — старые сохранёнки.
  final SavedRules? rules;

  /// Накопители матча игрока 0 на момент снимка. В старых сохранёнках поля
  /// нет — тогда нули ([MatchTally.zero]).
  final MatchTally tally;

  /// Правила для продолжения партии: сохранённые поверх `defaultConfig`, либо
  /// `defaultConfig` для старых сохранёнок (прежнее поведение).
  RuleConfig get ruleConfig => rules?.applyTo(defaultConfig) ?? defaultConfig;

  /// Создаёт снимок партии.
  const SavedGame({
    required this.mode,
    required this.botLevel,
    required this.seed,
    required this.board,
    required this.players,
    required this.bags,
    required this.current,
    required this.round,
    this.botRngState,
    this.forceRngState,
    this.rules,
    this.tally = MatchTally.zero,
  });

  /// JSON-представление.
  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'botLevel': botLevel.name,
    'seed': seed,
    'board': board,
    'players': [for (final p in players) p.toJson()],
    'bags': [for (final b in bags) b.toJson()],
    'current': current,
    'round': round,
    if (botRngState != null) 'botRng': botRngState,
    if (forceRngState != null) 'forceRng': forceRngState,
    if (rules != null) 'rules': rules!.toJson(),
    'tally': tally.toJson(),
  };

  /// Восстанавливает из JSON.
  factory SavedGame.fromJson(Map<String, dynamic> json) => SavedGame(
    mode: MatchMode.values.byName(json['mode'] as String),
    botLevel: BotLevel.values.byName(json['botLevel'] as String),
    seed: json['seed'] as int,
    board: json['board'] as String,
    players: [
      for (final p in (json['players'] as List<dynamic>).cast<Map>())
        SavedPlayer.fromJson(p.cast<String, dynamic>()),
    ],
    bags: [
      for (final b in (json['bags'] as List<dynamic>).cast<Map>())
        BagSnapshot.fromJson(b.cast<String, dynamic>()),
    ],
    current: json['current'] as int,
    round: json['round'] as int,
    botRngState: (json['botRng'] as num?)?.toInt(),
    forceRngState: (json['forceRng'] as num?)?.toInt(),
    rules: json['rules'] is Map
        ? SavedRules.fromJson((json['rules'] as Map).cast<String, dynamic>())
        : null,
    tally: json['tally'] is Map
        ? MatchTally.fromJson((json['tally'] as Map).cast<String, dynamic>())
        : MatchTally.zero,
  );
}

/// Кодирует доску в строку 81 символ ('.'=пусто, '0'/'1'=владелец).
String encodeBoard(Board board) {
  final sb = StringBuffer();
  for (int r = 0; r < boardSize; r++) {
    for (int c = 0; c < boardSize; c++) {
      final cell = board[r][c];
      sb.write(cell.filled ? '${cell.owner ?? 0}' : '.');
    }
  }
  return sb.toString();
}

/// Восстанавливает доску из строковой кодировки. Валидирует длину: усечённая/
/// раздутая строка (битый save) → [FormatException], чтобы `load()` вернул
/// `null`, а не подняло полупустую доску, рассинхронную со счётом/мешками.
Board decodeBoard(String encoded) {
  const expected = boardSize * boardSize;
  if (encoded.length != expected) {
    throw FormatException(
      'decodeBoard: длина ${encoded.length}, ожидалось $expected (битый save)', // l10n-ignore
    );
  }
  final board = emptyBoard();
  for (int i = 0; i < expected; i++) {
    final ch = encoded[i];
    if (ch == '.') continue;
    final owner = int.tryParse(ch);
    if (owner == null) {
      throw FormatException(
        'decodeBoard: недопустимый символ «$ch» на позиции $i', // l10n-ignore
      );
    }
    board[i ~/ boardSize][i % boardSize] = Cell(filled: true, owner: owner);
  }
  return board;
}

/// Конфиг матча для продолжения партии [mode]/[seed] из сохранёнки [saved].
///
/// Единственное место, где собирается resume-конфиг (его зовёт `GameScreen`):
/// правила и уровень бота берутся из сохранёнки, а не из `defaultConfig` —
/// иначе партия после возврата шла бы по другим правилам (например «на время»).
/// Если сохранёнки нет или она от другой партии (seed не совпал) — дефолты;
/// ViewModel в этом случае начнёт свежую партию.
MatchConfig resumeMatchConfig({
  required MatchMode mode,
  required int seed,
  required SavedGame? saved,
}) {
  final match = saved != null && saved.seed == seed;
  return MatchConfig(
    mode: mode,
    seed: seed,
    resume: true,
    botLevel: match ? saved.botLevel : BotLevel.medium,
    cfg: match ? saved.ruleConfig : defaultConfig,
  );
}
