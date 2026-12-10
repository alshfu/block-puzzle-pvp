/// daily_screen.dart — экран ежедневных квестов (View).
///
/// За что отвечает файл:
///   Показывает квесты на сегодня с прогресс-полосой и кнопкой получения
///   награды. Чистый View: данные и команды — из [DailyController]; определения
///   квестов — из пула. Логика прогресса/наград — во ViewModel.
///
/// Соответствие TS: `screens/DailyScreen.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../daily/daily.dart';
import '../../daily/daily_controller.dart';
import '../../l10n/tr.dart';
import '../design_tokens.dart';
import '../widgets/game_glyph.dart';
import '../widgets/reward_label.dart';
import '../widgets/screen_scaffold.dart';

/// Экран ежедневных квестов.
class DailyScreen extends ConsumerWidget {
  /// Создаёт экран ежедневных квестов.
  const DailyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context).extension<BlockDuelTheme>()!;
    final daily = ref.watch(dailyControllerProvider);
    final ctrl = ref.read(dailyControllerProvider.notifier);
    // Открытие экрана после полуночи должно показать новый набор квестов:
    // провайдер keepAlive не пересобирается сам. refreshDay() идемпотентен
    // (ротирует только при смене дня); зовём после кадра, не мутируя в build.
    WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.refreshDay());

    return ScreenScaffold(
      title: tr('Ежедневные квесты'),
      theme: theme,
      onBack: () => context.go('/'),
      children: [
        Row(
          children: [
            Icon(Icons.schedule, size: 14, color: theme.muted),
            const SizedBox(width: 6),
            Text(
              tr('Обновляются каждый день в 00:00'),
              style: TextStyle(color: theme.muted, fontSize: 12),
            ),
            const Spacer(),
            Text(
              '${daily.claimed.length}/${daily.questIds.length}',
              style: TextStyle(
                color: theme.muted,
                fontSize: 12,
                fontFamily: theme.fontMono,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final id in daily.questIds)
          if (questById(id) case final quest?)
            _QuestTile(
              theme: theme,
              quest: quest,
              progress: daily.progress[id] ?? 0,
              claimed: daily.claimed.contains(id),
              onClaim: () => ctrl.claim(id),
            ),
      ],
    );
  }
}

/// Плитка одного квеста с прогрессом и кнопкой награды.
class _QuestTile extends StatelessWidget {
  final BlockDuelTheme theme;
  final DailyQuest quest;
  final int progress;
  final bool claimed;
  final VoidCallback onClaim;

  const _QuestTile({
    required this.theme,
    required this.quest,
    required this.progress,
    required this.claimed,
    required this.onClaim,
  });

  @override
  Widget build(BuildContext context) {
    final ratio = (progress / quest.target).clamp(0.0, 1.0);
    final done = progress >= quest.target;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(
          color: done ? theme.good : theme.line,
          width: done ? 2 : 1,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.ink.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(theme.btnRadius),
                ),
                child: GameGlyph(
                  quest.icon,
                  size: 24,
                  color: done ? theme.good : theme.ink,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(quest.title),
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    RewardLabel(
                      theme: theme,
                      coins: quest.reward,
                      crystals: 0,
                      color: theme.muted,
                    ),
                  ],
                ),
              ),
              _ClaimButton(
                theme: theme,
                claimed: claimed,
                done: done,
                onClaim: onClaim,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(theme.btnRadius),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: ratio),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOutCubic,
                    builder: (context, v, _) => LinearProgressIndicator(
                      value: v,
                      minHeight: 8,
                      backgroundColor: theme.panel2,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        done ? theme.good : theme.p0,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${progress.clamp(0, quest.target)}/${quest.target}',
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 12,
                  fontFamily: theme.fontMono,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Кнопка получения награды (или метка «получено»).
class _ClaimButton extends StatelessWidget {
  final BlockDuelTheme theme;
  final bool claimed;
  final bool done;
  final VoidCallback onClaim;

  const _ClaimButton({
    required this.theme,
    required this.claimed,
    required this.done,
    required this.onClaim,
  });

  @override
  Widget build(BuildContext context) {
    if (claimed) {
      return Tooltip(
        message: tr('Награда получена'),
        child: Icon(Icons.check_circle, color: theme.good, size: 24),
      );
    }
    return Material(
      color: done ? theme.p0 : theme.panel2,
      borderRadius: BorderRadius.circular(theme.btnRadius),
      child: InkWell(
        borderRadius: BorderRadius.circular(theme.btnRadius),
        onTap: done ? onClaim : null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            tr('Забрать'),
            style: TextStyle(
              color: done
                  ? (theme.kind == Brightness.dark
                        ? const Color(0xFF0B0E13)
                        : Colors.white)
                  : theme.muted,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
