/// scaled_box.dart — блок фиксированной «макетной» ширины, увеличенный целиком.
///
/// За что отвечает файл:
///   [ScaledBox] раскладывает содержимое при макетной ширине [ScaledBox.width]
///   и равномерно увеличивает результат в [ScaledBox.scale] раз (через
///   `FittedBox`: текст и фигуры перерисовываются вектором, нажатия попадают
///   куда нужно). Так боковая панель партии на большом мониторе растёт вместе
///   с полем одним коэффициентом `desktopScale` — без правок каждого виджета
///   панели (рука, табло, таймер, power-ups, подсказка).
///
///   Высота блока = высота содержимого × scale; по ширине блок занимает
///   `width × scale`.
///
///   [DesktopCanvas] — то же для целого экрана: содержимое собирается на
///   «макетном холсте» размером окно / `desktopScale` и увеличивается до окна.
///   Списочные экраны и меню на 1920×1080 выглядят как на 1422×800, только
///   крупнее; при масштабе 1.0 (телефон, планшет, Steam Deck) холст равен
///   окну и вёрстка не меняется. Потомки видят размер холста через
///   `MediaQuery`, поэтому их адаптивные пороги работают как обычно.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../responsive.dart';

/// Содержимое макетной ширины [width], увеличенное в [scale] раз.
class ScaledBox extends StatelessWidget {
  /// Макетная ширина, при которой раскладывается [child].
  final double width;

  /// Коэффициент увеличения (1.0 — без изменений).
  final double scale;

  /// Содержимое блока.
  final Widget child;

  /// Создаёт масштабируемый блок.
  const ScaledBox({
    super.key,
    required this.width,
    required this.scale,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width * scale,
      child: FittedBox(
        fit: BoxFit.fitWidth,
        alignment: Alignment.topCenter,
        child: SizedBox(width: width, child: child),
      ),
    );
  }
}

/// Экран на макетном холсте: [child] раскладывается в окне, уменьшенном в
/// `desktopScale` раз, и увеличивается обратно до доступного места.
class DesktopCanvas extends StatelessWidget {
  /// Содержимое экрана (займёт весь холст).
  final Widget child;

  /// Минимальная высота холста при увеличении: масштаб снижается так, чтобы
  /// холст не стал ниже (нужно экранам, которым важно вместить содержимое
  /// без прокрутки). `null` — без ограничения.
  final double? minCanvasHeight;

  /// Создаёт экран на макетном холсте.
  const DesktopCanvas({super.key, required this.child, this.minCanvasHeight});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    var scale = desktopScale(media.size);
    final minHeight = minCanvasHeight;
    if (minHeight != null) {
      scale = math.min(scale, math.max(1.0, media.size.height / minHeight));
    }
    return LayoutBuilder(
      builder: (context, box) {
        // Без конечных размеров масштабировать нечего — отдаём как есть.
        if (!box.hasBoundedWidth || !box.hasBoundedHeight) return child;
        // Размер задаём явно: под нежёсткими ограничениями (Stack) FittedBox
        // сжался бы до холста и ничего не увеличил.
        return SizedBox(
          width: box.maxWidth,
          height: box.maxHeight,
          child: FittedBox(
            child: MediaQuery(
              data: media.copyWith(size: media.size / scale),
              child: SizedBox(
                width: box.maxWidth / scale,
                height: box.maxHeight / scale,
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
