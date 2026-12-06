/// reward_label.dart — компактная подпись награды: монеты и/или кристаллы (View).
///
/// За что отвечает файл:
///   Единый вид награды «🪙 N · 💎 M» без emoji: иконка валюты + число. Используется
///   в квестах и сезонном пропуске, чтобы награды выглядели одинаково и не
///   зависели от emoji-шрифта платформы. Чистый View, логики нет.
///
/// Ключевой виджет: [RewardLabel] — Row из иконок и чисел; пустая награда
/// (0/0) превращается в «—».
library;

import 'package:flutter/material.dart';

import '../design_tokens.dart';

/// Подпись награды (монеты и/или кристаллы).
class RewardLabel extends StatelessWidget {
  /// Токены темы.
  final BlockDuelTheme theme;

  /// Монеты (0 — не показывать).
  final int coins;

  /// Кристаллы (0 — не показывать).
  final int crystals;

  /// Цвет текста/иконок.
  final Color? color;

  /// Размер шрифта.
  final double fontSize;

  /// Создаёт подпись награды.
  const RewardLabel({
    super.key,
    required this.theme,
    required this.coins,
    required this.crystals,
    this.color,
    this.fontSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? theme.ink;
    final style = TextStyle(
      color: c,
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      fontFamily: theme.fontMono,
    );
    if (coins <= 0 && crystals <= 0) return Text('—', style: style);
    final iconSize = fontSize + 3;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (coins > 0) ...[
          Icon(Icons.monetization_on_outlined, size: iconSize, color: c),
          const SizedBox(width: 3),
          Text('$coins', style: style),
        ],
        if (coins > 0 && crystals > 0) const SizedBox(width: 8),
        if (crystals > 0) ...[
          Icon(Icons.diamond_outlined, size: iconSize, color: c),
          const SizedBox(width: 3),
          Text('$crystals', style: style),
        ],
      ],
    );
  }
}
