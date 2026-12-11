/// hand_view.dart — рука фигур текущего игрока (View).
///
/// За что отвечает файл:
///   Показывает фигуры в руке, подсвечивает выбранную (в её ТЕКУЩЕЙ ориентации,
///   а не в базовой) и сообщает о выборе через [onSelect]. Повторный тап по уже
///   выбранной фигуре поворачивает её ([onRotate]) — поворот прямо в руке. На
///   ходу бота ([interactive] = false) выбор заблокирован. Чистый View поверх
///   [MiniPiece]; логики нет.
///
/// Перетаскивание (десктоп):
///   фигуру можно нажать и потянуть к доске. Рука лишь сообщает о жесте
///   ([onDragStart]/[onDragUpdate]/[onDragEnd]/[onDragCancel]) и о том, за
///   какую клетку фигуры её схватили ([grabbedCell]) — чтобы эта клетка осталась
///   под указателем. Призрак и постановку ведёт экран. Обычный клик (выбрать,
///   затем клик по доске) работает как раньше.
///
/// Соответствие TS: `components/Hand.tsx`.
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../../l10n/tr.dart';
import '../design_tokens.dart';
import 'mini_piece.dart';

/// Сторона слота руки (логические пиксели).
const double _slotSide = 84;

/// Размер клетки фигуры в слоте.
const double _slotCell = 18;

/// Клетка фигуры [cells] (в её ограничивающем прямоугольнике), на которую
/// пришлась точка [local] слота: фигура нарисована по центру слота клетками
/// [_slotCell]. Точка мимо фигуры прижимается к ближайшей её строке/столбцу.
/// [scale] — увеличение слота ([HandView.slotScale]).
({int r, int c}) grabbedCell(
  List<Coord> cells,
  Offset local, {
  double scale = 1,
}) {
  var maxR = 0;
  var maxC = 0;
  for (final cell in normalize(cells)) {
    if (cell.r > maxR) maxR = cell.r;
    if (cell.c > maxC) maxC = cell.c;
  }
  final side = _slotSide * scale;
  final cell = _slotCell * scale;
  final left = (side - (maxC + 1) * cell) / 2;
  final top = (side - (maxR + 1) * cell) / 2;
  return (
    r: ((local.dy - top) / cell).floor().clamp(0, maxR),
    c: ((local.dx - left) / cell).floor().clamp(0, maxC),
  );
}

/// Ряд фигур руки с подсветкой выбранной.
class HandView extends StatelessWidget {
  /// Фигуры в руке.
  final List<PieceInstance> hand;

  /// Id выбранной фигуры (или `null`).
  final String? selectedId;

  /// Доступен ли выбор (false на ходу бота).
  final bool interactive;

  /// Цвет владельца-текущего игрока (для рамки выбора).
  final int owner;

  /// Токены темы.
  final BlockDuelTheme theme;

  /// Клетки выбранной фигуры в ТЕКУЩЕЙ ориентации (для отрисовки в руке);
  /// `null`, если ничего не выбрано — тогда рисуется базовая форма.
  final List<Coord>? selectedCells;

  /// Команда выбора фигуры.
  final void Function(String pieceId) onSelect;

  /// Команда поворота выбранной фигуры (повторный тап по выбранной).
  final VoidCallback onRotate;

  /// Игрок потянул фигуру [pieceId] из руки: [grab] — схваченная клетка
  /// фигуры, [globalPosition] — экранная точка нажатия. `null` —
  /// перетаскивание выключено.
  final void Function(
    String pieceId,
    ({int r, int c}) grab,
    Offset globalPosition,
  )?
  onDragStart;

  /// Указатель перетаскивания сдвинулся (экранная точка).
  final void Function(Offset globalPosition)? onDragUpdate;

  /// Фигуру отпустили.
  final VoidCallback? onDragEnd;

  /// Перетаскивание прервано.
  final VoidCallback? onDragCancel;

  /// Увеличение слотов и фигур (1 — обычный размер; больше — в просторной
  /// боковой панели десктопа, см. `widePanelSpec`).
  final double slotScale;

