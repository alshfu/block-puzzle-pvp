/// turn_timer.dart — индикатор blitz-таймера хода (View).
///
/// За что отвечает файл:
///   Показывает оставшееся время хода человека: полоса прогресса
///   (remaining/limit) и число секунд. Цвет — цвет текущего игрока, при
///   нехватке времени (≤ 3 c) переключается на «тревожный». Чистый View поверх
///   [GameState]; логики отсчёта нет (она в ViewModel).
///
/// Соответствие TS: `components/TurnTimer.tsx`.
library;

import 'package:flutter/material.dart';

import '../../game/game_state.dart';
import '../../l10n/tr.dart';
import '../design_tokens.dart';

/// Порог «тревожного» цвета таймера (секунды).
const double _alarmThreshold = 3;

/// Индикатор времени на текущий ход.
class TurnTimer extends StatelessWidget {
  /// Состояние партии.
  final GameState state;

  /// Токены темы.
  final BlockDuelTheme theme;

  /// Создаёт индикатор таймера.
  const TurnTimer({super.key, required this.state, required this.theme});

  @override
  Widget build(BuildContext context) {
    // Скрыт, если таймер выключен/некорректен или партия окончена. Проверка
    // `turnLimit > 0` заодно исключает деление на ноль → NaN → assert в
    // LinearProgressIndicator (на практике turnLimit — blitz-секунды или бесконеч.).
    if (!state.turnLimit.isFinite || state.turnLimit <= 0 || state.gameOver) {
      return const SizedBox.shrink();
    }
    final ratio = (state.turnRemaining / state.turnLimit).clamp(0.0, 1.0);
    final low = state.turnRemaining <= _alarmThreshold;
    final color = low ? theme.bad : theme.playerColor(state.current);

    // Полоса плавно догоняет значение (тик ViewModel — дискретный), а при
    // нехватке времени рядом с числом появляется иконка: тревога не держится
    // только на смене цвета.
    final wholeSeconds = state.turnRemaining.clamp(0, 999).round();
    return Semantics(
      label: tr('Время на ход'),
      value:
          '$wholeSeconds '
          '${plural(wholeSeconds, one: 'секунда', few: 'секунды', many: 'секунд')}',
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(theme.btnRadius),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: ratio),
                duration: const Duration(milliseconds: 150),
                builder: (context, v, _) => LinearProgressIndicator(
                  value: v,
                  minHeight: 8,
                  backgroundColor: theme.panel2,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (low) ...[
            Icon(Icons.timer_outlined, size: 16, color: color),
            const SizedBox(width: 4),
          ],
          SizedBox(
            width: 48,
            child: Text(
              tr('{t} с', {
                't': state.turnRemaining.clamp(0, 999).toStringAsFixed(1),
              }),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                fontFamily: theme.fontMono,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
