/// icon_title.dart — заголовок «иконка + текст» (View).
///
/// За что отвечает файл:
///   Заменяет заголовки вида «🧠 Текст» (emoji в строке) на единообразную пару
///   «иконка Material + текст». Emoji зависят от шрифта платформы и выглядят
///   по-разному на Web/macOS/Android; иконка всегда одинакова и красится в цвет
///   темы. Чистый View, логики нет.
///
/// Ключевой виджет: [IconTitle] — Row из иконки и переносимого текста.
library;

import 'package:flutter/material.dart';

/// Заголовок с ведущей иконкой.
class IconTitle extends StatelessWidget {
  /// Ведущая иконка.
  final IconData icon;

  /// Текст заголовка.
  final String text;

  /// Стиль текста (цвет иконки берётся из него, если не задан [iconColor]).
  final TextStyle style;

  /// Цвет иконки (по умолчанию — цвет текста).
  final Color? iconColor;

  /// Центрировать ли содержимое по горизонтали.
  final bool center;

  /// Создаёт заголовок.
  const IconTitle({
    super.key,
    required this.icon,
    required this.text,
    required this.style,
    this.iconColor,
    this.center = false,
  });

  @override
  Widget build(BuildContext context) {
    final size = (style.fontSize ?? 16) + 4;
    return Row(
      mainAxisSize: center ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: center
          ? MainAxisAlignment.center
          : MainAxisAlignment.start,
      children: [
        Icon(icon, size: size, color: iconColor ?? style.color),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            textAlign: center ? TextAlign.center : TextAlign.start,
            style: style,
          ),
        ),
      ],
    );
  }
}
