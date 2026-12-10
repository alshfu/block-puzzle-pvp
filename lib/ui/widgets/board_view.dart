/// board_view.dart — интерактивная доска (View: Flame + ввод).
///
/// За что отвечает файл:
///   Встраивает [BoardGame] в Flutter и обрабатывает ввод указателя. «Призрак»
///   выбранной фигуры рисуется в целевой клетке [BoardCursor.target] — общей
///   для мыши, клавиатуры и перетаскивания из руки (якорь = верхняя-левая
///   клетка фигуры). Логики игры здесь нет — постановка делегируется через
///   [onPlace] в ViewModel; превью считает [GameState].
///
/// Мышь/палец:
///   • фигура ставится на ОТПУСКАНИИ (tap up / конец перетаскивания) в клетке
///     под указателем — нажатие лишь показывает призрак;
///   • нажал и увёл указатель за край доски → отпускание ничего не ставит
///     (отмена промаха);
///   • указатель ушёл с доски → наведение сбрасывается (призрак возвращается к
///     курсору клавиатуры либо пропадает); после касания пальцем наведение
///     тоже сбрасывается — у пальца нет «hover».
///   Поворот колесом/правой кнопкой живёт снаружи (`PieceMouseShortcuts`).
///
/// Отрисовка: движок Flame стоит на паузе и перерисовывает кадр только когда
/// изменились данные ([BoardRender.sameAs]) — доска не тратит кадры в простое.
///
/// Соответствие TS: `components/Board.tsx` + `DragLayer.tsx` + хук
/// `useBoardPointer.ts`.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:block_duel/core/core.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../game/game_state.dart';
import '../../shop/skins.dart';
import '../design_tokens.dart';
import '../game/board_game.dart';
import '../input/board_cursor.dart';

/// Интерактивная доска 9×9.
class BoardView extends StatefulWidget {
  /// Текущее состояние партии (доска + выбранная фигура).
  final GameState state;

  /// Токены темы.
  final BlockDuelTheme theme;

  /// Команда постановки фигуры с якорем `(r, c)`.
  final void Function(int r, int c) onPlace;

  /// Показывать ли «призрак» (подсветку цели) под курсором.
  final bool showGhost;

  /// Надетый скин клеток (косметика из магазина).
  final SkinStyle skin;

  /// Общая целевая клетка (мышь + клавиатура + перетаскивание из руки).
  /// `null` — доска заводит собственный курсор (только указатель).
  final BoardCursor? cursor;

  /// Создаёт интерактивную доску.
  const BoardView({
    super.key,
    required this.state,
    required this.theme,
    required this.onPlace,
    this.showGhost = true,
    this.skin = SkinStyle.plain,
    this.cursor,
  });

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  /// Flame-движок доски (живёт всё время жизни виджета).
  final BoardGame _game = BoardGame();

  /// Собственный курсор, если снаружи его не дали.
  BoardCursor? _ownCursor;

  /// Курсор, на который сейчас подписана доска.
  late BoardCursor _cursor;

  /// Сторона доски в логических пикселях (из последней раскладки).
  double _side = 0;

  /// Чем нажали в последний раз (у мыши наведение живёт и после клика).
  PointerDeviceKind? _downKind;

  /// Перевод экранной точки в клетку — для перетаскивания из руки.
  late final BoardCellResolver _resolver = _cellAtGlobal;

  @override
  void initState() {
    super.initState();
    _bind(widget.cursor ?? (_ownCursor = BoardCursor()));
  }

  @override
  void didUpdateWidget(BoardView old) {
    super.didUpdateWidget(old);
    if (widget.cursor != old.cursor) {
      _unbind();
      _bind(widget.cursor ?? (_ownCursor ??= BoardCursor()));
    }
  }

  @override
  void dispose() {
    _unbind();
    _ownCursor?.dispose();
    super.dispose();
  }

  void _bind(BoardCursor cursor) {
    _cursor = cursor
      ..addListener(_onCursor)
      ..attachBoard(_resolver);
  }

  void _unbind() {
    _cursor
      ..removeListener(_onCursor)
      ..detachBoard(_resolver);
  }

