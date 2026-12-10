/// game_input.dart — общее управление партией 9×9 с клавиатуры и мыши (View).
///
/// За что отвечает файл:
///   Один переиспользуемый обработчик ввода для офлайн-экрана (`GameScreen`) и
///   онлайн-экрана (`OnlineGameScreen`): раньше онлайн знал только клавишу R, а
///   офлайн держал всю раскладку у себя. Миксин [GameInputMixin] переводит
///   клавиши и перетаскивание из руки в команды экрана (выбрать / повернуть /
///   поставить / пауза); правил игры здесь нет — только ввод.
///
/// Раскладка клавиатуры ([gameKeyActionFor]):
///   1 / 2 / 3 (и Numpad)        — выбрать фигуру руки по номеру;
///   Tab / Shift+Tab             — следующая / предыдущая фигура руки;
///   R                           — повернуть выбранную фигуру;
///   F                           — отразить (если отражение включено правилами);
///   ← ↑ → ↓ и W A S D           — двигать целевую клетку (с автоповтором);
///   Enter / Numpad Enter / Space — поставить фигуру там, где призрак;
///   Esc                         — отменить (power-up → выбор фигуры → пауза);
///                                 на паузе — продолжить;
///   P                           — пауза / продолжить (только офлайн).
///
/// Ключевые элементы:
///   [GameKeyAction]        — действие, в которое переводится клавиша.
///   [gameKeyActionFor]     — чистая таблица «клавиша → действие».
///   [flipRotateSteps]      — сколько шагов поворота дают зеркальную ориентацию
///                            (у ViewModel одна команда «следующая ориентация»).
///   [GameInputMixin]       — обработчик клавиш ([GameInputMixin.handleGameKey]),
///                            общий курсор ([GameInputMixin.boardCursor]) и
///                            перетаскивание из руки (`handDrag*`).
///   [HandDragAvatar]       — фигура под указателем, пока её тащат к доске.
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../game/game_state.dart';
import '../widgets/mini_piece.dart';
import 'board_cursor.dart';
import 'piece_mouse_shortcuts.dart';

/// Действие, в которое переводится нажатие клавиши.
enum GameKeyAction {
  /// Выбрать первую фигуру руки.
  select1,

  /// Выбрать вторую фигуру руки.
  select2,

  /// Выбрать третью фигуру руки.
  select3,

  /// Следующая фигура руки.
  nextPiece,

  /// Предыдущая фигура руки.
  prevPiece,

  /// Повернуть выбранную фигуру.
  rotate,

  /// Отразить выбранную фигуру.
  flip,

  /// Целевая клетка влево.
  left,

  /// Целевая клетка вправо.
  right,

  /// Целевая клетка вверх.
  up,

  /// Целевая клетка вниз.
  down,

  /// Поставить фигуру в целевую клетку.
  confirm,

  /// Отмена: power-up → выбор → пауза.
  cancel,

  /// Пауза / продолжить.
  pause;

  /// Номер слота руки для `select*` (иначе `null`).
  int? get slot => switch (this) {
    select1 => 0,
    select2 => 1,
    select3 => 2,
    _ => null,
  };

  /// Смещение целевой клетки для стрелок (иначе `null`).
  ({int dr, int dc})? get step => switch (this) {
    left => (dr: 0, dc: -1),
    right => (dr: 0, dc: 1),
    up => (dr: -1, dc: 0),
    down => (dr: 1, dc: 0),
    _ => null,
  };
}

/// Таблица раскладки: клавиша [key] (+ зажат ли Shift) → действие или `null`.
GameKeyAction? gameKeyActionFor(LogicalKeyboardKey key, {bool shift = false}) {
  if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
    return GameKeyAction.select1;
  }
  if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) {
    return GameKeyAction.select2;
  }
  if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) {
    return GameKeyAction.select3;
  }
  if (key == LogicalKeyboardKey.tab) {
    return shift ? GameKeyAction.prevPiece : GameKeyAction.nextPiece;
  }
  if (key == LogicalKeyboardKey.keyR) return GameKeyAction.rotate;
  if (key == LogicalKeyboardKey.keyF) return GameKeyAction.flip;
  if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
    return GameKeyAction.left;
  }
  if (key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.keyD) {
    return GameKeyAction.right;
  }
  if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.keyW) {
    return GameKeyAction.up;
  }
  if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.keyS) {
    return GameKeyAction.down;
  }
  if (key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.space) {
    return GameKeyAction.confirm;
  }
  if (key == LogicalKeyboardKey.escape) return GameKeyAction.cancel;
  if (key == LogicalKeyboardKey.keyP) return GameKeyAction.pause;
  return null;
}

