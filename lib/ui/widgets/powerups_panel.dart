/// powerups_panel.dart — панель power-ups в игре (View).
///
/// За что отвечает файл:
///   Ряд кнопок расходуемых power-ups (иконка + остаток в инвентаре). Подсветка
///   активного (режим выбора клетки для палочки/бомбы), блокировка при нуле или
///   не своём ходе. Логики нет — клики уходят в [onTap] (обрабатывает экран).
///
/// Соответствие TS: `components/PowerupsPanel.tsx`.
library;

import 'package:flutter/material.dart';

import '../../shop/powerups.dart';
import '../design_tokens.dart';
import '../icons/game_icons.dart';

/// Панель power-ups (одиночные режимы).
class PowerupsPanel extends StatelessWidget {
  /// Токены темы.
  final BlockDuelTheme theme;

  /// Инвентарь: id → количество.
  final Map<String, int> inventory;

  /// Активный power-up в режиме выбора клетки (или `null`).
  final String? active;

  /// Доступны ли клики (ход локального игрока, партия идёт).
  final bool enabled;

  /// Обработчик нажатия по power-up.
  final void Function(String id) onTap;

  /// Создаёт панель power-ups.
  const PowerupsPanel({
    super.key,
    required this.theme,
    required this.inventory,
    required this.active,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      alignment: WrapAlignment.center,
      children: [
        for (final p in powerupDefs)
          _PuButton(
            theme: theme,
            def: p,
            count: inventory[p.id] ?? 0,
            isActive: active == p.id,
            enabled: enabled && (inventory[p.id] ?? 0) > 0,
            onTap: () => onTap(p.id),
          ),
      ],
    );
  }
}

/// Кнопка одного power-up.
class _PuButton extends StatelessWidget {
  final BlockDuelTheme theme;
  final PowerupDef def;
  final int count;
  final bool isActive;
  final bool enabled;
  final VoidCallback onTap;

  const _PuButton({
    required this.theme,
    required this.def,
    required this.count,
    required this.isActive,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dim = !enabled;
    final onAccent = theme.kind == Brightness.dark ? theme.bg : Colors.white;
    final radius = BorderRadius.circular(theme.btnRadius);
    return Tooltip(
      message: '${def.name} — ${def.hint}',
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: isActive,
        label: '${def.name}, осталось $count',
        child: Opacity(
          opacity: dim ? 0.45 : 1,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: isActive
                  ? [
                      BoxShadow(
                        color: theme.p0.withValues(alpha: 0.35),
                        blurRadius: 12,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            child: Material(
              color: isActive ? theme.p0 : theme.panel,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                mouseCursor: enabled
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                onTap: enabled ? onTap : null,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: isActive ? theme.p0 : theme.line),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        powerUpIcon(def.id),
                        size: 18,
                        color: isActive ? onAccent : theme.ink,
                      ),
                      const SizedBox(width: 6),
                      // Остаток — «пилюлей»: читается отдельно от иконки.
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: (isActive ? onAccent : theme.ink).withValues(
                            alpha: 0.12,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            color: isActive ? onAccent : theme.muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            fontFamily: theme.fontMono,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