  void _onCursor() {
    if (mounted) setState(() {});
  }

  /// Клетка под локальной позицией [local] или `null`, если она вне доски.
  BoardCell? _cellAt(Offset local) {
    final side = _side;
    if (side <= 0) return null;
    if (local.dx < 0 || local.dy < 0 || local.dx >= side || local.dy >= side) {
      return null;
    }
    final cell = side / boardSize;
    return (
      r: (local.dy / cell).floor().clamp(0, boardSize - 1),
      c: (local.dx / cell).floor().clamp(0, boardSize - 1),
    );
  }

  /// Клетка под экранной точкой [global] (для перетаскивания из руки).
  BoardCell? _cellAtGlobal(Offset global) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached) return null;
    return _cellAt(box.globalToLocal(global));
  }

  /// Ставит фигуру там, где сейчас призрак указателя (если он над доской).
  void _placeAtPointer() {
    final t = _cursor.pointerTarget;
    if (t != null) widget.onPlace(t.r, t.c);
  }

  /// Конец жеста: у пальца наведения нет — убираем призрак из-под него.
  void _releasePointer() {
    if (_downKind != PointerDeviceKind.mouse) _cursor.pointerAt(null);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    // Единая цель: последнее устройство ввода (мышь либо клавиатура).
    final hover = _cursor.target;
    final List<Coord> preview =
        (widget.showGhost && hover != null && state.activeCells != null)
        ? state.previewCells(hover.r, hover.c)
        : const <Coord>[];
    final valid = hover != null && state.canPlaceAt(hover.r, hover.c);
    // Подсветка будущих очисток: симулируем постановку и ищем очистки (ТЗ §8.2).
    List<Coord> clearPreview = const [];
    final cells = state.activeCells;
    if (valid && cells != null) {
      final board = cloneBoard(state.board);
      place(board, cells, hover.r, hover.c, state.current);
      clearPreview = findClears(board).cleared;
    }
    _game.show(
      BoardRender(
        board: state.board,
        preview: preview,
        previewValid: valid,
        clearPreview: clearPreview,
        theme: widget.theme,
        skin: widget.skin,
        hintCells: state.hintCells,
      ),
    );

    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _side = constraints.maxWidth;
          // Курсор-рука (десктоп), когда есть что ставить под курсором.
          final cursor = state.activeCells != null
              ? SystemMouseCursors.click
              : MouseCursor.defer;
          return MouseRegion(
            cursor: cursor,
            onHover: (e) => _cursor.pointerAt(_cellAt(e.localPosition)),
            onExit: (_) => _cursor.pointerAt(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Нажатие только показывает призрак; постановка — на отпускании.
              onTapDown: (d) {
                _downKind = d.kind;
                _cursor.pointerAt(_cellAt(d.localPosition));
              },
              onTapUp: (d) {
                _cursor.pointerAt(_cellAt(d.localPosition));
                _placeAtPointer();
                _releasePointer();
              },
              onTapCancel: _releasePointer,
              onPanStart: (d) {
                _downKind = d.kind;
                _cursor.pointerAt(_cellAt(d.localPosition));
              },
              // За краем доски клетки нет → отпускание ничего не поставит.
              onPanUpdate: (d) => _cursor.pointerAt(_cellAt(d.localPosition)),
              onPanEnd: (_) {
                _placeAtPointer();
                _releasePointer();
              },
              onPanCancel: _releasePointer,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.theme.bg2,
                  borderRadius: BorderRadius.circular(widget.theme.boardRadius),
                  border: Border.all(color: widget.theme.line),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(widget.theme.boardRadius),
                  // autofocus: false — иначе Flame забирает фокус и гасит ВСЕ
                  // клавиши (его обработчик возвращает `handled`), и экран не
                  // получает клавиатурное управление (1/2/3, стрелки, Enter).
                  // ExcludeFocus — чтобы и Tab-обход не завёл фокус в Flame
                  // (оттуда Esc/P уже не дошли бы до экрана).
                  child: ExcludeFocus(
                    child: GameWidget(game: _game, autofocus: false),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
