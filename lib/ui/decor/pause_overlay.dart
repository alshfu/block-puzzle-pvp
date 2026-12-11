/// pause_overlay.dart — оверлей паузы (View, декоративный слой).
///
/// За что отвечает файл:
///   Порт `src/ui/components/PauseOverlay.tsx` (+ `.overlay`/`.pause-card`).
///   Полупрозрачный затемняющий слой с блюром и карточкой: заголовок «Пауза» и
///   три кнопки — продолжить / новая игра / в меню. Чистый View: только колбэки.
///
/// Соответствие TS: `components/PauseOverlay.tsx`.
library;

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../l10n/tr.dart';
import '../design_tokens.dart';
import '../responsive.dart';
import '../widgets/scaled_box.dart';

/// Оверлей паузы с тремя действиями.
class PauseOverlay extends StatelessWidget {
  /// Токены темы.
  final BlockDuelTheme theme;

  /// Продолжить партию.
  final VoidCallback onResume;

  /// Начать новую игру.
  final VoidCallback onRestart;

  /// Выйти в меню.
  final VoidCallback onExit;

  /// Создаёт оверлей паузы.
  const PauseOverlay({
    super.key,
    required this.theme,
    required this.onResume,
    required this.onRestart,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    // На большом окне карточка растёт тем же коэффициентом, что и партия.
    final scale = desktopScale(MediaQuery.sizeOf(context));
    final card = _card();
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: scale > 1
              ? ScaledBox(width: 320, scale: scale, child: card)
              : card,
        ),
      ),
    );
  }

  /// Карточка паузы: заголовок и три кнопки.
  Widget _card() {
    return Container(
      constraints: const BoxConstraints(maxWidth: 320),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(color: theme.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 32,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.pause_circle_outline, size: 40, color: theme.p0),
          const SizedBox(height: 8),
          Text(
            tr('Пауза'),
            style: TextStyle(
              color: theme.ink,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              fontFamily: theme.fontMono,
            ),
          ),
          const SizedBox(height: 16),
          _PauseButton(
            theme: theme,
            icon: Icons.play_arrow_rounded,
            label: tr('Продолжить'),
            primary: true,
            onTap: onResume,
          ),
          const SizedBox(height: 10),
          _PauseButton(
            theme: theme,
            icon: Icons.refresh,
            label: tr('Новая игра'),
            primary: false,
            onTap: onRestart,
          ),
          const SizedBox(height: 10),
          _PauseButton(
            theme: theme,
            icon: Icons.arrow_back,
            label: tr('В меню'),
            primary: false,
            onTap: onExit,
          ),
        ],
      ),
    );
  }
}

/// Кнопка оверлея паузы: основная (залитая) или «призрак».
class _PauseButton extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;

  const _PauseButton({
    required this.theme,
    required this.label,
    required this.icon,
    required this.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: primary ? theme.p0 : Colors.transparent,
        borderRadius: BorderRadius.circular(theme.btnRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(theme.btnRadius),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(theme.btnRadius),
              border: primary ? null : Border.all(color: theme.line),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 20,
                  color: primary ? theme.onAccent : theme.ink,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: TextStyle(
                    color: primary ? theme.onAccent : theme.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
