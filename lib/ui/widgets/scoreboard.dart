/// scoreboard.dart — карточки счёта обоих игроков (View).
///
/// За что отвечает файл:
///   Показывает имя, счёт и комбо каждого игрока; активного игрока подсвечивает
///   его цветом. Чистый View поверх [GameState]; логики нет.
///
/// Соответствие TS: `components/Scoreboard.tsx` + `PlayerCard.tsx`.
library;

import 'package:flutter/material.dart';

import '../../game/game_state.dart';
import '../../l10n/tr.dart';
import '../design_tokens.dart';

/// Ряд из двух карточек игроков.
class Scoreboard extends StatelessWidget {
  /// Состояние партии.
  final GameState state;

  /// Токены темы.
  final BlockDuelTheme theme;

  /// Соло-режим (аркада): показываем только карточку игрока 0.
  final bool solo;

  /// Подписи игроков вместо имён из состояния (индексы 0/1). `null` — имена
  /// из [GameState]. Нужны «Авто-шоу», где интерфейс кадра англоязычный.
  final List<String>? names;

  /// Подпись активного игрока после имени («ход»).
  final String turnLabel;

  /// Создаёт скорборд.
  const Scoreboard({
    super.key,
    required this.state,
    required this.theme,
    this.solo = false,
    this.names,
    this.turnLabel = 'ход',
  });

  /// Карточка игрока [player] с подписями этого скорборда.
  Widget _card(int player) => _PlayerCard(
    state: state,
    player: player,
    theme: theme,
    name: names?[player],
    turnLabel: turnLabel,
  );

  @override
  Widget build(BuildContext context) {
    if (solo) {
      return _card(0);
    }
    return Row(
      children: [
        Expanded(child: _card(0)),
        const SizedBox(width: 10),
        Expanded(child: _card(1)),
      ],
    );
  }
}

/// Карточка одного игрока.
class _PlayerCard extends StatelessWidget {
  final GameState state;
  final int player;
  final BlockDuelTheme theme;

  /// Подпись вместо имени из состояния (`null` — имя игрока).
  final String? name;

  /// Подпись активного игрока после имени.
  final String turnLabel;

  const _PlayerCard({
    required this.state,
    required this.player,
    required this.theme,
    required this.turnLabel,
    this.name,
  });

  @override
  Widget build(BuildContext context) {
    final p = state.players[player];
    // Имена «Ты»/«Бот»/«Игрок 1» и ник по умолчанию создаются на русском и
    // переводятся здесь; свои ники в словаре не значатся и идут как есть.
    final label = name ?? tr(p.name);
    final active = !state.gameOver && state.current == player;
    final color = theme.playerColor(player);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      // Плавная смена подсветки активного игрока + мягкое свечение: ход
      // читается с первого взгляда, без резкого «мигания» рамки.
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.cardRadius),
        border: Border.all(
          color: active ? color : theme.line,
          width: active ? 2 : 1,
        ),
        boxShadow: active
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.28),
                  blurRadius: 14,
                  spreadRadius: 0,
                ),
              ]
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active ? '$label · ${tr(turnLabel)}' : label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: theme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${p.score}'
                  '${p.combo > 1 ? '  ×${p.combo}' : ''}',
                  style: TextStyle(
                    color: active ? color : theme.muted,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFamily: theme.fontMono,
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