/// Сколько раз нужно нажать «повернуть», чтобы выбранная фигура [state] стала
/// своим зеркальным отражением. 0 — отражение выключено правилами, фигура не
/// выбрана или симметрична. Список ориентаций и само отражение — из ядра.
int flipRotateSteps(GameState state) {
  final piece = state.selectedPiece;
  if (piece == null || !state.cfg.flipEnabled) return 0;
  final os = orientations(
    piece.type,
    state.cfg.rotationEnabled,
    state.cfg.flipEnabled,
  );
  final current = state.orientIndex % os.length;
  final mirrored = flipH(os[current]);
  for (int i = 0; i < os.length; i++) {
    if (_sameCells(os[i], mirrored)) {
      return (i - current) % os.length;
    }
  }
  return 0;
}

bool _sameCells(List<Coord> a, List<Coord> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i].r != b[i].r || a[i].c != b[i].c) return false;
  }
  return true;
}

/// Общий ввод партии 9×9 для экранов: клавиатура, целевая клетка и
/// перетаскивание из руки. Экран реализует `input*`-команды своим ViewModel.
mixin GameInputMixin<T extends StatefulWidget> on State<T> {
  /// Общая целевая клетка доски (передаётся в `BoardView`).
  final BoardCursor boardCursor = BoardCursor();

  /// Экранная позиция фигуры, которую тащат из руки, пока указатель ещё НЕ над
  /// доской (над доской вместо неё рисуется призрак); иначе `null`.
  final ValueNotifier<Offset?> handDragPosition = ValueNotifier<Offset?>(null);

  /// Схваченная клетка перетаскиваемой фигуры (для [HandDragAvatar]).
  BoardCell handDragGrab = (r: 0, c: 0);

  /// Идёт ли перетаскивание из руки.
  bool _dragging = false;

  // ── Что экран обязан предоставить ─────────────────────────────────────────

  /// Партия, которую сейчас рисует экран (`null` — доски ещё нет).
  GameState? get inputGame;

  /// Может ли игрок сейчас действовать (его ход, партия идёт).
  bool get inputEnabled;

  /// Выбрать фигуру руки.
  void inputSelect(String pieceId);

  /// Повернуть выбранную фигуру (следующая ориентация).
  void inputRotate();

  /// Снять выбор фигуры.
  void inputDeselect();

  /// Поставить выбранную фигуру с якорем `(r, c)`.
  void inputPlace(int r, int c);

  /// Первый шаг Esc, специфичный для экрана (например, отмена power-up).
  /// Возвращает `true`, если Esc израсходован.
  bool inputCancel() => false;

  /// Есть ли у экрана пауза (в онлайне её нет — часы у сервера).
  bool get inputPauseSupported => false;

  /// Поставить/снять паузу (только если [inputPauseSupported]).
  void inputSetPaused(bool paused) {}

  // ── Жизненный цикл ────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    // Правая кнопка — поворот фигуры: меню браузера (web) не должно всплывать.
    setBrowserContextMenuEnabled(false);
  }

  @override
  void dispose() {
    setBrowserContextMenuEnabled(true);
    boardCursor.dispose();
    handDragPosition.dispose();
    super.dispose();
  }

  // ── Клавиатура ────────────────────────────────────────────────────────────

  /// Обработчик для `Focus.onKeyEvent` игрового экрана.
  KeyEventResult handleGameKey(FocusNode node, KeyEvent event) {
    final repeat = event is KeyRepeatEvent;
    if (event is! KeyDownEvent && !repeat) return KeyEventResult.ignored;
    final action = gameKeyActionFor(
      event.logicalKey,
      shift: HardwareKeyboard.instance.isShiftPressed,
    );
    final game = inputGame;
    if (action == null || game == null) return KeyEventResult.ignored;
    // Автоповтор — только для движения курсора.
    if (repeat && action.step == null) return KeyEventResult.handled;

    // На паузе доска заморожена: работает только «продолжить» (Esc / P);
    // остальные клавиши не трогаем — фокус остаётся кнопкам оверлея.
    if (game.paused) {
      if (action == GameKeyAction.cancel || action == GameKeyAction.pause) {
        inputSetPaused(false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final hand = game.currentPlayer.hand;
    final slot = action.slot;
    final step = action.step;
    if (slot != null) {
      if (inputEnabled && slot < hand.length) _selectByKeyboard(hand[slot].id);
    } else if (step != null) {
      if (inputEnabled && game.selectedPiece != null) {
        boardCursor.moveKeyboard(step.dr, step.dc);
      }
    } else {
      switch (action) {
        case GameKeyAction.nextPiece:
        case GameKeyAction.prevPiece:
          if (inputEnabled && hand.isNotEmpty) {
            final idx = hand.indexWhere((p) => p.id == game.selectedPieceId);
            final delta = action == GameKeyAction.nextPiece ? 1 : -1;
            // Без выбора: Tab берёт первую фигуру, Shift+Tab — последнюю.
            final next = idx < 0
                ? (delta > 0 ? 0 : hand.length - 1)
                : (idx + delta) % hand.length;
            _selectByKeyboard(hand[next].id);
          }
        case GameKeyAction.rotate:
          if (inputEnabled) inputRotate();
        case GameKeyAction.flip:
          if (inputEnabled) flipSelected();
        case GameKeyAction.confirm:
          final t = boardCursor.target;
          if (inputEnabled && t != null && game.selectedPiece != null) {
            inputPlace(t.r, t.c);
          }
        case GameKeyAction.cancel:
          if (inputCancel()) break;
          if (game.selectedPiece != null) {
            inputDeselect();
            boardCursor.clearKeyboard();
          } else if (inputPauseSupported) {
            inputSetPaused(true);
          }
        case GameKeyAction.pause:
          if (!inputPauseSupported) return KeyEventResult.ignored;
          inputSetPaused(true);
        default:
          break;
      }
    }
    return KeyEventResult.handled;
  }

  void _selectByKeyboard(String pieceId) {
    inputSelect(pieceId);
    boardCursor.ensureKeyboard();
  }

  /// Отражает выбранную фигуру (клавиша F, средняя кнопка мыши). ViewModel
  /// умеет только «следующую ориентацию», поэтому шагаем до зеркальной.
  void flipSelected() {
    final game = inputGame;
    if (game == null) return;
    final steps = flipRotateSteps(game);
    for (int i = 0; i < steps; i++) {
      inputRotate();
    }
  }

  /// Отражение для мыши: `null`, если правила отражение не разрешают.
  VoidCallback? get flipCallback =>
      (inputGame?.cfg.flipEnabled ?? false) ? flipSelected : null;

  // ── Перетаскивание из руки ────────────────────────────────────────────────

  /// Игрок потянул фигуру [pieceId] из руки, схватив её клетку [grab].
  void handDragStart(String pieceId, BoardCell grab, Offset globalPosition) {
    if (!inputEnabled) return;
    // Уже выбранную не перевыбираем — иначе сбросится её поворот.
    if (inputGame?.selectedPieceId != pieceId) inputSelect(pieceId);
    _dragging = true;
    handDragGrab = grab;
    boardCursor.beginDrag(grab);
    handDragUpdate(globalPosition);
  }

  /// Указатель перетаскивания сдвинулся.
  void handDragUpdate(Offset globalPosition) {
    if (!_dragging) return;
    final overBoard = boardCursor.dragTo(globalPosition);
    handDragPosition.value = overBoard ? null : globalPosition;
  }

  /// Фигуру отпустили: над доской — ставим туда, где призрак; мимо доски —
  /// ничего (фигура остаётся выбранной, как после обычного клика по руке).
  void handDragEnd() {
    if (!_dragging) return;
    final t = boardCursor.pointerTarget;
    _finishDrag();
    if (t != null && inputEnabled) inputPlace(t.r, t.c);
  }

  /// Перетаскивание прервано системой.
  void handDragCancel() {
    if (_dragging) _finishDrag();
  }

  void _finishDrag() {
    _dragging = false;
    handDragPosition.value = null;
    boardCursor.endDrag();
  }
}

/// Фигура под указателем, пока её тащат из руки к доске (над доской её
/// сменяет призрак). Схваченная клетка остаётся под указателем. Ввод не
/// перехватывает. Кладётся в `Stack` экрана через `Positioned.fill`.
class HandDragAvatar extends StatelessWidget {
  /// Экранная позиция указателя (`null` — не рисовать).
  final ValueNotifier<Offset?> position;

  /// Клетки фигуры в текущей ориентации (`null` — не рисовать).
  final List<Coord>? cells;

  /// Владелец (цвет фигуры).
  final int owner;

  /// Схваченная клетка фигуры.
  final BoardCell grab;

  /// Размер клетки аватара (как в руке).
  final double cellSize;

  /// Создаёт слой аватара.
  const HandDragAvatar({
    super.key,
    required this.position,
    required this.cells,
    required this.owner,
    required this.grab,
    this.cellSize = 18,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<Offset?>(
        valueListenable: position,
        builder: (context, global, _) {
          final shape = cells;
          if (global == null || shape == null) return const SizedBox.expand();
          final box = context.findRenderObject();
          final local = box is RenderBox && box.attached
              ? box.globalToLocal(global)
              : global;
          return Stack(
            children: [
              Positioned(
                left: local.dx - (grab.c + 0.5) * cellSize,
                top: local.dy - (grab.r + 0.5) * cellSize,
                child: Opacity(
                  opacity: 0.85,
                  child: MiniPiece(
                    key: const Key('hand-drag-avatar'),
                    cells: shape,
                    owner: owner,
                    cellSize: cellSize,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
