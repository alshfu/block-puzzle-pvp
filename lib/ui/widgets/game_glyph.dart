/// game_glyph.dart — иконка по emoji-ключу из данных (View).
///
/// За что отвечает файл:
///   Единая точка отрисовки «иконки из данных»: достижения, квесты, ежедневные
///   задания, скины. В данных иконка задана emoji-строкой (стабильный ключ);
///   [GameGlyph] переводит её в векторную Material-иконку через `glyphIcon`
///   (`lib/ui/icons/game_glyphs.dart`) и рисует обычным [Icon]. Так картинка
///   одинакова на Windows / Linux / Steam Deck / macOS / Web и не зависит от
///   системного emoji-шрифта.
///
/// Ключевые сущности:
///   [GameGlyph] — виджет: [GameGlyph.glyph] (emoji-ключ), [GameGlyph.size]
///   (сторона иконки, лог. пиксели), [GameGlyph.color] (по умолчанию — цвет из
///   `IconTheme`). Без состояния и логики — «тупой» View.
library;

import 'package:flutter/material.dart';

import '../icons/game_glyphs.dart';

/// Векторная иконка по emoji-ключу из Model-данных.
class GameGlyph extends StatelessWidget {
  /// Emoji-ключ из данных (`AchievementDef.icon`, `Quest.icon`, …).
  final String glyph;

  /// Сторона иконки в логических пикселях.
  final double size;

  /// Цвет иконки; `null` → цвет окружающего `IconTheme`.
  final Color? color;

  /// Создаёт иконку по emoji-ключу.
  const GameGlyph(this.glyph, {super.key, this.size = 24, this.color});

  @override
  Widget build(BuildContext context) =>
      Icon(glyphIcon(glyph), size: size, color: color);
}
