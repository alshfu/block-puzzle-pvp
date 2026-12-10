/// support.dart — общие помощники тестов-инвариантов.
///
/// За что отвечает файл:
///   Инфраструктура для `test/invariants/`: контейнер с чистым хранилищем
///   ([makeContainer]), запуск всего приложения с подменённой сетью ([pumpApp],
///   [disposeApp]), детерминированный «первый допустимый ход» ([playFirstLegal]),
///   полный отпечаток партии ([fingerprint]) и правил ([ruleFields]).
///
/// Зачем: инварианты сравнивают состояние ЦЕЛИКОМ (а не пару полей), чтобы
/// ловить потери при сохранении/восстановлении и побочные эффекты паузы.
library;

import 'dart:convert';
import 'dart:io';

import 'package:block_duel/app.dart';
import 'package:block_duel/core/core.dart';
import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/game_state.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/game/saved_game.dart';
import 'package:block_duel/online/transport_provider.dart';
import 'package:block_duel/platform/window_service.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:block_duel/ui/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../online/fake_transport.dart';

/// Настройки для тестов: без музыки и без декоративных анимаций фона.
const String quietSettings =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"ru"}';

/// Контейнер провайдеров с чистым (или заданным) хранилищем.
Future<ProviderContainer> makeContainer([
  Map<String, Object> prefsValues = const {},
]) async {
  SharedPreferences.setMockInitialValues({...prefsValues});
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
}

/// Семейства шрифтов тем → файлы в `assets/fonts/`.
const Map<String, String> _fontFiles = {
  'BricolageGrotesque': 'BricolageGrotesque.ttf',
  'DMMono': 'DMMono-Regular.ttf',
  'Fredoka': 'Fredoka.ttf',
  'Baloo2': 'Baloo2.ttf',
  'Oswald': 'Oswald.ttf',
  'ShareTechMono': 'ShareTechMono-Regular.ttf',
  // Запасные шрифты с кириллицей (см. cyrillicFallbackFor).
  'Onest': 'Onest.ttf',
  'Nunito': 'Nunito.ttf',
};

bool _fontsLoaded = false;

/// Подгружает настоящие шрифты тем. Без этого тесты меряют текст тестовым
/// шрифтом (каждая буква — квадрат), и ширина строк не похожа на реальную:
/// переполнения находились бы там, где в приложении их нет, и наоборот.
Future<void> loadAppFonts() async {
  if (_fontsLoaded) return;
  for (final e in _fontFiles.entries) {
    final file = File('assets/fonts/${e.value}');
    final loader = FontLoader(e.key)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
  _fontsLoaded = true;
}

/// Ошибки рендера (переполнения, исключения build/layout), пойманные за время
/// [body]. Каждая — «сообщение @ файл:строка» виджета-виновника.
Future<List<String>> collectRenderErrors(Future<void> Function() body) async {
  final found = <String>[];
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.toString();
    final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(text)?.group(0);
    final what = details.exceptionAsString().split('\n').first.trim();
    found.add(where == null ? what : '$what @ $where');
  };
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return found;
}

/// Запускает всё приложение на маршруте [route] с окном [size].
/// Сеть подменена [FakeTransport] — онлайн-экраны не ходят наружу; созданные
/// транспорты складываются в [transports], чтобы тест играл роль сервера.
/// [window] подменяет сервис окна (по умолчанию — заглушка, как на телефоне).
Future<void> pumpApp(
  WidgetTester tester, {
  required String route,
  Size size = const Size(450, 950),
  Map<String, Object> prefsValues = const {},
  List<FakeTransport>? transports,
  WindowService? window,
}) async {
  await loadAppFonts();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    PrefKeys.settings: quietSettings,
    ...prefsValues,
  });
  final prefs = await SharedPreferences.getInstance();
  appRouter.go('/');
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        transportFactoryProvider.overrideWithValue((uri) {
          final fake = FakeTransport();
          transports?.add(fake);
          return fake;
        }),
        // Десктопные сценарии: поддельное управляемое окно.
        if (window != null) windowServiceProvider.overrideWithValue(window),
      ],
      child: const BlockDuelApp(),
    ),
  );
  await tester.pump();
  appRouter.go(route);
  // Переход между страницами длится до ~0.8 c: дожидаемся конца, иначе
  // измерения координат попадают на середину анимации.
  await settle(tester, 10);
}

