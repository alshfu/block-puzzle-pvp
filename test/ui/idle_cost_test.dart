/// idle_cost_test.dart — расход в простое (батарея Steam Deck).
///
/// За что отвечает файл:
///   Проверяет, что неподвижный экран не перерисовывается впустую:
///     • доска ([BoardGame]) перерисовывается только при изменении данных —
///       тики blitz-таймера кадр доски не трогают, игровой цикл Flame стоит;
///     • слой конфетти ([ConfettiGame]) без частиц стоит на паузе и
///       просыпается на залп;
///     • фон ([ThemeBackdrop]) не крутит тикер на статичной теме, при
///       reduce-motion и когда приложение не в фокусе.
library;

import 'dart:convert';

import 'package:block_duel/core/core.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/decor/theme_backdrop.dart';
import 'package:block_duel/ui/design_tokens.dart';
import 'package:block_duel/ui/game/board_game.dart';
import 'package:block_duel/ui/game/confetti_overlay.dart';
import 'package:block_duel/ui/widgets/board_view.dart';
import 'package:block_duel/ui/widgets/hand_view.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

/// Настройки с включёнными анимациями (без звука).
String _animatedSettings() => jsonEncode({
  ...jsonDecode(quietSettings) as Map<String, dynamic>,
  'reduceMotion': false,
});

/// Идёт ли тикер фона.
bool _backdropTicking(WidgetTester tester) =>
    // Состояние приватное — читаем отладочный геттер динамически.
    // ignore: avoid_dynamic_calls
    (tester.state(find.byType(ThemeBackdrop).first) as dynamic).debugTicking
        as bool;

