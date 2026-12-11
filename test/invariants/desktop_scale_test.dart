/// desktop_scale_test.dart — десктопное масштабирование раскладки (Steam).
///
/// За что отвечает файл:
///   Охраняет «на большом мониторе игра заполняет экран, на телефоне ничего
///   не меняется»:
///     • чистые хелперы `desktopScale` / `desktopCanvasSize` / `wideBoardSide` /
///       `contentMaxWidth` /
///       `gridColumns` / `contentGridColumns` — юнит-тесты по опорным окнам
///       (телефон, Steam Deck 1280×800, 1920×1080, 4K);
///     • поле 9×9 (офлайн и онлайн): сторона ≥ 800 на 1920×1080, растёт на 4K,
///       а на телефоне 390×844 остаётся прежней (358 = 390 − поля 2×16);
///     • на 1280×800 (Steam Deck) поле, табло и рука целиком в окне, без
///       прокрутки; на увеличенной панели тап по руке попадает в фигуру;
///     • `cardRows` — сетка карточек: одна колонка возвращает список как есть.
library;

import 'package:block_duel/online/transport.dart';
import 'package:block_duel/platform/window_service.dart';
import 'package:block_duel/ui/responsive.dart';
import 'package:block_duel/ui/router.dart';
import 'package:block_duel/ui/widgets/board_view.dart';
import 'package:block_duel/ui/widgets/card_grid.dart';
import 'package:block_duel/ui/widgets/hand_view.dart';
import 'package:block_duel/ui/widgets/scoreboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../online/fake_transport.dart';
import '../online/online_samples.dart';
import 'support.dart';

const _phone = Size(390, 844);
const _deck = Size(1280, 800);
const _fullHd = Size(1920, 1080);
const _uhd = Size(3840, 2160);

/// Сторона поля 9×9 на телефоне 390×844 до десктопного масштабирования.
const double _phoneBoardSide = 358;

const _offlineRoute =
    '/game/bot?bot=medium&rot=1&flip=0&hand=3&blitz=1&bp=normal';

/// Открывает онлайн-партию в окне [size] и «подключает» матч (наш ход).
Future<void> _pumpOnline(WidgetTester tester, Size size) async {
  final transports = <FakeTransport>[];
  await pumpApp(
    tester,
    route: '/online/game/room-1',
    size: size,
    transports: transports,
  );
  transports.last.emitStatus(TransportStatus.open);
  transports.last.emit({
    'type': 'joined',
    'you': 0,
    'state': sampleStateJson(),
  });
  await settle(tester);
}

/// Открывает партию (офлайн или онлайн) в окне [size], возвращает
/// прямоугольники поля, табло и руки; ошибки рендера роняют тест.
Future<({Rect board, Rect score, Rect hand})> _measure(
  WidgetTester tester,
  Size size, {
  required bool online,
}) async {
  late Rect board, score, hand;
  final errors = await collectRenderErrors(() async {
    if (online) {
      await _pumpOnline(tester, size);
    } else {
      await pumpApp(tester, route: _offlineRoute, size: size);
      await settle(tester);
    }
    board = tester.getRect(find.byType(BoardView));
    score = tester.getRect(find.byType(Scoreboard));
    hand = tester.getRect(find.byType(HandView));
    await disposeApp(tester);
    appRouter.go('/');
  });
  expect(errors, isEmpty, reason: errors.join('\n'));
  return (board: board, score: score, hand: hand);
}

