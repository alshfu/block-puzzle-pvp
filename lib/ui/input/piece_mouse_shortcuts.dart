/// piece_mouse_shortcuts.dart — поворот/отражение фигуры мышью (View, ввод).
///
/// За что отвечает файл:
///   Обёртка над доской и рукой, добавляющая «десктопные» жесты мыши для
///   выбранной фигуры:
///     • колесо — поворот (один шаг на щелчок колеса);
///     • правая кнопка — поворот;
///     • средняя кнопка, либо Shift + колесо / Shift + правая кнопка —
///       отражение.
///   Сами действия — колбэки [PieceMouseShortcuts.onRotate] и
///   [PieceMouseShortcuts.onFlip] (команды ViewModel); логики игры здесь нет.
///
/// Колесо и тачпад:
///   тачпад и «плавные» мыши шлют десятки событий прокрутки на один жест.
///   Шагом считается начало серии: событие, перед которым была пауза не короче
///   [wheelBurstGap]. Весь непрерывный поток (включая инерцию) — один поворот.
///   Время берётся из инжектируемых часов [PieceMouseShortcuts.now] (в тестах —
///   подменяются, глобально — [debugWheelClockOverride]), по умолчанию —
///   монотонный [Stopwatch].
///
/// Прокрутка страницы:
///   пока жесты активны ([PieceMouseShortcuts.enabled] — фигура выбрана и ход
///   наш), колесо забирается у окружающего скролла; иначе страница
///   прокручивается как обычно.
///
/// Контекстное меню браузера (web) отключает экран через
/// [setBrowserContextMenuEnabled] — правая кнопка не должна открывать меню.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Минимальная пауза между событиями колеса, после которой следующее событие
/// считается новым щелчком (а не продолжением потока тачпада).
const Duration wheelBurstGap = Duration(milliseconds: 80);

/// Общий монотонный секундомер для часов по умолчанию.
final Stopwatch _wheelStopwatch = Stopwatch()..start();

/// Подмена часов колеса по умолчанию для тестов экранов (как `debug*Override`
/// во Flutter). В приложении всегда `null`.
Duration Function()? debugWheelClockOverride;

/// Сколько экранов сейчас просят держать меню браузера выключенным. Счётчик
/// нужен из-за порядка смены экранов: новый экран создаётся раньше, чем
/// уничтожается старый, и простое «включить обратно» в dispose старого
/// вернуло бы меню уже на новом игровом экране.
int _contextMenuBlocks = 0;

/// Включает/выключает контекстное меню браузера по правой кнопке (вызовы
/// парные: `false` в initState экрана, `true` в его dispose). Вне web — ничего
/// не делает (у нативного окна такого меню нет).
Future<void> setBrowserContextMenuEnabled(bool enabled) async {
  if (!kIsWeb) return;
  if (enabled) {
    if (_contextMenuBlocks > 0) _contextMenuBlocks--;
    if (_contextMenuBlocks == 0) await BrowserContextMenu.enableContextMenu();
  } else {
    _contextMenuBlocks++;
    if (_contextMenuBlocks == 1) await BrowserContextMenu.disableContextMenu();
  }
}

/// Жесты мыши для выбранной фигуры поверх [child] (доска или рука).
class PieceMouseShortcuts extends StatefulWidget {
  /// Активны ли жесты (фигура выбрана и сейчас ход игрока).
  final bool enabled;

  /// Поворот выбранной фигуры.
  final VoidCallback onRotate;

  /// Отражение выбранной фигуры; `null` — отражение недоступно (тогда
  /// средняя кнопка и Shift-варианты ничего не делают).
  final VoidCallback? onFlip;

  /// Монотонные часы (для теста); `null` — системный секундомер.
  final Duration Function()? now;

  /// Оборачиваемый виджет.
  final Widget child;

  /// Создаёт обёртку.
  const PieceMouseShortcuts({
    super.key,
    required this.enabled,
    required this.onRotate,
    required this.child,
    this.onFlip,
    this.now,
  });

  @override
  State<PieceMouseShortcuts> createState() => _PieceMouseShortcutsState();
}

class _PieceMouseShortcutsState extends State<PieceMouseShortcuts> {
  /// Время предыдущего события колеса (`null` — ещё не было).
  Duration? _lastWheel;

  Duration _now() =>
      (widget.now ?? debugWheelClockOverride)?.call() ??
      _wheelStopwatch.elapsed;

  bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  void _act({required bool flip}) {
    if (flip) {
      widget.onFlip?.call();
    } else {
      widget.onRotate();
    }
  }

  void _onSignal(PointerSignalEvent event) {
    if (!widget.enabled || event is! PointerScrollEvent) return;
    if (event.scrollDelta.dy == 0 && event.scrollDelta.dx == 0) return;
    // Забираем колесо у окружающего скролла: мы глубже в дереве и
    // регистрируемся первыми.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final now = _now();
      final last = _lastWheel;
      _lastWheel = now;
      if (last != null && now - last < wheelBurstGap) return; // тот же поток
      _act(flip: _shift);
    });
  }

  void _onDown(PointerDownEvent event) {
    if (!widget.enabled || event.kind != PointerDeviceKind.mouse) return;
    if (event.buttons & kSecondaryMouseButton != 0) {
      _act(flip: _shift);
    } else if (event.buttons & kMiddleMouseButton != 0) {
      _act(flip: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onSignal,
      onPointerDown: _onDown,
      child: widget.child,
    );
  }
}