void main() {
  test('BoardRender.sameAs: тот же кадр не считается изменением', () {
    final board = emptyBoard();
    final theme = neutralTheme;
    BoardRender frame({
      Board? b,
      List<Coord> preview = const [],
      bool ok = true,
    }) => BoardRender(
      board: b ?? board,
      preview: preview,
      previewValid: ok,
      theme: theme,
    );
    final game = BoardGame();
    expect(game.paused, isTrue, reason: 'игровой цикл доски остановлен');

    game.show(frame(preview: [const Coord(1, 1)]));
    expect(game.repaints, 1);
    // Те же данные в новых списках (так их каждый раз собирает View).
    game.show(frame(preview: [const Coord(1, 1)]));
    game.show(frame(preview: [const Coord(1, 1)]));
    expect(game.repaints, 1, reason: 'одинаковый кадр не перерисовывается');

    game.show(frame(preview: [const Coord(1, 2)]));
    expect(game.repaints, 2, reason: 'призрак сдвинулся');
    game.show(frame(preview: [const Coord(1, 2)], ok: false));
    expect(game.repaints, 3, reason: 'призрак стал недопустимым');
    game.show(
      frame(b: cloneBoard(board), preview: [const Coord(1, 2)], ok: false),
    );
    expect(game.repaints, 4, reason: 'новая доска (ход)');
  });

  testWidgets('остановленный движок всё равно рисует новый ход (пиксели)', (
    tester,
  ) async {
    await pumpApp(
      tester,
      size: const Size(1280, 1000),
      route: '/game/hotseat?bot=medium&rot=1&flip=0&hand=3&blitz=0&bp=normal',
    );
    final boundary = find
        .ancestor(
          of: find.byType(BoardView),
          matching: find.byType(RepaintBoundary),
        )
        .first;

    /// Цвет пикселя в центре клетки ([r], [c]) на реальном кадре.
    Future<Color> pixelAt(int r, int c) async {
      final ro = tester.renderObject<RenderRepaintBoundary>(boundary);
      final origin = ro.localToGlobal(Offset.zero);
      final at =
          cellCenter(tester.getRect(find.byType(BoardView)), r, c) - origin;
      final bytes = (await tester.runAsync(() async {
        final image = await ro.toImage();
        final data = await image.toByteData();
        final w = image.width;
        image.dispose();
        return (data!, w);
      }))!;
      final i = (at.dy.floor() * bytes.$2 + at.dx.floor()) * 4;
      return Color.fromARGB(
        bytes.$1.getUint8(i + 3),
        bytes.$1.getUint8(i),
        bytes.$1.getUint8(i + 1),
        bytes.$1.getUint8(i + 2),
      );
    }

    final view = tester.widget<BoardView>(find.byType(BoardView));
    final theme = view.theme;
    expect(
      (await pixelAt(0, 0)).toARGB32(),
      theme.cell.toARGB32(),
      reason: 'первый кадр нарисован: пустая клетка',
    );

    // Ход: первая фигура в первую допустимую клетку; смотрим её клетку.
    await tester.tap(
      find
          .descendant(of: find.byType(HandView), matching: find.byType(InkWell))
          .first,
    );
    await tester.pump();
    final cells = tester
        .widget<BoardView>(find.byType(BoardView))
        .state
        .activeCells!;
    await tester.tapAt(
      cellCenter(tester.getRect(find.byType(BoardView)), 0, 0),
    );
    await tester.pump();
    final placed = cells.first;
    expect(
      (await pixelAt(placed.r, placed.c)).toARGB32(),
      theme.p0.toARGB32(),
      reason: 'после хода клетка перерисована цветом игрока',
    );
    await disposeApp(tester);
  });

  testWidgets('тики таймера хода не перерисовывают доску', (tester) async {
    await pumpApp(
      tester,
      size: const Size(1280, 1000),
      route: '/game/hotseat?bot=medium&rot=1&flip=0&hand=3&blitz=1&bp=casual',
    );
    final game = tester
        .widget<GameWidget<BoardGame>>(find.byType(GameWidget<BoardGame>))
        .game!;
    final view = tester.widget<BoardView>(find.byType(BoardView));
    expect(game.paused, isTrue);
    final repaints = game.repaints;
    final left = view.state.turnRemaining;

    // 3 секунды: ~30 тиков таймера, каждый пересобирает экран.
    for (int i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final now = tester.widget<BoardView>(find.byType(BoardView));
    expect(now.state.turnRemaining, lessThan(left - 2), reason: 'таймер шёл');
    expect(game.repaints, repaints, reason: 'а доска не перерисовывалась');
    expect(game.paused, isTrue);

    // Конфетти без частиц тоже стоит.
    final confetti = tester
        .widget<GameWidget<ConfettiGame>>(find.byType(GameWidget<ConfettiGame>))
        .game!;
    expect(confetti.paused, isTrue, reason: 'слой конфетти в простое стоит');
    confetti.burst(const [Color(0xFFFF0000)]);
    expect(confetti.paused, isFalse, reason: 'залп будит цикл');
    // Частицы отлетали (≤ 2 c) — цикл снова остановлен.
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(confetti.paused, isTrue, reason: 'после залпа цикл снова стоит');
    await disposeApp(tester);
  });

  testWidgets('фон: статичная тема и reduce-motion не крутят тикер', (
    tester,
  ) async {
    // Neutral — статичный фон: тикеру нечего анимировать даже с анимациями.
    await pumpApp(
      tester,
      route: '/',
      prefsValues: {
        PrefKeys.settings: _animatedSettings(),
        PrefKeys.theme: 'neutral',
      },
    );
    expect(_backdropTicking(tester), isFalse, reason: 'neutral статичен');
    await disposeApp(tester);

    // Candy + reduce-motion — статичный кадр.
    await pumpApp(tester, route: '/', prefsValues: {PrefKeys.theme: 'candy'});
    expect(_backdropTicking(tester), isFalse, reason: 'reduce-motion');
    await disposeApp(tester);
  });

  testWidgets('фон: анимация встаёт, когда приложение не в фокусе', (
    tester,
  ) async {
    await pumpApp(
      tester,
      route: '/',
      prefsValues: {
        PrefKeys.settings: _animatedSettings(),
        PrefKeys.theme: 'candy',
      },
    );
    expect(_backdropTicking(tester), isTrue, reason: 'candy анимирован');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(_backdropTicking(tester), isFalse, reason: 'alt-tab — фон замер');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(_backdropTicking(tester), isTrue, reason: 'вернулись — пошёл');
    await disposeApp(tester);
  });
}
