/// responsive.dart — адаптивная вёрстка: breakpoints и порт CSS `clamp()`.
///
/// За что отвечает файл:
///   Хелперы для воспроизведения отзывчивой типографики и раскладки из
///   `styles.css`: fluid-размеры через [clampVw] (аналог CSS
///   `clamp(min, Nvw, max)`) и пороги ширины [bpPhone]/[bpTablet]/[bpDesktop]
///   (CSS `@media`). Значения подобраны 1:1 с CSS для pixel-parity
///   (MIGRATION_FLUTTER §6.4–6.5).
///
///   Плюс десктопное масштабирование (Steam: окна 1280×800 … 3840×2160):
///   [desktopScale] — ЕДИНЫЙ коэффициент увеличения интерфейса на больших
///   окнах (1.0 на телефоне/Steam Deck, до 1.8 на 4K), [desktopCanvasSize] —
///   размер макетного холста экрана, [wideBoardSide] —
///   предел стороны игрового поля в боковой раскладке, [widePanelSpec] —
///   ширина боковой панели партии и масштаб руки в ней, [contentMaxWidth] и
///   [gridColumns] — ширина колонки и число колонок сетки списочных экранов.
///   Все четыре — чистые функции от размера окна (покрыты юнит-тестами).
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Порог «телефон» (CSS `@media (min-width: 480px)`).
const double bpPhone = 480;

/// Порог «планшет» (CSS `@media (min-width: 900px)`).
const double bpTablet = 900;

/// Порог «десктоп» (CSS `@media (min-width: 1200px)`).
const double bpDesktop = 1200;

/// Аналог CSS `clamp(min, prefVw·vw, max)`: вычисляет размер как долю ширины
/// вьюпорта [prefVw] (в процентах), ограниченную диапазоном [min]…[max].
///
/// Пример: `clampVw(context, min: 36, prefVw: 6.5, max: 58)` ≡ CSS
/// `clamp(36px, 6.5vw, 58px)` для логотипа.
double clampVw(
  BuildContext context, {
  required double min,
  required double prefVw,
  required double max,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final preferred = width * prefVw / 100;
  return preferred.clamp(min, max);
}

/// Опорное окно десктопного масштаба: при нём и меньше [desktopScale] = 1.
/// Совпадает со Steam Deck (1280×800) — там интерфейс остаётся «как есть».
const Size desktopScaleBase = Size(1280, 800);

/// Верхний предел [desktopScale] (достигается примерно на 2304×1440 и выше).
const double desktopScaleMax = 1.8;

/// Единый коэффициент увеличения интерфейса для окна [window].
///
/// Берётся меньшая из долей «ширина / 1280» и «высота / 800» и зажимается в
/// 1.0…[desktopScaleMax]: телефон, планшет и Steam Deck дают ровно 1.0 (их
/// вёрстка не меняется), 1920×1080 — 1.35, 4K — 1.8.
double desktopScale(Size window) {
  final byWidth = window.width / desktopScaleBase.width;
  final byHeight = window.height / desktopScaleBase.height;
  final raw = math.min(byWidth, byHeight);
  if (raw.isNaN) return 1;
  return raw.clamp(1.0, desktopScaleMax).toDouble();
}

/// Размер «макетного холста» для окна [window]: окно, уменьшенное в
/// [desktopScale] раз. На нём собираются списочные экраны и меню, после чего
/// холст целиком увеличивается до окна (`DesktopCanvas`). 1920×1080 → 1422×800.
Size desktopCanvasSize(Size window) => window / desktopScale(window);

/// Доля высоты окна, которую может занять поле в боковой раскладке.
const double wideBoardHeightShare = 0.8;

/// Предел стороны игрового поля в боковой (широкой) раскладке.
///
/// Не меньше прежнего фиксированного предела [base] (520 для 9×9) и до
/// [wideBoardHeightShare] высоты окна: 640 на 1280×800, 864 на 1920×1080,
/// 1728 на 4K. Реальная сторона может быть меньше — её ещё ограничивают
/// доступные ширина и высота.
double wideBoardSide(Size window, {double base = 520}) {
  return math.max(base, window.height * wideBoardHeightShare);
}

/// Ширина боковой панели партии и увеличение слотов руки в ней.
///
/// Если по ширине окна рядом с полем помещается просторная панель — она
/// шире (420 вместо 330), а фигуры руки крупнее в 1.45 раза: рядом с большим
/// полем мелкая рука плохо читается и в неё трудно попасть мышью. В тесном
/// окне остаётся прежняя панель 330 с обычной рукой.
({double width, double handScale}) widePanelSpec(Size window) {
  const roomy = (width: 420.0, handScale: 1.45);
  const compact = (width: 330.0, handScale: 1.0);
  final scale = desktopScale(window);
  final needed = wideBoardSide(window) + (roomy.width + 20) * scale + 32;
  return window.width >= needed ? roomy : compact;
}

/// Ширина окна, с которой списочные экраны расширяют колонку содержимого.
const double bpWideContent = 1280;

/// Максимальная ширина колонки содержимого списочного экрана.
///
/// До [bpWideContent] — прежний предел [base] (телефон/планшет не меняются);
/// дальше колонка занимает половину ширины окна (640 на 1280, 960 на 1920),
/// но не больше 1200 px, чтобы строки не становились нечитаемо длинными.
double contentMaxWidth(double windowWidth, {double base = 460}) {
  if (windowWidth < bpWideContent) return base;
  return (windowWidth * 0.5).clamp(base, 1200.0).toDouble();
}

/// Число колонок сетки одинаковых карточек при доступной ширине [width]:
/// сколько карточек шириной не меньше [minTile] помещается (с зазором [gap]),
/// в пределах 1…[max].
int gridColumns(
  double width, {
  double minTile = 290,
  double gap = 10,
  int max = 3,
}) {
  if (!width.isFinite || width <= 0) return 1;
  final n = ((width + gap) / (minTile + gap)).floor();
  return n.clamp(1, max);
}

/// Число колонок сетки карточек на списочном экране при ширине окна
/// [windowWidth]: [gridColumns] от ширины колонки содержимого
/// ([contentMaxWidth] с пределом [base]) за вычетом полей [hPadding].
/// На окнах уже [bpWideContent] всегда 1 — список остаётся списком.
int contentGridColumns(
  double windowWidth, {
  double base = 460,
  double hPadding = 40,
}) {
  if (windowWidth < bpWideContent) return 1;
  final column = math.min(
    windowWidth,
    contentMaxWidth(windowWidth, base: base),
  );
  return gridColumns(column - hPadding);
}
