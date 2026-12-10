/// leaderboard_screen.dart — таблица лидеров ELO (View).
///
/// За что отвечает файл:
///   `/leaderboard`. Подписывается на [LeaderboardNotifier] (id из профиля),
///   рисует топ игроков и отдельную строку «мой ранг», если игрок вне топа.
///   Чистый View: данные из ViewModel, навигация — go_router.
///
/// Соответствие TS: `screens/LeaderboardScreen.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/tr.dart';
import '../../../online/leaderboard_notifier.dart';
import '../../../online/online_models.dart';
import '../../../profile/display_nick.dart';
import '../../../profile/profile_controller.dart';
import '../../design_tokens.dart';
import '../../widgets/avatar_view.dart';
import '../../widgets/screen_scaffold.dart';

/// Экран таблицы лидеров.
class LeaderboardScreen extends ConsumerWidget {
  /// Создаёт экран.
  const LeaderboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    final myId = ref.watch(profileControllerProvider.select((p) => p.id));
    final board = ref.watch(leaderboardProvider(myId));
    final notifier = ref.read(leaderboardProvider(myId).notifier);

    final inTop = board.entries.any((e) => e.id == myId);

    return ScreenScaffold(
      title: tr('Таблица лидеров'),
      theme: tokens,
      onBack: () => context.go('/online'),
      children: [
        if (board.offline && board.entries.isEmpty) ...[
          _OfflineState(tokens: tokens, onRetry: notifier.retry),
        ] else if (!board.connected && board.entries.isEmpty) ...[
          const SizedBox(height: 40),
          Center(child: CircularProgressIndicator(color: tokens.p0)),
          const SizedBox(height: 14),
          Center(
            child: Text(
              tr('Загрузка таблицы…'),
              style: TextStyle(color: tokens.muted, fontSize: 13),
            ),
          ),
        ] else if (board.entries.isEmpty) ...[
          const SizedBox(height: 40),
          Icon(Icons.emoji_events_outlined, size: 48, color: tokens.muted),
          const SizedBox(height: 12),
          Center(
            child: Text(
              tr('Пока никто не сыграл онлайн.\nСтань первым в рейтинге!'),
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.muted, fontSize: 14, height: 1.4),
            ),
          ),
        ] else ...[
          // Связь пропала, но данные уже были — показываем их с пометкой.
          if (board.offline) ...[
            _OfflineBanner(tokens: tokens, onRetry: notifier.retry),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 4),
          // Шапка колонок: расшифровка правой части строки.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
            child: Row(
              children: [
                Text(
                  tr('ИГРОК'),
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
                const Spacer(),
                Text(
                  tr('ELO · В/П/Н'),
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < board.entries.length; i++)
            _Row(
              tokens: tokens,
              rank: i + 1,
              entry: board.entries[i],
              me: board.entries[i].id == myId,
            ),
          if (!inTop && board.you != null && board.yourRank != null) ...[
            const SizedBox(height: 12),
            Text(
              tr('Ваше место'),
              style: TextStyle(color: tokens.muted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            _Row(
              tokens: tokens,
              rank: board.yourRank!,
              entry: board.you!,
              me: true,
            ),
          ],
          const SizedBox(height: 12),
          Text(
            tr('всего игроков: {total}', {'total': board.total}),
            style: TextStyle(
              color: tokens.muted,
              fontSize: 11,
              fontFamily: tokens.fontMono,
            ),
          ),
        ],
      ],
    );
  }
}

/// Строка таблицы: ранг, аватар, ник, ELO, W/L/D.
class _Row extends StatelessWidget {
  final BlockDuelTheme tokens;
  final int rank;
  final LeaderboardEntry entry;
  final bool me;

  const _Row({
    required this.tokens,
    required this.rank,
    required this.entry,
    required this.me,
  });

  /// Цвет медали для топ-3 (золото/серебро/бронза), иначе `null`.
  static Color? _medal(int rank) => switch (rank) {
    1 => const Color(0xFFE5B73B),
    2 => const Color(0xFFA9B4C2),
    3 => const Color(0xFFC77D4A),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final medal = _medal(rank);
    return Semantics(
      label:
          tr('Место {rank}, {nick}, ELO {elo}', {
            'rank': rank,
            'nick': displayNick(entry.nick),
            'elo': entry.elo,
          }) +
          (me ? tr(', это вы') : ''),
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: me
              ? Color.alphaBlend(
                  tokens.p0.withValues(alpha: 0.10),
                  tokens.panel,
                )
              : tokens.panel,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.all(
            color: me ? tokens.p0 : tokens.line,
            width: me ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: medal != null
                  ? Icon(Icons.workspace_premium, size: 22, color: medal)
                  : Text(
                      '$rank',
                      style: TextStyle(
                        color: tokens.muted,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        fontFamily: tokens.fontMono,
                      ),
                    ),
            ),
            AvatarView(value: entry.avatar, size: 22, color: tokens.ink),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      displayNick(entry.nick),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (me) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.p0.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tr('вы'),
                        style: TextStyle(
                          color: tokens.p0,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${entry.elo}',
                  style: TextStyle(
                    color: tokens.p0,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    fontFamily: tokens.fontMono,
                  ),
                ),
                Text(
                  '${entry.wins}/${entry.losses}/${entry.draws}',
                  style: TextStyle(
                    color: tokens.muted,
                    fontSize: 10.5,
                    fontFamily: tokens.fontMono,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Полноэкранное состояние «нет соединения» (данных ещё не было).
class _OfflineState extends StatelessWidget {
  final BlockDuelTheme tokens;
  final VoidCallback onRetry;

  const _OfflineState({required this.tokens, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        children: [
          Icon(Icons.wifi_off_rounded, size: 52, color: tokens.muted),
          const SizedBox(height: 14),
          Text(
            tr('Нет соединения с сервером'),
            style: TextStyle(
              color: tokens.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              fontFamily: tokens.fontDisplay,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('Проверьте интернет и попробуйте снова.'),
            textAlign: TextAlign.center,
            style: TextStyle(color: tokens.muted, fontSize: 13, height: 1.4),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('leaderboard-retry'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: Text(tr('Повторить')),
            style: FilledButton.styleFrom(backgroundColor: tokens.p0),
          ),
        ],
      ),
    );
  }
}

/// Узкий баннер «связь потеряна» над уже загруженной таблицей.
class _OfflineBanner extends StatelessWidget {
  final BlockDuelTheme tokens;
  final VoidCallback onRetry;

  const _OfflineBanner({required this.tokens, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
      decoration: BoxDecoration(
        color: tokens.panel2,
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        border: Border.all(color: tokens.bad),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off_rounded, size: 16, color: tokens.bad),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              tr('Нет соединения — показаны последние данные'),
              style: TextStyle(color: tokens.ink, fontSize: 12),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(tr('Повторить'))),
        ],
      ),
    );
  }
}
