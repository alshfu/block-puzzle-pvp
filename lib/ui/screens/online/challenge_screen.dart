/// challenge_screen.dart — «Сыграй против ИИ в эфире» (View, для зрителя).
///
/// За что отвечает файл:
///   Страница по ссылке из описания трансляции (`/#/challenge`). Зритель встаёт
///   в очередь ([ChallengeNotifier.join]), видит своё место и статус эфира, а
///   когда ведущий освобождается — попадает в обычный онлайн-матч против ИИ
///   ведущего; партия показывается в эфире. Интерфейс на английском: эфир
///   рассчитан на международную аудиторию. Логики нет — только состояние
///   [challengeProvider] и навигация.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../online/challenge_notifier.dart';
import '../../../online/lobby_reason.dart';
import '../../../online/online_models.dart';
import '../../../profile/display_nick.dart';
import '../../../profile/profile_controller.dart';
import '../../design_tokens.dart';
import '../../widgets/screen_scaffold.dart';

/// Экран очереди зрителя.
class ChallengeScreen extends ConsumerWidget {
  /// Создаёт экран.
  const ChallengeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    final state = ref.watch(challengeProvider);
    final vm = ref.read(challengeProvider.notifier);
    final me = OnlineProfile.fromProfile(ref.watch(profileControllerProvider));

    // Матч создан — уходим в обычный экран онлайн-матча.
    ref.listen(challengeProvider, (prev, next) {
      if (next is ChallengeMatched) {
        context.go(
          '/online/game/${next.roomId}',
          extra: OnlineGameArgs(
            opponent: next.opponent,
            me: next.me ?? me,
            token: next.token,
            returnTo: '/challenge',
          ),
        );
      }
    });

    return ScreenScaffold(
      title: 'Play the stream AI',
      theme: tokens,
      onBack: () {
        vm.leave();
        context.go('/');
      },
      children: [
        const SizedBox(height: 4),
        _card(
          tokens,
          children: [
            Icon(Icons.smart_toy, size: 28, color: tokens.p0),
            const SizedBox(height: 6),
            Text(
              'Beat the AI live on stream',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: tokens.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Join the queue. When the current game on the stream ends, the '
              'next player in line faces the AI — and everyone watches. '
              'You play as ${displayNick(me.nick)}.',
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.muted, fontSize: 14, height: 1.4),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ..._body(tokens, state, vm, me),
      ],
    );
  }

  /// Содержимое под карточкой-описанием в зависимости от состояния очереди.
  List<Widget> _body(
    BlockDuelTheme tokens,
    ChallengeState state,
    ChallengeNotifier vm,
    OnlineProfile me,
  ) {
    switch (state) {
      case ChallengeQueued(:final position, :final waitedSec, :final live):
        return [
          _card(
            tokens,
            children: [
              Text(
                position == 1 ? 'You are next!' : 'You are #$position in line',
                key: const Key('challenge-position'),
                style: TextStyle(
                  color: tokens.p0,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                live
                    ? 'Keep this page open — your game starts automatically '
                          'when the current one ends.'
                    : 'The stream host is offline right now. You keep your '
                          'place and will play when the stream is back.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.muted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Waiting ${waitedSec}s',
                style: TextStyle(color: tokens.muted, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _button(
            tokens,
            label: 'Leave the queue',
            ghost: true,
            onTap: vm.leave,
          ),
        ];
      case ChallengeMatched():
        return [
          _card(
            tokens,
            children: [
              Text(
                'Your game is starting…',
                style: TextStyle(color: tokens.ink, fontSize: 16),
              ),
            ],
          ),
        ];
      case ChallengeError(:final reason):
        return [
          _card(
            tokens,
            children: [
              Text(
                'Could not join: ${lobbyReasonText(reason)}',
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens.bad, fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _button(tokens, label: 'Try again', onTap: () => vm.join(me)),
        ];
      case ChallengeIdle() || ChallengeHosting() || ChallengeNone():
        return [
          _button(
            tokens,
            label: 'Join the queue',
            buttonKey: const Key('challenge-join'),
            onTap: () => vm.join(me),
          ),
        ];
    }
  }

  /// Карточка-панель.
  Widget _card(BlockDuelTheme tokens, {required List<Widget> children}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: tokens.panel,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.all(color: tokens.line),
        ),
        child: Column(children: children),
      );

  /// Крупная кнопка действия ([ghost] — второстепенная, контурная).
  Widget _button(
    BlockDuelTheme tokens, {
    required String label,
    required VoidCallback onTap,
    Key? buttonKey,
    bool ghost = false,
  }) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.btnRadius),
    );
    const padding = EdgeInsets.symmetric(vertical: 16);
    const textStyle = TextStyle(fontSize: 16, fontWeight: FontWeight.w800);
    return SizedBox(
      width: double.infinity,
      child: ghost
          ? OutlinedButton(
              key: buttonKey,
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.ink,
                side: BorderSide(color: tokens.line),
                padding: padding,
                shape: shape,
                textStyle: textStyle,
              ),
              child: Text(label),
            )
          : FilledButton(
              key: buttonKey,
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: tokens.p0,
                padding: padding,
                shape: shape,
                textStyle: textStyle,
              ),
              child: Text(label),
            ),
    );
  }
}
