/// online_overlays.dart — оверлеи онлайн-матча (View, презентация).
///
/// За что отвечает файл:
///   Презентационные оверлеи поверх живого матча: баннер «соперник отключился»
///   с отсчётом, и финальный оверлей с результатом, ELO-заметкой и панелью
///   ремача. Логики нет — только колбэки наружу.
///
/// Соответствие TS: оверлеи из `screens/OnlineGame.tsx` (opponent-left,
/// result + rematch).
library;

import 'package:flutter/material.dart';

import '../../../l10n/tr.dart';
import '../../../online/online_models.dart';
import '../../decor/mascot.dart';
import '../../design_tokens.dart';

/// Баннер «соперник отключился» сверху экрана.
class OpponentLeftBanner extends StatelessWidget {
  final BlockDuelTheme theme;
  final int? timeoutMs;

  const OpponentLeftBanner({
    super.key,
    required this.theme,
    required this.timeoutMs,
  });

  @override
  Widget build(BuildContext context) {
    final secs = timeoutMs == null ? null : (timeoutMs! / 1000).round();
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: theme.panel,
            borderRadius: BorderRadius.circular(theme.cardRadius),
            border: Border.all(color: theme.bad),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wifi_off, size: 16, color: theme.bad),
              const SizedBox(width: 8),
              Text(
                secs == null
                    ? tr('Соперник отключился, ждём…')
                    : tr('Соперник отключился, ждём {secs} с…', {'secs': secs}),
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 13,
                  fontFamily: theme.fontMono,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Финальный оверлей онлайн-матча: результат + ELO-заметка + ремач + меню.
class OnlineGameOverOverlay extends StatelessWidget {
  final BlockDuelTheme theme;
  final ThemeId themeId;
  final OnlineResult result;
  final int you;
  final bool rematchYours;
  final bool rematchTheirs;
  final VoidCallback onToggleRematch;
  final VoidCallback onMenu;

  /// Текст ошибки связи (реванш недоступен) или `null`.
  final String? connectionError;

  const OnlineGameOverOverlay({
    super.key,
    required this.theme,
    required this.themeId,
    required this.result,
    required this.you,
    required this.rematchYours,
    required this.rematchTheirs,
    required this.onToggleRematch,
    required this.onMenu,
    this.connectionError,
  });

  @override
  Widget build(BuildContext context) {
    final draw = result.winner < 0;
    final won = !draw && result.winner == you;
    final title = draw ? tr('Ничья') : (won ? tr('Победа!') : tr('Поражение'));

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.6),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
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
              Mascot(themeId: themeId, size: 96),
              const SizedBox(height: 8),
              Text(
                title,
                style: TextStyle(
                  // Исход виден и по цвету: победа/поражение/ничья.
                  color: draw ? theme.ink : (won ? theme.good : theme.bad),
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  fontFamily: theme.fontDisplay,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr('счёт {a} : {b}', {
                  'a': result.scores[0],
                  'b': result.scores[1],
                }),
                style: TextStyle(
                  color: theme.muted,
                  fontSize: 15,
                  fontFamily: theme.fontMono,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('рейтинг обновлён'),
                style: TextStyle(color: theme.muted, fontSize: 11),
              ),
              const SizedBox(height: 20),
              if (connectionError != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    connectionError!,
                    key: const Key('online-rematch-error'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.bad, fontSize: 12),
                  ),
                ),
              if (rematchTheirs && !rematchYours)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    tr('Соперник хочет реванш'),
                    style: TextStyle(color: theme.good, fontSize: 12),
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Btn(
                    theme: theme,
                    icon: rematchYours ? Icons.hourglass_empty : Icons.refresh,
                    label: rematchYours ? tr('Ждём…') : tr('Реванш'),
                    primary: !rematchYours,
                    onTap: onToggleRematch,
                  ),
                  const SizedBox(width: 12),
                  _Btn(
                    theme: theme,
                    icon: Icons.arrow_back,
                    label: tr('Меню'),
                    onTap: onMenu,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Кнопка оверлея (основная/призрак) с необязательной иконкой.
class _Btn extends StatelessWidget {
  final BlockDuelTheme theme;
  final String label;
  final IconData? icon;
  final bool primary;
  final VoidCallback onTap;

  const _Btn({
    required this.theme,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = primary
        ? (theme.kind == Brightness.dark ? theme.bg : Colors.white)
        : theme.ink;
    final radius = BorderRadius.circular(theme.btnRadius);
    return Material(
      color: primary ? theme.p0 : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: primary ? null : Border.all(color: theme.line),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