  /// Создаёт ряд руки.
  const HandView({
    super.key,
    required this.hand,
    required this.selectedId,
    required this.interactive,
    required this.owner,
    required this.theme,
    required this.onSelect,
    required this.onRotate,
    this.selectedCells,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onDragCancel,
    this.slotScale = 1,
  });

  @override
  Widget build(BuildContext context) {
    // Wrap (а не Row): большие руки (Memory Solo до 12 фигур, Memory Duel 6)
    // переносятся на несколько рядов и не дают горизонтального переполнения;
    // для руки из 3 фигур (9×9) — тот же одиночный центрированный ряд.
    return Wrap(
      alignment: WrapAlignment.center,
      runSpacing: 8,
      children: [
        for (final piece in hand)
          Builder(
            builder: (context) {
              final isSel = piece.id == selectedId;
              // Выбранную рисуем в текущей ориентации, остальные — в базовой.
              final cells = isSel && selectedCells != null
                  ? selectedCells!
                  : piece.cells;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: _HandSlot(
                  selected: isSel,
                  interactive: interactive,
                  accent: theme.playerColor(owner),
                  theme: theme,
                  // Повторный тап по выбранной — поворот; иначе — выбор.
                  onTap: isSel ? onRotate : () => onSelect(piece.id),
                  onDragStart: onDragStart == null
                      ? null
                      : (d) => onDragStart!(
                          piece.id,
                          grabbedCell(cells, d.localPosition, scale: slotScale),
                          d.globalPosition,
                        ),
                  onDragUpdate: onDragUpdate,
                  onDragEnd: onDragEnd,
                  onDragCancel: onDragCancel,
                  side: _slotSide * slotScale,
                  child: MiniPiece(
                    cells: cells,
                    owner: owner,
                    cellSize: _slotCell * slotScale,
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// Слот руки: рамка-панель, подсветка выбора, кликабельность.
class _HandSlot extends StatelessWidget {
  final bool selected;
  final bool interactive;
  final Color accent;
  final BlockDuelTheme theme;
  final VoidCallback onTap;
  final void Function(DragStartDetails details)? onDragStart;
  final void Function(Offset globalPosition)? onDragUpdate;
  final VoidCallback? onDragEnd;
  final VoidCallback? onDragCancel;
  final double side;
  final Widget child;

  const _HandSlot({
    required this.selected,
    required this.interactive,
    required this.accent,
    required this.theme,
    required this.onTap,
    required this.side,
    required this.child,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onDragCancel,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(theme.cardRadius);
    return Semantics(
      button: true,
      enabled: interactive,
      selected: selected,
      label: selected ? tr('Фигура выбрана, нажми — повернуть') : tr('Фигура'),
      child: Opacity(
        opacity: interactive ? 1 : 0.55,
        // Выбор читается тремя сигналами сразу (рамка, подкраска, подъём) —
        // не только цветом, что важно для доступности и тем со слабым контрастом.
        child: AnimatedScale(
          scale: selected ? 1.06 : 1,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.35),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Material(
              color: selected
                  ? Color.alphaBlend(
                      accent.withValues(alpha: 0.12),
                      theme.panel,
                    )
                  : theme.panel,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                mouseCursor: interactive
                    ? SystemMouseCursors.click
                    : SystemMouseCursors.basic,
                onTap: interactive ? onTap : null,
                // Перетаскивание к доске соревнуется с тапом: без сдвига
                // побеждает тап (выбор/поворот), со сдвигом — перетаскивание.
                child: GestureDetector(
                  // Точка старта — место нажатия (а не точка после «слопа»):
                  // по ней считается схваченная клетка фигуры.
                  dragStartBehavior: DragStartBehavior.down,
                  onPanStart: interactive ? onDragStart : null,
                  onPanUpdate: interactive && onDragUpdate != null
                      ? (d) => onDragUpdate!(d.globalPosition)
                      : null,
                  onPanEnd: interactive && onDragEnd != null
                      ? (_) => onDragEnd!()
                      : null,
                  onPanCancel: interactive ? onDragCancel : null,
                  child: Container(
                    width: side,
                    height: side,
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: selected ? accent : theme.line,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    child: Center(child: child),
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
