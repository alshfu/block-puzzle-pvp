/// emotions.dart — эмоции маскотов Авто-шоу после каждого хода (pure Dart).
///
/// За что отвечает файл:
///   В Авто-шоу за игрока 0 «играет» котик, за игрока 1 — альпака. После
///   каждого хода оба реагируют: кто-то радуется очистке, кто-то злится, что
///   у него увели линию. Здесь — чистая логика выбора эмоции, без Flutter:
///   [reactToMove] по событию хода ([MoveEvent]) и прошлому состоянию
///   ([MascotMoods]) возвращает новое. View только рисует кадр
///   ([emotionAsset]).
///
///   Яркая реакция (на очистку) держится [reactionHoldMoves] ходов, иначе при
///   темпе «ход в полсекунды» она мелькала бы незаметно; спокойные эмоции
///   (думает, отстаёт, скучает) её не перебивают, пока она держится.
///
/// Ключевые сущности:
///   [Emotion]       — общий набор эмоций (у маскота может не быть своего кадра
///                     — тогда берётся ближайший, см. [emotionAsset]);
///   [MoveEvent]     — что произошло на ходу (кто, сколько очистил, счёт…);
///   [MascotMoods]   — эмоции обоих маскотов + счётчики удержания;
///   [MascotSpotlight] — «крупный план»: в яркий момент (perfect,
///                     мульти-очистка, длинное комбо, победа) маскот
///                     показывается на всё поле;
///   [reactToMove]   — редьюсер «состояние × событие → состояние».
library;

/// Эмоция маскота.
enum Emotion {
  think,
  happy,
  strong,
  love,
  playful,
  cute,
  surprised,
  scared,
  angry,
  swear,
  sad,
  cry,
  sleepy,
}

/// Сколько следующих ходов держится яркая реакция на очистку.
const int reactionHoldMoves = 3;

/// Отставание в очках, с которого отстающий грустит (доля порога победы).
const double trailingSadShare = 0.5;

/// Сколько ходов подряд без единой очистки нужно, чтобы маскоты заскучали.
const int boredAfterQuietMoves = 8;

/// Минимум ходов между «крупными планами» (кроме perfect и конца партии),
/// чтобы маскот не закрывал доску слишком часто.
const int spotlightCooldownMoves = 5;

/// Комбо из одиночных очисток, с которого даётся крупный план.
const int spotlightComboFrom = 3;

/// «Крупный план»: маскот на всё поле в яркий момент партии.
class MascotSpotlight {
  /// Чей маскот (0 — котик, 1 — альпака).
  final int player;

  /// Эмоция крупного плана.
  final Emotion emotion;

  /// Порядковый номер за партию — ключ анимации во View (новый номер —
  /// новый показ, даже если маскот и эмоция те же).
  final int id;

  /// Не гасить сам (финал партии: висит до следующей).
  final bool sticky;

  /// Создаёт крупный план.
  const MascotSpotlight({
    required this.player,
    required this.emotion,
    required this.id,
    this.sticky = false,
  });
}

/// Событие одного хода — вход редьюсера.
class MoveEvent {
  /// Кто сходил (0 — котик, 1 — альпака).
  final int mover;

  /// Сколько линий/боксов очищено этим ходом.
  final int clears;

  /// Очищена ли доска целиком.
  final bool perfect;

  /// Комбо ходившего ПОСЛЕ хода (подряд ходов с очисткой).
  final int combo;

  /// Счёт игроков после хода.
  final List<int> scores;

  /// Порог отрыва для победы (для оценки «сильно отстаю»).
  final int leadToWin;

  /// Окончена ли партия этим ходом и кто победил (`null` — ничья/не окончена).
  final bool gameOver;
  final int? winner;

  /// Создаёт событие хода.
  const MoveEvent({
    required this.mover,
    required this.clears,
    required this.scores,
    required this.leadToWin,
    this.perfect = false,
    this.combo = 0,
    this.gameOver = false,
    this.winner,
  });
}

/// Эмоции обоих маскотов и служебные счётчики.
class MascotMoods {
  /// Текущие эмоции (индекс 0 — котик, 1 — альпака).
  final List<Emotion> emotions;

  /// Сколько ещё ходов держится яркая реакция каждого (0 — можно менять).
  final List<int> hold;

  /// Сколько ходов подряд прошло без очисток (для «заскучали»).
  final int quietMoves;

  /// Последний назначенный крупный план (`null` — ещё не было). View
  /// показывает его один раз на каждый новый [MascotSpotlight.id].
  final MascotSpotlight? spotlight;

  /// Сколько ходов прошло с последнего крупного плана.
  final int sinceSpotlight;

  /// Создаёт состояние.
  const MascotMoods({
    this.emotions = const [Emotion.think, Emotion.think],
    this.hold = const [0, 0],
    this.quietMoves = 0,
    this.spotlight,
    this.sinceSpotlight = spotlightCooldownMoves,
  });

