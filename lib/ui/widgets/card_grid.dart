/// card_grid.dart — раскладка одинаковых карточек списка в несколько колонок.
///
/// За что отвечает файл:
///   [cardRows] превращает плоский список карточек (ачивки, товары магазина,
///   квесты) в строки по `columns` штук — для широких окон десктопа, где
///   одна колонка оставляет экран полупустым. При `columns <= 1` список
///   возвращается как есть: на телефоне вёрстка не меняется ни на пиксель.
///
///   Карточки в строке выравниваются по высоте самой высокой
///   (`IntrinsicHeight`), неполная последняя строка добивается пустыми
///   ячейками, чтобы ширина карточек была одинаковой, — либо (при
///   `stretchLast`) её карточки растягиваются на всю ширину строки.
library;

import 'package:flutter/widgets.dart';

/// Строки сетки из [cards] по [columns] карточек с зазором [gap] между ними.
/// Результат вставляется в `ListView`/`Column` вместо исходного списка.
/// [stretchLast] — растянуть карточки неполной последней строки на всю ширину
/// (вместо пустых ячеек).
List<Widget> cardRows(
  List<Widget> cards, {
  required int columns,
  double gap = 10,
  bool stretchLast = false,
}) {
  if (columns <= 1) return cards;
  final rows = <Widget>[];
  for (int start = 0; start < cards.length; start += columns) {
    rows.add(
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < columns; i++)
              if (start + i < cards.length) ...[
                if (i > 0) SizedBox(width: gap),
                Expanded(child: cards[start + i]),
              ] else if (!stretchLast) ...[
                SizedBox(width: gap),
                const Spacer(),
              ],
          ],
        ),
      ),
    );
  }
  return rows;
}
