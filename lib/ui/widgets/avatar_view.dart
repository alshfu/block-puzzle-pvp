/// avatar_view.dart — отрисовка аватара профиля/соперника (View).
///
/// За что отвечает файл:
///   Универсально показывает аватар по его строковому значению из
///   `Profile.avatar` / `OnlineProfile.avatar`: если значение — известный id из
///   `avatarIds` (`avatarIcon` вернул иконку) → рисует векторную Material-иконку;
///   иначе значение — старый emoji-аватар (локальный профиль из TS-версии или
///   соперник из онлайна): он переводится в иконку через `glyphIconOrNull`, а
///   неизвестное значение даёт нейтральный силуэт. Текстом аватар не рисуется —
///   вид не зависит от системного emoji-шрифта. Единая точка рендера: меню,
///   экран профиля, лидерборд.
///
/// Соответствие ROADMAP/ASSETS: приоритет № 2 — иконки вместо emoji.
library;

import 'package:flutter/material.dart';

import '../icons/game_glyphs.dart';
import '../icons/game_icons.dart';

/// Аватар: всегда векторная иконка (id → emoji-ключ → нейтральный силуэт).
class AvatarView extends StatelessWidget {
  /// Значение аватара (id из [avatarIds] или старый emoji).
  final String value;

  /// Размер стороны/иконки в логических пикселях.
  final double size;

  /// Цвет иконки. По умолчанию — `ink` темы.
  final Color? color;

  /// Создаёт аватар.
  const AvatarView({
    super.key,
    required this.value,
    this.size = 24,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    // Порядок: id из `avatarIds` → старый emoji-аватар (ключ `glyphIcons`) →
    // нейтральный силуэт. Текстом значение не рисуем никогда: emoji зависит от
    // системного шрифта (на Linux / Steam Deck — пустые квадраты).
    final icon = avatarIcon(value) ?? glyphIconOrNull(value) ?? Icons.person;
    return Icon(
      icon,
      size: size,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );
  }
}
