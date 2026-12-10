/// puzzle_progress.dart — прогресс кампании «Силуэты» (Model, pure).
///
/// За что отвечает файл:
///   Чистый расчёт того, что показывает экран выбора уровня: какие главы и
///   уровни открыты, сколько решено, лучший результат и звёзды по каждому
///   уровню, общий прогресс. Вся логика разблокировки живёт здесь (View её
///   только рисует), вход — главы пака и сохранённые рекорды.
///
/// Правило разблокировки ([computePuzzleProgress]):
///   • первая глава открыта всегда; следующая — когда в предыдущей решено не
///     меньше [puzzleChapterUnlockSolved] уровней (или все, если их меньше);
///   • внутри открытой главы доступны все решённые уровни и первые
///     [puzzleOpenFrontier] нерешённых (застрял на одном — есть второй);
///   • решённый уровень доступен всегда (в т.ч. рекорды, сделанные до
///     появления глав, — их id сохранены).
///
/// Ключевые сущности: [PuzzleLevelProgress], [PuzzleChapterProgress],
///   [PuzzleCampaignProgress] (+ [PuzzleCampaignProgress.nextPlayable]).
library;

import 'puzzle_core.dart';
import 'puzzle_pack.dart';

/// Сколько уровней главы нужно решить, чтобы открылась следующая.
const int puzzleChapterUnlockSolved = 6;

/// Сколько нерешённых уровней открытой главы доступно одновременно.
const int puzzleOpenFrontier = 2;

/// Прогресс одного уровня.
class PuzzleLevelProgress {
  /// Уровень.
  final PuzzleDef def;

  /// Решён ли хоть раз.
  final bool solved;

  /// Можно ли играть.
  final bool unlocked;

  /// Лучший счёт (0 — нет).
  final int bestScore;

  /// Лучшее время в секундах (0 — нет).
  final int bestTimeSeconds;

  /// Звёзды 0…3 (по лучшему счёту, см. `puzzleStars`).
  final int stars;

  /// Создаёт запись.
  const PuzzleLevelProgress({
    required this.def,
    required this.solved,
    required this.unlocked,
    required this.bestScore,
    required this.bestTimeSeconds,
    required this.stars,
  });
}

/// Прогресс главы.
class PuzzleChapterProgress {
  /// Глава.
  final PuzzleChapter chapter;

  /// Порядковый номер главы с 1.
  final int number;

  /// Открыта ли глава.
  final bool unlocked;

  /// Сколько ещё уровней предыдущей главы нужно решить (0 — открыта).
  final int solvesToUnlock;

  /// Уровни главы по порядку.
  final List<PuzzleLevelProgress> levels;

  /// Создаёт запись.
  const PuzzleChapterProgress({
    required this.chapter,
    required this.number,
    required this.unlocked,
    required this.solvesToUnlock,
    required this.levels,
  });

  /// Решено уровней в главе.
  int get solvedCount => levels.where((l) => l.solved).length;

  /// Звёзд в главе.
  int get stars => levels.fold(0, (sum, l) => sum + l.stars);
}

/// Прогресс всей кампании.
class PuzzleCampaignProgress {
  /// Главы по порядку.
  final List<PuzzleChapterProgress> chapters;

  /// Создаёт запись.
  const PuzzleCampaignProgress(this.chapters);

  /// Все уровни в порядке кампании.
  Iterable<PuzzleLevelProgress> get levels =>
      chapters.expand((chapter) => chapter.levels);

  /// Всего уровней.
  int get totalCount => chapters.fold(0, (sum, c) => sum + c.levels.length);

  /// Решено уровней.
  int get solvedCount => chapters.fold(0, (sum, c) => sum + c.solvedCount);

  /// Набрано звёзд.
  int get stars => chapters.fold(0, (sum, c) => sum + c.stars);

  /// Максимум звёзд.
  int get maxStars => totalCount * 3;

  /// Доля пройденного 0…1.
  double get fraction => totalCount == 0 ? 0 : solvedCount / totalCount;

  /// Прогресс уровня [id] (или `null`).
  PuzzleLevelProgress? level(String id) {
    for (final l in levels) {
      if (l.def.id == id) return l;
    }
    return null;
  }

  /// Следующий ДОСТУПНЫЙ уровень после [id] в порядке кампании: сперва
  /// ближайший нерешённый, иначе просто следующий открытый; `null` — дальше
  /// играть нечего (конец кампании или всё впереди закрыто).
  PuzzleDef? nextPlayable(String id) {
    final all = levels.toList();
    final idx = all.indexWhere((l) => l.def.id == id);
    PuzzleDef? fallback;
    for (int i = idx + 1; i < all.length; i++) {
      if (!all[i].unlocked) continue;
      if (!all[i].solved) return all[i].def;
      fallback ??= all[i].def;
    }
    return fallback;
  }
}

/// Считает прогресс кампании по главам [chapters], множеству решённых id
/// [solvedIds] и рекордам ([bestScoreOf]/[bestTimeOf] — по id уровня).
PuzzleCampaignProgress computePuzzleProgress({
  required List<PuzzleChapter> chapters,
  required Set<String> solvedIds,
  required int Function(String id) bestScoreOf,
  required int Function(String id) bestTimeOf,
}) {
  final result = <PuzzleChapterProgress>[];
  var solvesToUnlock = 0; // для первой главы — открыта
  for (int i = 0; i < chapters.length; i++) {
    final chapter = chapters[i];
    final open = solvesToUnlock == 0;
    final levels = <PuzzleLevelProgress>[];
    var unsolvedSeen = 0;
    var solvedHere = 0;
    for (final def in chapter.levels) {
      final solved = solvedIds.contains(def.id);
      final unlocked = solved || (open && unsolvedSeen < puzzleOpenFrontier);
      if (solved) {
        solvedHere++;
      } else {
        unsolvedSeen++;
      }
      final best = bestScoreOf(def.id);
      levels.add(
        PuzzleLevelProgress(
          def: def,
          solved: solved,
          unlocked: unlocked,
          bestScore: best,
          bestTimeSeconds: bestTimeOf(def.id),
          stars: solved ? puzzleStars(def, best).clamp(1, 3) : 0,
        ),
      );
    }
    result.add(
      PuzzleChapterProgress(
        chapter: chapter,
        number: i + 1,
        unlocked: open,
        solvesToUnlock: solvesToUnlock,
        levels: levels,
      ),
    );
    final need = chapter.levels.length < puzzleChapterUnlockSolved
        ? chapter.levels.length
        : puzzleChapterUnlockSolved;
    // Закрытая глава не открывает следующую, даже если в ней есть старые рекорды.
    final missing = need > solvedHere ? need - solvedHere : 0;
    solvesToUnlock = open || missing > 0 ? missing : 1;
  }
  return PuzzleCampaignProgress(result);
}
