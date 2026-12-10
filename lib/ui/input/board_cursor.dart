/// board_cursor.dart — единая «целевая клетка» доски (View, слой ввода).
///
/// За что отвечает файл:
///   Один источник правды о том, КУДА встанет выбранная фигура. Раньше призрак
///   рисовался по наведению мыши, а Enter ставил по отдельному курсору
///   клавиатуры — они расходились. Теперь и доска (призрак), и клавиатура
///   (Enter), и мышь (клик/отпускание) читают одну клетку — [BoardCursor.target].
///
/// Правило «побеждает последнее устройство»:
///   движение мыши → цель = клетка под указателем; стрелка → цель = курсор
///   клавиатуры (он стартует с того места, где сейчас призрак). Указатель ушёл
///   с доски → цель возвращается к курсору клавиатуры (или пропадает).
///
/// Ключевые элементы:
///   [BoardCell]               — клетка доски `(r, c)`.
///   [BoardCursor.target]      — якорь фигуры (её верхняя-левая клетка).
///   [BoardCursor.pointerAt]   — клетка под указателем (`null` — вне доски).
///   [BoardCursor.moveKeyboard]/[BoardCursor.ensureKeyboard] — курсор клавиатуры.
///   [BoardCursor.beginDrag]/[BoardCursor.dragTo]/[BoardCursor.endDrag] —
///     перетаскивание фигуры из руки: «схваченная» клетка фигуры остаётся под
///     указателем (якорь = клетка под указателем − смещение захвата).
///   [BoardCursor.attachBoard] — доска регистрирует перевод экранных координат
///     в клетку (нужно для перетаскивания, начатого вне доски).
///
/// Игровой логики здесь нет: только координаты ввода.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Offset;

/// Клетка доски: строка и столбец.
typedef BoardCell = ({int r, int c});

/// Перевод глобальной (экранной) позиции в клетку доски; `null` — мимо доски.
typedef BoardCellResolver = BoardCell? Function(Offset globalPosition);

/// Общая целевая клетка доски для мыши, клавиатуры и перетаскивания.
class BoardCursor extends ChangeNotifier {
  /// Сторона доски в клетках (курсор клавиатуры не выходит за её пределы).
  final int size;

  /// Создаёт курсор для доски [size]×[size].
  BoardCursor({this.size = 9});

  /// Якорь по указателю (уже с учётом смещения захвата) или `null`.
  BoardCell? _pointer;

  /// Курсор клавиатуры или `null`, пока им не пользовались.
  BoardCell? _keyboard;

  /// Последним двигался указатель (а не клавиатура).
  bool _pointerLast = false;

  /// Смещение «схваченной» клетки внутри фигуры (перетаскивание из руки).
  BoardCell _grab = (r: 0, c: 0);

  /// Перевод экранных координат в клетку (регистрирует доска).
  BoardCellResolver? _resolver;

  /// Целевая клетка-якорь: там рисуется призрак и туда ставится фигура.
  BoardCell? get target =>
      (_pointerLast && _pointer != null) ? _pointer : _keyboard;

  /// Якорь по указателю, если указатель сейчас над доской и он «главный».
  BoardCell? get pointerTarget => _pointerLast ? _pointer : null;

  /// Указатель над клеткой [cell] (`null` — ушёл с доски).
  void pointerAt(BoardCell? cell) {
    final anchor = cell == null
        ? null
        : (r: cell.r - _grab.r, c: cell.c - _grab.c);
    if (anchor == null) {
      if (_pointer == null) return;
      _pointer = null;
    } else {
      if (_pointer == anchor && _pointerLast) return;
      _pointer = anchor;
      _pointerLast = true;
    }
    notifyListeners();
  }

  /// Сдвигает курсор клавиатуры на `(dr, dc)` от текущей цели (или от центра).
  void moveKeyboard(int dr, int dc) {
    final from = target ?? _center;
    _keyboard = (
      r: (from.r + dr).clamp(0, size - 1),
      c: (from.c + dc).clamp(0, size - 1),
    );
    _pointerLast = false;
    notifyListeners();
  }

  /// Заводит курсор клавиатуры (в центре), если его ещё нет: фигуру выбрали
  /// с клавиатуры — значит, ставить тоже будут с неё.
  void ensureKeyboard() {
    if (_keyboard != null) return;
    _keyboard = _center;
    notifyListeners();
  }

  /// Убирает курсор клавиатуры (Esc: выбор снят).
  void clearKeyboard() {
    if (_keyboard == null) return;
    _keyboard = null;
    notifyListeners();
  }

  /// Начало перетаскивания из руки: [grab] — схваченная клетка фигуры.
  void beginDrag(BoardCell grab) => _grab = grab;

  /// Указатель перетаскивания в экранной точке [globalPosition]. Возвращает
  /// `true`, если он над доской.
  bool dragTo(Offset globalPosition) {
    final cell = _resolver?.call(globalPosition);
    pointerAt(cell);
    return cell != null;
  }

  /// Конец перетаскивания: смещение захвата сбрасывается, указатель «уходит».
  void endDrag() {
    _grab = (r: 0, c: 0);
    pointerAt(null);
  }

  /// Доска регистрирует перевод экранных координат в клетку.
  void attachBoard(BoardCellResolver resolver) => _resolver = resolver;

  /// Доска снимает регистрацию (если она всё ещё за ней).
  void detachBoard(BoardCellResolver resolver) {
    if (identical(_resolver, resolver)) _resolver = null;
  }

  BoardCell get _center => (r: size ~/ 2, c: size ~/ 2);
}
