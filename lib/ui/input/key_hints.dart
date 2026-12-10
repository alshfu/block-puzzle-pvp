/// key_hints.dart — компактная подсказка по управлению (View, ввод).
///
/// За что отвечает файл:
///   Маленькая панель «клавиши и мышь» для оверлея паузы на десктопе: игрок
///   нажал Esc/P и видит, чем управлять. Строки переводятся через `tr()`
///   (словарь — `lib/l10n/en/game_input.dart`). Чистый View без логики.
///
/// Ключевые элементы:
///   [isDesktopPlatform] — показывать ли подсказку (Windows / Linux / macOS;
///                         на web — по ОС браузера, то есть не на телефонах).
///   [keyHintRows]       — строки «клавиши → действие» (раскладка из
///                         `game_input.dart` и `piece_mouse_shortcuts.dart`).
///   [KeyHintPanel]      — сама панель.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/tr.dart';
import '../design_tokens.dart';

/// Десктопная ли платформа (клавиатура и мышь — основной ввод).
bool get isDesktopPlatform => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.linux ||
  TargetPlatform.macOS => true,
  _ => false,
};

/// Строки подсказки: слева клавиши/кнопки, справа действие. [flip] — включено
/// ли отражение правилами партии; [pause] — есть ли пауза (офлайн).
List<({String keys, String action})> keyHintRows({
  required bool flip,
  bool pause = true,
}) => [
  (keys: '1 2 3 · Tab', action: tr('выбрать фигуру')),
  (keys: tr('R · колесо · правая кнопка'), action: tr('повернуть')),
  if (flip) (keys: tr('F · средняя кнопка'), action: tr('отразить')),
  (keys: tr('Стрелки · WASD'), action: tr('двигать цель')),
  (keys: tr('Enter · Пробел · клик'), action: tr('поставить')),
  (keys: 'Esc', action: pause ? tr('снять выбор / пауза') : tr('снять выбор')),
  if (pause) (keys: 'P', action: tr('пауза / продолжить')),
];

/// Панель-подсказка по управлению.
class KeyHintPanel extends StatelessWidget {
  /// Токены темы.
  final BlockDuelTheme theme;

  /// Включено ли отражение правилами партии.
  final bool flip;

  /// Есть ли пауза (офлайн).
  final bool pause;

  /// Создаёт панель.
  const KeyHintPanel({
    super.key,
    required this.theme,
    required this.flip,
    this.pause = true,
  });

  @override
  Widget build(BuildContext context) {
    final rows = keyHintRows(flip: flip, pause: pause);
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: theme.panel,
        borderRadius: BorderRadius.circular(theme.btnRadius),
        border: Border.all(color: theme.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            tr('Управление'),
            style: TextStyle(
              color: theme.ink,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1.5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.keys,
                      style: TextStyle(
                        color: theme.ink,
                        fontSize: 11,
                        fontFamily: theme.fontMono,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      row.action,
                      textAlign: TextAlign.right,
                      style: TextStyle(color: theme.muted, fontSize: 11),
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