void main() {
  test('widePanelSpec: просторная панель только когда помещается', () {
    expect(widePanelSpec(_deck).width, 420);
    expect(widePanelSpec(_fullHd).handScale, 1.45);
    // Узкое высокое окно: поле забирает ширину — панель прежняя.
    final tight = widePanelSpec(const Size(900, 800));
    expect(tight.width, 330);
    expect(tight.handScale, 1.0);
  });

  group('desktopScale', () {
    test('телефон, планшет и Steam Deck — ровно 1.0', () {
      expect(desktopScale(const Size(320, 568)), 1.0);
      expect(desktopScale(_phone), 1.0);
      expect(desktopScale(const Size(820, 1180)), 1.0);
      expect(desktopScale(_deck), 1.0);
    });

    test('растёт с окном и берёт меньшую из сторон', () {
      expect(desktopScale(const Size(1440, 900)), closeTo(1.125, 1e-9));
      expect(desktopScale(_fullHd), closeTo(1.35, 1e-9));
      // Сверхширокое окно: решает высота, а не ширина.
      expect(desktopScale(const Size(3440, 1080)), closeTo(1.35, 1e-9));
      // Высокое узкое: решает ширина.
      expect(desktopScale(const Size(1280, 2000)), 1.0);
    });

    test('зажат в 1.0…1.8', () {
      expect(desktopScale(_uhd), desktopScaleMax);
      expect(desktopScale(const Size(10000, 10000)), 1.8);
      expect(desktopScale(Size.zero), 1.0);
      expect(desktopScale(const Size(double.nan, 800)), 1.0);
    });
  });

  group('wideBoardSide / contentMaxWidth / gridColumns', () {
    test('предел стороны поля: не меньше базового, до 80 % высоты окна', () {
      expect(wideBoardSide(const Size(740, 360)), 520);
      expect(wideBoardSide(_deck), 640);
      expect(wideBoardSide(_fullHd), 864);
      expect(wideBoardSide(_uhd), 1728);
      expect(wideBoardSide(_deck, base: 460), 640);
      expect(wideBoardSide(const Size(900, 500), base: 460), 460);
    });

    test('колонка содержимого: до 1280 — прежняя, дальше половина окна', () {
      expect(contentMaxWidth(390), 460);
      expect(contentMaxWidth(1279), 460);
      expect(contentMaxWidth(1279, base: 520), 520);
      expect(contentMaxWidth(1280), 640);
      expect(contentMaxWidth(1920), 960);
      expect(contentMaxWidth(3840), 1200);
    });

    test('число колонок сетки', () {
      expect(gridColumns(420), 1);
      expect(gridColumns(600), 2);
      expect(gridColumns(920), 3);
      expect(gridColumns(5000), 3);
      expect(gridColumns(5000, max: 4), 4);
      expect(gridColumns(0), 1);
      expect(gridColumns(double.infinity), 1);
    });

    test('сетка списочного экрана: одна колонка на всём, что уже 1280', () {
      expect(contentGridColumns(320), 1);
      expect(contentGridColumns(820), 1);
      expect(contentGridColumns(1279), 1);
      expect(contentGridColumns(1280), 2);
      expect(contentGridColumns(1920), 3);
    });
  });

  test('макетный холст: окно, уменьшенное в desktopScale раз', () {
    expect(desktopCanvasSize(_phone), _phone);
    expect(desktopCanvasSize(_deck), _deck);
    final hd = desktopCanvasSize(_fullHd);
    expect(hd.width, closeTo(1422.2, 0.1));
    expect(hd.height, closeTo(800, 1e-6));
    final uhd = desktopCanvasSize(_uhd);
    expect(uhd.width, closeTo(2133.3, 0.1));
    expect(uhd.height, closeTo(1200, 1e-6));
  });

  group('cardRows', () {
    const cards = [Text('a'), Text('b'), Text('c')];

    test('одна колонка — список без изменений', () {
      expect(cardRows(cards, columns: 1), same(cards));
    });

    test('несколько колонок — по строке на каждые N карточек', () {
      expect(cardRows(cards, columns: 2), hasLength(2));
      expect(cardRows(cards, columns: 3), hasLength(1));
    });
  });

  for (final online in [false, true]) {
    final name = online ? 'онлайн' : 'офлайн';

    testWidgets('$name: телефон 390×844 — поле прежнего размера', (
      tester,
    ) async {
      final m = await _measure(tester, _phone, online: online);
      expect(m.board.width, _phoneBoardSide);
      expect(m.board.height, _phoneBoardSide);
    });

    testWidgets('$name: 1920×1080 — поле не меньше 800', (tester) async {
      final m = await _measure(tester, _fullHd, online: online);
      expect(m.board.width, greaterThanOrEqualTo(800));
      expect(m.board.width, m.board.height);
      expect(m.board.height, lessThanOrEqualTo(_fullHd.height * 0.8 + 0.01));
      // Панель растёт вместе с полем (просторная 420 × 1.35).
      expect(m.score.width, closeTo(420 * 1.35, 0.5));
    });

    testWidgets('$name: 3840×2160 — поле растёт, но не выше 80 % окна', (
      tester,
    ) async {
      final m = await _measure(tester, _uhd, online: online);
      expect(m.board.width, greaterThanOrEqualTo(1600));
      expect(m.board.height, lessThanOrEqualTo(_uhd.height * 0.8 + 0.01));
      expect(m.score.width, closeTo(420 * 1.8, 0.5));
    });

    testWidgets('$name: Steam Deck 1280×800 — всё в окне без прокрутки', (
      tester,
    ) async {
      final m = await _measure(tester, _deck, online: online);
      final window = Offset.zero & _deck;
      expect(m.board.width, greaterThanOrEqualTo(600));
      for (final rect in [m.board, m.score, m.hand]) {
        expect(window.contains(rect.topLeft), isTrue, reason: '$rect');
        expect(window.contains(rect.bottomRight), isTrue, reason: '$rect');
      }
      // Поле и панель не накладываются.
      expect(m.board.right, lessThan(m.score.left));
    });
  }

  testWidgets('1920×1080: тап по увеличенной руке выбирает фигуру', (
    tester,
  ) async {
    await pumpApp(tester, route: _offlineRoute, size: _fullHd);
    await settle(tester);
    final slot = find
        .descendant(of: find.byType(HandView), matching: find.byType(InkWell))
        .first;
    // Цель нажатия на большом окне крупнее телефонной.
    expect(tester.getRect(slot).width, greaterThanOrEqualTo(48));
    await tester.tap(slot);
    await tester.pump();
    final state = tester.widget<BoardView>(find.byType(BoardView)).state;
    expect(state.selectedPiece, isNotNull);
    await disposeApp(tester);
    appRouter.go('/');
  });

  testWidgets('меню 1920×1080: режимы и «Выйти» видны без прокрутки', (
    tester,
  ) async {
    final errors = await collectRenderErrors(() async {
      // Десктопное окно: внизу есть кнопка «Выйти из игры».
      await pumpApp(
        tester,
        route: '/',
        size: _fullHd,
        window: _DesktopWindow(),
      );
      await settle(tester);
      final window = Offset.zero & _fullHd;
      // Последняя карточка списка и кнопка выхода целиком в окне.
      for (final text in ['Обучение', 'Выйти из игры']) {
        final rect = tester.getRect(find.text(text));
        expect(window.contains(rect.topLeft), isTrue, reason: '$text $rect');
        expect(
          window.contains(rect.bottomRight),
          isTrue,
          reason: '$text $rect',
        );
      }
      final scrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      expect(scrollable.position.maxScrollExtent, 0);
      await disposeApp(tester);
    });
    expect(errors, isEmpty, reason: errors.join('\n'));
  });

  testWidgets('меню: на 1920×1080 карточки режимов крупнее, чем на 1280×800', (
    tester,
  ) async {
    Future<double> cardTitleHeight(Size size) async {
      await pumpApp(tester, route: '/', size: size);
      await settle(tester);
      final h = tester.getRect(find.text('С ботом')).height;
      await disposeApp(tester);
      return h;
    }

    final deck = await cardTitleHeight(_deck);
    final fullHd = await cardTitleHeight(_fullHd);
    expect(fullHd, greaterThan(deck * 1.2));
  });
}

/// Поддельное десктопное окно: включает кнопку «Выйти из игры» в меню.
class _DesktopWindow extends WindowService {
  @override
  bool get supported => true;

  @override
  Future<void> init() async {}

  @override
  Future<void> setFullscreen(bool on) async {}

  @override
  Future<void> quit() async {}
}