/// Несколько кадров с фиксированным шагом (на игровых экранах крутятся
/// таймеры — `pumpAndSettle` не сходится).
Future<void> settle(WidgetTester tester, [int frames = 4]) async {
  for (int i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

/// Снимает приложение с экрана, чтобы провайдеры погасили свои таймеры.
Future<void> disposeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

/// Центр клетки ([r], [c]) доски 9×9 внутри прямоугольника [board].
Offset cellCenter(Rect board, int r, int c) => Offset(
  board.left + (c + 0.5) * board.width / boardSize,
  board.top + (r + 0.5) * board.height / boardSize,
);

/// Все поля правил — для сравнения «правила не изменились».
Map<String, Object?> ruleFields(RuleConfig c) => {
  'handSize': c.handSize,
  'rotationEnabled': c.rotationEnabled,
  'flipEnabled': c.flipEnabled,
  'sharedBag': c.sharedBag,
  'comboEnabled': c.comboEnabled,
  'comboCap': c.comboCap,
  'comboStep': c.comboStep,
  'perfectClearBonus': c.perfectClearBonus,
  'scoreRowPts': c.scoreRowPts,
  'scoreColPts': c.scoreColPts,
  'scoreBoxPts': c.scoreBoxPts,
  'multiClearStep': c.multiClearStep,
  'comboExpStep': c.comboExpStep,
  'speedBonusMax': c.speedBonusMax,
  'placementBonus': {
    for (final e in c.placementBonus.entries) e.key.name: e.value,
  },
  'turnTimerEnabled': c.turnTimerEnabled,
  'turnTimeStart': c.turnTimeStart,
  'turnTimeDecay': c.turnTimeDecay,
  'turnTimeMin': c.turnTimeMin,
  'onTimeout': c.onTimeout.name,
};

/// Полный отпечаток партии: всё, что игрок видит и что влияет на исход.
/// Время хода округлено до десятых (шаг тикера).
String fingerprint(GameState s) => jsonEncode({
  'board': encodeBoard(s.board),
  'current': s.current,
  'round': s.round,
  'gameOver': s.gameOver,
  'winner': s.winner,
  'selected': s.selectedPieceId,
  'orient': s.orientIndex,
  'limit': s.turnLimit.isFinite ? s.turnLimit.toStringAsFixed(1) : 'inf',
  'remaining': s.turnRemaining.isFinite
      ? s.turnRemaining.toStringAsFixed(1)
      : 'inf',
  'players': [
    for (final p in s.players)
      {
        'name': p.name,
        'score': p.score,
        'combo': p.combo,
        'hand': [for (final h in p.hand) '${h.id}:${h.type.name}'],
      },
  ],
  'next': [for (final t in s.nextPieces) t.name],
  'hint': [for (final h in s.hintCells) '${h.r},${h.c}'],
  'rules': ruleFields(s.cfg),
});

/// Отпечаток без выбора/подсказки и остатка времени — для сравнения двух
/// партий, которые должны идти одинаково.
String gameplayFingerprint(GameState s) {
  final m = jsonDecode(fingerprint(s)) as Map<String, dynamic>
    ..remove('selected')
    ..remove('orient')
    ..remove('hint')
    ..remove('remaining');
  return jsonEncode(m);
}

/// Делает первый допустимый ход текущего игрока (детерминированный перебор:
/// фигуры руки → ориентации → клетки). Возвращает `false`, если хода нет.
bool playFirstLegal(ProviderContainer c, MatchConfig config) {
  final vm = c.read(gameProvider(config).notifier);
  final start = c.read(gameProvider(config));
  if (start.gameOver) return false;
  for (final piece in start.currentPlayer.hand) {
    vm.selectPiece(piece.id);
    for (int o = 0; o < 8; o++) {
      final s = c.read(gameProvider(config));
      for (int r = 0; r < boardSize; r++) {
        for (int col = 0; col < boardSize; col++) {
          if (s.canPlaceAt(r, col)) {
            vm.placeAt(r, col);
            return true;
          }
        }
      }
      vm.rotateSelected();
    }
  }
  vm.deselect();
  return false;
}
