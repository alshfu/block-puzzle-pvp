/// achievements_screen.dart — экран достижений (View).
///
/// За что отвечает файл:
///   Все достижения, сгруппированные по категориям, с прогресс-барами, скрытыми
///   (иконка «?» до разблокировки) и наградой XP. Чистый View: каталог из
///   [achievementDefinitions], прогресс — из [AchievementsController].
///
/// Соответствие TS: `screens/AchievementsScreen.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../achievements/achievement.dart';
import '../../achievements/achievements_controller.dart';
import '../../achievements/definitions.dart';
import '../../l10n/tr.dart';
import '../design_tokens.dart';
import '../responsive.dart';
import '../widgets/card_grid.dart';
import '../widgets/game_glyph.dart';
import '../widgets/screen_scaffold.dart';

/// Заголовки категорий.
const Map<AchievementCategory, String> _categoryTitles = {
  AchievementCategory.single: 'Вехи',
  AchievementCategory.progressive: 'Прогресс',
  AchievementCategory.series: 'Серии побед',
  AchievementCategory.hidden: 'Секреты',
  AchievementCategory.online: 'Онлайн PvP',
};

/// Экран достижений.
class AchievementsScreen extends ConsumerWidget {
  /// Создаёт экран достижений.
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    final progress = ref.watch(achievementsControllerProvider);
    final unlockedCount = progress.values.where((p) => p.unlocked).length;
    final columns = contentGridColumns(
      // Экран собирается на макетном холсте (см. ScreenScaffold).
      desktopCanvasSize(MediaQuery.sizeOf(context)).width,
    );

    return ScreenScaffold(
      title: tr('Достижения · {done}/{total}', {
        'done': unlockedCount,
        'total': achievementDefinitions.length,
      }),
      theme: theme,
      onBack: () => context.go('/'),
      children: [
        _OverallCard(
          theme: theme,
          unlocked: unlockedCount,
          total: achievementDefinitions.length,
        ),
        const SizedBox(height: 8),
        for (final category in AchievementCategory.values)
          ..._categorySection(theme, category, progress, columns),
      ],
    );
  }

  List<Widget> _categorySection(
    BlockDuelTheme theme,
    AchievementCategory category,
    Map<String, AchProgress> progress,
    int columns,
  ) {
    final defs = achievementDefinitions
        .where((a) => a.category == category)
        .toList();
    if (defs.isEmpty) return const [];
    final done = defs.where((a) => progress[a.id]?.unlocked ?? false).length;
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 8),
        child: Row(
          children: [
            Text(
              tr(_categoryTitles[category]!).toUpperCase(),
              style: TextStyle(
                color: theme.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 1,
              ),
            ),
            const Spacer(),
            Text(
              '$done/${defs.length}',
              style: TextStyle(
                color: theme.muted,
                fontSize: 11,
                fontFamily: theme.fontMono,
              ),
            ),
          ],
        ),
      ),
      // Широкое окно — плитки в несколько колонок (телефон: одна, как было).
      ...cardRows([
        for (final a in defs)
          _AchievementTile(
            theme: theme,
            def: a,
            progress: progress[a.id] ?? const AchProgress(),
          ),
      ], columns: columns),
    ];
  }
}

/// Плитка одного достижения с прогрессом.
class _AchievementTile extends StatelessWidget {
  final BlockDuelTheme theme;
  final AchievementDef def;
  final AchProgress progress;

  const _AchievementTile({
    required this.theme,
    required this.def,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final unlocked = progress.unlocked;
    final secret = def.hidden && !unlocked;
    final icon = def.icon;
    final title = secret ? '???' : tr(def.title);
    final description = secret
        ? tr('разблокируй, чтобы узнать')
        : tr(def.description);
    final showBar = !secret && def.total > 1 && !unlocked;
    final current = progress.current.clamp(0, def.total);

    // Заблокированные не гасим через Opacity (падает контраст текста) —
    // приглушается только иконка; заголовок остаётся читаемым.
    return Semantics(
      label:
          '$title. $description. ${unlocked ? tr('получено') : tr('не получено')}',
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: theme.panel,
          borderRadius: BorderRadius.circular(theme.cardRadius),
          border: Border.all(
            color: unlocked ? theme.p0 : theme.line,
            width: unlocked ? 2 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: (unlocked ? theme.p0 : theme.ink).withValues(
                  alpha: unlocked ? 0.14 : 0.06,
                ),
                borderRadius: BorderRadius.circular(theme.btnRadius),
              ),
              child: secret
                  ? Icon(Icons.help_outline, size: 24, color: theme.muted)
                  : Opacity(
                      opacity: unlocked ? 1 : 0.45,
                      child: GameGlyph(
                        icon,
                        size: 24,
                        color: unlocked ? theme.p0 : theme.ink,
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    description,
                    style: TextStyle(color: theme.muted, fontSize: 11.5),
                  ),
                  if (showBar) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: current / def.total),
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeOutCubic,
                        builder: (context, v, _) => LinearProgressIndicator(
                          value: v,
                          minHeight: 5,
                          backgroundColor: theme.line,
                          valueColor: AlwaysStoppedAnimation(theme.p0),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$current / ${def.total}',
                      style: TextStyle(
                        color: theme.muted,
                        fontSize: 10,
                        fontFamily: theme.fontMono,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '+${def.rewardXp} XP',
                  style: TextStyle(
                    color: theme.p0,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFamily: theme.fontMono,
                  ),
                ),
                if (unlocked)
                  Icon(Icons.check_circle, color: theme.good, size: 18),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Сводная карточка: сколько достижений получено всего.
class _OverallCard extends StatelessWidget {
  final BlockDuelTheme theme;
  final int unlocked;
  final int total;

  const _OverallCard({
    required this.theme,
    required this.unlocked,
    required this.total,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = total == 0 ? 0.0 : unlocked / total;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
      ),
      child: Row(
        children: [
          Icon(Icons.emoji_events_outlined, size: 32, color: theme.p0),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Получено {unlocked} из {total}', {
                    'unlocked': unlocked,
                    'total': total,
                  }),
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(theme.btnRadius),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: ratio),
                    duration: const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => LinearProgressIndicator(
                      value: v,
                      minHeight: 8,
                      backgroundColor: theme.panel2,
                      valueColor: AlwaysStoppedAnimation(theme.p0),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
