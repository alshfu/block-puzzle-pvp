/// store_capsules_test.dart — черновые капсулы для страницы Steam.
///
/// За что отвечает файл:
///   Рисует логотип игры на фирменном тёмном фоне с мотивом доски 9×9 и
///   сохраняет PNG нужных Steam размеров в `steam/store/capsules/`. Это
///   временная графика, чтобы страницу можно было собрать до работы
///   художника; лежит вне `test/` и в обычный прогон не входит.
///
/// Запуск: `flutter test tool/store_capsules_test.dart --update-goldens`
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/invariants/support.dart';

const _bg = Color(0xFF0D1117);
const _bg2 = Color(0xFF111A24);
const _ink = Color(0xFFF2F4F8);
const _p0 = Color(0xFFFF9F43);
const _p1 = Color(0xFF36D6E7);
const _cell = Color(0xFF161D27);

/// Позиция для мотива доски: 0 — пусто, 1 — оранжевый, 2 — бирюзовый.
const _board = <List<int>>[
  [0, 0, 0, 0, 0, 2, 2, 0, 0],
  [0, 1, 1, 0, 0, 0, 2, 2, 0],
  [0, 1, 1, 0, 0, 0, 0, 0, 0],
  [0, 0, 0, 0, 1, 0, 0, 0, 0],
  [2, 2, 2, 2, 1, 1, 1, 0, 0],
  [0, 0, 0, 0, 0, 0, 0, 0, 0],
  [0, 0, 2, 0, 0, 0, 1, 1, 1],
  [0, 2, 2, 2, 0, 0, 0, 1, 0],
  [0, 0, 0, 0, 0, 0, 0, 0, 0],
];

class _BoardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final step = side / 9;
    final gap = step * 0.06;
    final r = Radius.circular(step * 0.14);
    for (var y = 0; y < 9; y++) {
      for (var x = 0; x < 9; x++) {
        final v = _board[y][x];
        final rect = Rect.fromLTWH(
          x * step + gap,
          y * step + gap,
          step - gap * 2,
          step - gap * 2,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, r),
          Paint()..color = v == 0 ? _cell : (v == 1 ? _p0 : _p1),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Logo extends StatelessWidget {
  final double size;
  const _Logo(this.size);

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: 'BricolageGrotesque',
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: 1,
      letterSpacing: -size * 0.03,
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Block', style: style.copyWith(color: _ink)),
          TextSpan(text: 'Duel', style: style.copyWith(color: _p0)),
          TextSpan(
            text: ' 9×9',
            style: style.copyWith(color: _p1, fontSize: size * 0.5),
          ),
        ],
      ),
      maxLines: 1,
    );
  }
}

/// Капсула: горизонтальная — доска слева, логотип справа; вертикальная —
/// доска сверху, логотип снизу; [logoOnly] — только логотип (library logo).
class _Capsule extends StatelessWidget {
  final Size size;
  final bool logoOnly;
  final bool noText;
  const _Capsule(this.size, {this.logoOnly = false, this.noText = false});

  @override
  Widget build(BuildContext context) {
    final w = size.width, h = size.height;
    final vertical = h > w;
    final board = AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(painter: _BoardPainter()),
    );
    Widget content;
    if (logoOnly) {
      content = Center(child: FittedBox(child: _Logo(h * 0.3)));
    } else if (noText) {
      content = Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Padding(padding: EdgeInsets.all(h * 0.08), child: board),
          SizedBox(width: w * 0.06),
        ],
      );
    } else if (vertical) {
      content = Column(
        children: [
          Padding(padding: EdgeInsets.all(w * 0.08), child: board),
          const Spacer(),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: w * 0.08),
            child: FittedBox(fit: BoxFit.scaleDown, child: _Logo(w * 0.17)),
          ),
          const Spacer(),
        ],
      );
    } else {
      content = Row(
        children: [
          Padding(padding: EdgeInsets.all(h * 0.09), child: board),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: h * 0.12),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _Logo(h * 0.26),
              ),
            ),
          ),
        ],
      );
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        width: w,
        height: h,
        decoration: logoOnly
            ? null
            : const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_bg, _bg2],
                ),
              ),
        child: content,
      ),
    );
  }
}

void main() {
  const capsules = <(String, Size, bool, bool)>[
    ('header_920x430', Size(920, 430), false, false),
    ('small_462x174', Size(462, 174), false, false),
    ('main_1232x706', Size(1232, 706), false, false),
    ('vertical_748x896', Size(748, 896), false, false),
    ('library_600x900', Size(600, 900), false, false),
    ('library_hero_3840x1240', Size(3840, 1240), false, true),
    ('library_logo_1280x720', Size(1280, 720), true, false),
  ];

  for (final (name, size, logoOnly, noText) in capsules) {
    testWidgets('капсула $name', (tester) async {
      await loadAppFonts();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            child: _Capsule(size, logoOnly: logoOnly, noText: noText),
          ),
        ),
      );
      await expectLater(
        find.byType(_Capsule),
        matchesGoldenFile('../steam/store/capsules/$name.png'),
      );
    });
  }
}
