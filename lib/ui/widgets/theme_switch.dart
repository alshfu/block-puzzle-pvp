/// theme_switch.dart — переключатель темы (View).
///
/// За что отвечает файл:
///   Ряд из трёх чипов (neutral/candy/night). Тап выбирает тему — команда уходит
///   в ViewModel [ThemeController]. Чистый View: читает текущую тему из
///   провайдера, рисует, пробрасывает намерение; логики смены здесь нет.
///
/// Соответствие TS: `components/ThemeSwitch.tsx`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/tr.dart';
import '../design_tokens.dart';
import '../theme/custom_themes_controller.dart';
import '../theme/theme_controller.dart';

/// Компактный переключатель тем: пресеты + сохранённые кастомные темы (§ 10.2).
class ThemeSwitch extends ConsumerWidget {
  /// Создаёт переключатель темы.
  const ThemeSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(themeControllerProvider);
    final customState = ref.watch(customThemesControllerProvider);
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    final customEquipped = customState.equippedId;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        // Пресеты: выбор пресета снимает кастомную тему.
        for (final id in themeOrder)
          _ThemeChip(
            theme: blockDuelThemes[id]!,
            selected: customEquipped == null && id == current,
            ink: tokens.ink,
            line: tokens.line,
            onTap: () {
              ref.read(themeControllerProvider.notifier).select(id);
              ref.read(customThemesControllerProvider.notifier).unequip();
            },
          ),
        // Кастомные темы (надеваются поверх пресета).
        for (final ct in customState.themes)
          _ThemeChip(
            theme: ct.toTokens(),
            selected: customEquipped == ct.id,
            ink: tokens.ink,
            line: tokens.line,
            onTap: () =>
                ref.read(customThemesControllerProvider.notifier).equip(ct.id),
          ),
      ],
    );
  }
}

/// Один чип темы: образец палитры + название, подсветка выбранного.
class _ThemeChip extends StatelessWidget {
  final BlockDuelTheme theme;
  final bool selected;
  final Color ink;
  final Color line;
  final VoidCallback onTap;

  const _ThemeChip({
    required this.theme,
    required this.selected,
    required this.ink,
    required this.line,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: tr('Тема: {theme}', {'theme': tr(theme.label)}),
      child: InkWell(
        borderRadius: BorderRadius.circular(theme.btnRadius),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: theme.panel,
            borderRadius: BorderRadius.circular(theme.btnRadius),
            border: Border.all(
              color: selected ? theme.p0 : line,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(theme.p0),
              const SizedBox(width: 3),
              _dot(theme.p1),
              const SizedBox(width: 8),
              Text(
                tr(theme.label),
                style: TextStyle(
                  color: theme.ink,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              if (selected) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_circle, size: 14, color: theme.p0),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}
