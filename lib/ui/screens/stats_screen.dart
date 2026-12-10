/// stats_screen.dart — экран подробной статистики (View, Фаза 3b.3).
///
/// За что отвечает файл:
///   Показывает «богатую» статистику игрока, которую копит [StatsController]:
///   сводку онлайна (партии/винрейт), серии (победы/без поражений/дни подряд),
///   достижения в матчах (очистки/perfect/комбо/мульти/длина матча), счётчики
///   соперников и сыгранные темы, плюс краткую офлайн-сводку. Чистый View:
///   только читает [statsControllerProvider], логики нет.
///
/// Соответствие TS: расширенная часть `screens/ProfileScreen.tsx` + поля
/// `Stats` из `src/ui/storage/stats.ts`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../achievements/achievement.dart';
import '../../achievements/stats_controller.dart';
import '../../l10n/tr.dart';
import '../../profile/display_nick.dart';
import '../design_tokens.dart';
import '../widgets/screen_scaffold.dart';

/// Названия тем для отображения в списке сыгранных.
const Map<String, String> _themeTitles = {
  'neutral': 'Нейтральная',
  'candy': 'Карамель',
  'night': 'Ночь',
};

/// Экран подробной статистики.
class StatsScreen extends ConsumerWidget {
  /// Создаёт экран статистики.
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    final s = ref.watch(statsControllerProvider);

    final onlineWinrate = s.onlineGames == 0
        ? 0
        : (s.onlineWins * 100 / s.onlineGames).round();
    final offlineWinrate = s.games == 0 ? 0 : (s.wins * 100 / s.games).round();

    final themes = s.onlineThemesPlayed
        .map((t) => tr(_themeTitles[t] ?? t))
        .join(', ');

    return ScreenScaffold(
      title: tr('Статистика'),
      theme: theme,
      onBack: () => context.go('/profile'),
      children: [
        if (s.onlineGames == 0)
          _Hint(
            theme: theme,
            text: tr(
              'Сыграй онлайн-матч, чтобы здесь появилась статистика PvP и '
              'начали открываться соответствующие достижения.',
            ),
          ),
        _Section(
          theme: theme,
          icon: Icons.public,
          title: tr('Онлайн — сводка'),
          rows: [
            (tr('Матчей сыграно'), '${s.onlineGames}'),
            (tr('Побед'), '${s.onlineWins}'),
            (tr('Поражений'), '${s.onlineLosses}'),
            (tr('Ничьих'), '${s.onlineDraws}'),
            (tr('Винрейт'), '$onlineWinrate%'),
          ],
        ),
        _Section(
          theme: theme,
          icon: Icons.local_fire_department,
          title: tr('Онлайн — серии'),
          rows: [
            (tr('Текущая серия побед'), '${s.onlineCurrentWinStreak}'),
            (tr('Лучшая серия побед'), '${s.onlineBestWinStreak}'),
            (tr('Серия без поражений'), '${s.onlineCurrentNoLossStreak}'),
            (tr('Лучшая без поражений'), '${s.onlineBestNoLossStreak}'),
            (tr('Дней подряд'), '${s.onlineConsecutiveDays}'),
            (tr('Макс. дней подряд'), '${s.onlineMaxConsecutiveDays}'),
            (tr('Серия реваншей'), '${s.onlineMaxRematchWinStreak}'),
          ],
        ),
        _Section(
          theme: theme,
          icon: Icons.emoji_events_outlined,
          title: tr('Онлайн — достижения в матчах'),
          rows: [
            (tr('Очищено линий/боксов'), '${s.onlineTotalClears}'),
            (tr('Perfect-очисток'), '${s.onlineTotalPerfects}'),
            (tr('Лучшее комбо'), '×${s.onlineBestCombo}'),
            (tr('Лучшая мульти-очистка'), '×${s.onlineMaxMultiClear}'),
            (
              tr('Самый долгий матч'),
              '${s.onlineLongestMatchTurns} '
                  '${plural(s.onlineLongestMatchTurns, one: 'ход', few: 'хода', many: 'ходов')}',
            ),
          ],
        ),
        _Section(
          theme: theme,
          icon: Icons.handshake_outlined,
          title: tr('Онлайн — соперники'),
          rows: [
            (tr('Уникальных соперников'), '${s.onlineUniqueOpponents}'),
            (
              tr('Больше всего матчей с одним'),
              '${s.onlineMostVsSingleOpponent}',
            ),
            (tr('Тем сыграно'), '${s.onlineThemesPlayed.length} / 3'),
            if (themes.isNotEmpty) (tr('Темы'), themes),
          ],
        ),
        _Section(
          theme: theme,
          icon: Icons.sports_esports_outlined,
          title: tr('Офлайн — сводка'),
          rows: [
            (tr('Партий'), '${s.games}'),
            (tr('Побед'), '${s.wins}'),
            (tr('Винрейт'), '$offlineWinrate%'),
            (tr('Рекорд за партию'), '${s.bestScore}'),
            (tr('Лучшая мульти-очистка'), '×${s.maxMultiClear}'),
            (tr('Очищено линий/боксов'), '${s.totalClears}'),
            (tr('Лучшая серия побед'), '${s.bestWinStreak}'),
          ],
        ),
        if (s.onlineOpponents.isNotEmpty)
          _TopOpponents(theme: theme, opponents: s.onlineOpponents),
      ],
    );
  }
}

/// Подсказка-плашка (когда статистики ещё нет).
class _Hint extends StatelessWidget {
  final BlockDuelTheme theme;
  final String text;

  const _Hint({required this.theme, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.panel2,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 18, color: theme.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: theme.muted, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// Секция статистики: заголовок + панель строк «метка → значение».
class _Section extends StatelessWidget {
  final BlockDuelTheme theme;
  final IconData icon;
  final String title;
  final List<(String, String)> rows;

  const _Section({
    required this.theme,
    required this.icon,
    required this.title,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Row(
              children: [
                Icon(icon, size: 18, color: theme.p0),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: theme.panel,
              borderRadius: BorderRadius.circular(theme.cardRadius),
              border: Border.all(color: theme.line),
            ),
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: theme.line),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: Text(
                            rows[i].$1,
                            style: TextStyle(color: theme.muted),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            rows[i].$2,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: theme.ink,
                              fontWeight: FontWeight.w700,
                              fontFamily: theme.fontMono,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Топ соперников по числу сыгранных матчей. Показываем ник (если сохранён),
/// иначе короткий префикс id.
class _TopOpponents extends StatelessWidget {
  final BlockDuelTheme theme;
  final Map<String, OnlineOpponentRecord> opponents;

  const _TopOpponents({required this.theme, required this.opponents});

  @override
  Widget build(BuildContext context) {
    final top = opponents.entries.toList()
      ..sort((a, b) => b.value.count.compareTo(a.value.count));
    final rows = <(String, String)>[
      for (final e in top.take(5))
        (
          e.value.nick.isNotEmpty
              ? displayNick(e.value.nick)
              : tr('Соперник {id}', {
                  'id': e.key.length > 6 ? e.key.substring(0, 6) : e.key,
                }),
          tr('{count} матч., {wins} поб.', {
            'count': e.value.count,
            'wins': e.value.wins,
          }),
        ),
    ];
    return _Section(
      theme: theme,
      icon: Icons.people_outline,
      title: tr('Частые соперники'),
      rows: rows,
    );
  }
}