  /// Начало партии: оба думают.
  static const MascotMoods initial = MascotMoods();
}

/// Возвращает эмоции после хода [e], исходя из прошлого состояния [prev].
MascotMoods reactToMove(MascotMoods prev, MoveEvent e) {
  final m = e.mover;
  final o = 1 - m;
  final emotions = [...prev.emotions];
  final hold = [for (final h in prev.hold) h > 0 ? h - 1 : 0];
  final since = prev.sinceSpotlight + 1;

  /// Новый крупный план маскота [who] с эмоцией [emotion].
  MascotSpotlight spot(int who, Emotion emotion, {bool sticky = false}) =>
      MascotSpotlight(
        player: who,
        emotion: emotion,
        id: (prev.spotlight?.id ?? 0) + 1,
        sticky: sticky,
      );

  // Конец партии перекрывает всё: победитель ликует, проигравший плачет.
  if (e.gameOver) {
    final w = e.winner;
    if (w == null) {
      return MascotMoods(
        emotions: const [Emotion.surprised, Emotion.surprised],
        hold: const [0, 0],
        spotlight: prev.spotlight,
        sinceSpotlight: since,
      );
    }
    emotions[w] = Emotion.love;
    emotions[1 - w] = Emotion.cry;
    return MascotMoods(
      emotions: emotions,
      hold: const [0, 0],
      spotlight: spot(w, Emotion.love, sticky: true),
      sinceSpotlight: 0,
    );
  }

  /// Ставит яркую реакцию с удержанием.
  void react(int who, Emotion emotion) {
    emotions[who] = emotion;
    hold[who] = reactionHoldMoves;
  }

  /// Ставит спокойную эмоцию, если яркая уже не держится.
  void calm(int who, Emotion emotion) {
    if (hold[who] == 0) emotions[who] = emotion;
  }

  if (e.clears > 0) {
    if (e.perfect) {
      react(m, Emotion.love);
      react(o, Emotion.scared);
    } else if (e.clears >= 2) {
      react(m, Emotion.strong);
      react(o, Emotion.swear);
    } else if (e.combo >= 2) {
      react(m, Emotion.playful);
      react(o, Emotion.angry);
    } else {
      react(m, Emotion.happy);
      react(o, Emotion.surprised);
    }
    // Крупный план — только на ярких моментах: perfect всегда, мульти-очистка
    // и длинное комбо — не чаще раза в [spotlightCooldownMoves] ходов.
    final cooled = since >= spotlightCooldownMoves;
    final big =
        e.perfect ||
        (cooled && (e.clears >= 2 || e.combo >= spotlightComboFrom));
    return MascotMoods(
      emotions: emotions,
      hold: hold,
      spotlight: big ? spot(m, emotions[m]) : prev.spotlight,
      sinceSpotlight: big ? 0 : since,
    );
  }

  // Ход без очистки — спокойные эмоции по положению в счёте.
  final quiet = prev.quietMoves + 1;
  final sadGap = (e.leadToWin * trailingSadShare).round();
  for (final who in [m, o]) {
    final behind = e.scores[1 - who] - e.scores[who];
    if (behind >= sadGap) {
      calm(who, Emotion.sad);
    } else if (quiet >= boredAfterQuietMoves) {
      calm(who, Emotion.sleepy);
    } else if (who == o) {
      calm(who, Emotion.think); // его ход — думает
    } else {
      calm(who, behind < 0 ? Emotion.cute : Emotion.think);
    }
  }
  return MascotMoods(
    emotions: emotions,
    hold: hold,
    quietMoves: quiet,
    spotlight: prev.spotlight,
    sinceSpotlight: since,
  );
}

/// Какие кадры есть у альпаки (у котика есть все, кроме [Emotion.swear]).
const Map<Emotion, String> _alpacaFrames = {
  Emotion.think: 'think',
  Emotion.happy: 'happy',
  Emotion.strong: 'happy',
  Emotion.love: 'happy',
  Emotion.playful: 'happy',
  Emotion.cute: 'silent',
  Emotion.surprised: 'surprised',
  Emotion.scared: 'shout',
  Emotion.angry: 'angry',
  Emotion.swear: 'swear',
  Emotion.sad: 'cry',
  Emotion.cry: 'cry',
  Emotion.sleepy: 'sleep',
};

/// Путь к кадру эмоции [emotion] маскота игрока [player] (0 — котик,
/// 1 — альпака). Если своего кадра нет, берётся ближайший по смыслу.
String emotionAsset(int player, Emotion emotion) {
  if (player == 1) {
    return 'assets/showcase/alpaca_${_alpacaFrames[emotion]}.jpg';
  }
  final frame = emotion == Emotion.swear ? 'angry' : emotion.name;
  return 'assets/showcase/cat_$frame.jpg';
}
