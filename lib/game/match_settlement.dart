/// match_settlement.dart — расчёт итогов офлайн-партии (MVVM, слой ViewModel).
///
/// За что отвечает файл:
///   Единственное место, где завершённая офлайн-партия превращается в награды
///   и прогресс: накопительная статистика, XP/монеты профиля, ачивки, кристаллы
///   за очки, сезонный пропуск, счётчик запроса оценки, дейли- и недельные/
///   сезонные квесты. Раньше эта логика жила в `build` → `ref.listen` экрана
///   партии; теперь View лишь вызывает [MatchSettler.settle] и показывает
///   вернувшийся [MatchSettlement].
///
/// Ключевые сущности:
///   [MatchSettlement] — итог для экрана результата (XP, монеты, серия побед,
///     впервые открытые ачивки);
///   [MatchSettler.settle] — выполняет расчёт РОВНО ОДИН РАЗ на партию: право
///     на расчёт выдаёт `GameNotifier.claimSettlement` (повторный вызов и вызов
///     для незавершённой партии возвращают `null` и ничего не начисляют);
///   [matchSettlerProvider] — провайдер сервиса.
///
/// Входные данные берутся из состояния партии ([GameState.tally] — накопители
/// матча, переживающие resume), а не из состояния виджета. Зрительский
/// bot×bot наград не даёт. Без `BuildContext` и виджетов.
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../achievements/achievement.dart';
import '../achievements/achievements_controller.dart';
import '../achievements/engine.dart';
import '../achievements/stats_controller.dart';
import '../daily/daily.dart';
import '../daily/daily_controller.dart';
import '../feedback/rating_controller.dart';
import '../profile/profile_controller.dart';
import '../profile/xp_formula.dart';
import '../progression/season_pass_controller.dart';
import '../quests/quest.dart';
import '../quests/quests_controller.dart';
import 'game_notifier.dart';
import 'match_config.dart';

/// Итог расчёта партии — то, что показывает экран результата.
class MatchSettlement {
  /// Прирост XP за матч (награда за результат + XP открытых ачивок).
  final int xp;

  /// Начисленные монеты за результат матча.
  final int coins;

  /// Серия побед с учётом этого матча (0, если матч не выигран).
  final int winStreak;

  /// Ачивки, впервые открытые этим матчем (для тостов и экрана результата).
  final List<AchievementDef> achievements;

  /// Создаёт итог расчёта.
  const MatchSettlement({
    required this.xp,
    required this.coins,
    required this.winStreak,
    required this.achievements,
  });
}

/// Сервис расчёта итогов партии (ViewModel-уровень).
class MatchSettler {
  final Ref _ref;

  /// Создаёт сервис поверх [_ref].
  MatchSettler(this._ref);

  /// Начисляет игроку 0 (человеку) итоги завершённой партии [config].
  ///
  /// Возвращает `null` и ничего не меняет, если: партия ещё идёт, итоги уже
  /// выданы (защита от двойного начисления) или это зрительский bot×bot.
  MatchSettlement? settle(MatchConfig config) {
    if (config.mode == MatchMode.botvbot) return null;
    final game = _ref.read(gameProvider(config));
    if (!game.gameOver) return null;
    if (!_ref.read(gameProvider(config).notifier).claimSettlement()) {
      return null;
    }

    final tally = game.tally;
    final myScore = game.players[0].score;
    final won = game.winner == 0;
    final draw = game.winner == null;
    final winner = draw ? -1 : (won ? 0 : 1);
    final profile = _ref.read(profileControllerProvider.notifier);

    // Сначала статистика (обновляет серию побед) — она нужна для XP-бонуса.
    final stats = _ref
        .read(statsControllerProvider.notifier)
        .recordOffline(
          winner: winner,
          matchClears: tally.clears,
          maxMulti: tally.maxMulti,
          bestScore: myScore,
        );
    final xpBefore = _ref.read(profileControllerProvider).xp;
    // Множитель сложности: по уровню бота (vs Bot) либо нейтральный.
    final vsBot = config.mode == MatchMode.bot;
    final diffMult = vsBot ? diffMultForBot(config.botLevel) : 1.0;
    final coins = profile.recordResult(
      won: won,
      draw: draw,
      diffMult: diffMult,
      winStreak: stats.currentWinStreak,
    );
    final fresh = _ref
        .read(achievementsControllerProvider.notifier)
        .recordMatch(
          MatchContext(
            winner: winner,
            hadPerfectClear: tally.perfect,
            maxMultiClear: tally.maxMulti,
            bestCombo: tally.bestCombo,
            mode: config.mode.name,
            botLevel: vsBot ? config.botLevel.name : null,
            statsAfter: stats,
            winStreak: stats.currentWinStreak,
          ),
        );
    // Кристаллы за очки (1 за 150) — премиум-валюта для power-ups.
    profile.earnCrystalsFromScore(myScore);
    // Прирост XP за матч (награды + XP ачивок) — для экрана результата.
    final gainedXp = _ref.read(profileControllerProvider).xp - xpBefore;
    // Сезонный пропуск (§ 10.4): прогресс по тому же XP.
    _ref.read(seasonPassControllerProvider.notifier).addXp(gainedXp);
    // Счётчик матчей для запроса оценки (§ 11.5).
    _ref.read(ratingControllerProvider.notifier).recordMatch();

    final realWin = won && !draw;
    _ref
        .read(dailyControllerProvider.notifier)
        .recordGame(DailyGameEvent(won: realWin, coinsEarned: coins));
    // Недельные/сезонные квесты (ROADMAP § 8.4).
    _ref
        .read(questsControllerProvider.notifier)
        .recordEvent(
          QuestEvent(
            won: realWin,
            perfect: tally.perfect,
            vsHardBot: vsBot && config.botLevel == BotLevel.hard,
            clears: tally.clears,
            winStreak: realWin ? stats.currentWinStreak : 0,
          ),
        );

    return MatchSettlement(
      xp: gainedXp,
      coins: coins,
      winStreak: realWin ? stats.currentWinStreak : 0,
      achievements: fresh,
    );
  }
}

/// Провайдер сервиса расчёта итогов партии.
final matchSettlerProvider = Provider<MatchSettler>(MatchSettler.new);
