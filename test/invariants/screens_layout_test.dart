/// screens_layout_test.dart — каждый экран рисуется на любом окне и в любой теме.
///
/// За что отвечает файл:
///   Ловит класс багов «вёрстка ломается там, где её никто не смотрел»:
///   переполнение (RenderFlex overflow), исключения при построении, бесконечные
///   размеры — на узком телефоне, коротком окне, планшете и десктопе, во всех
///   трёх темах. Любая ошибка рендера во Flutter-тесте — исключение, поэтому
///   достаточно открыть экран и спросить `takeException()`.
///
/// Все проблемы собираются в один список — прогон показывает сразу весь
/// перечень «экран × окно × тема», а не только первую находку.
library;

import 'package:block_duel/storage/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Маршруты всех экранов приложения (игровые — с типичными параметрами).
const List<String> _routes = [
  '/',
  '/setup/bot',
  '/setup/hotseat',
  '/setup/botvbot',
  '/game/bot?bot=medium&rot=1&flip=0&hand=3&blitz=1&bp=normal',
  '/game/hotseat?bot=medium&rot=1&flip=1&hand=3&blitz=0&bp=normal',
  '/game/arcade',
  '/game/botvbot?bot=hard&rot=1&flip=0&hand=3&blitz=1&bp=hardcore',
  '/tutorial',
  '/profile',
  '/stats',
  '/settings',
  '/theme-builder',
  '/achievements',
  '/shop',
  '/quests',
  '/daily',
  '/season',
  '/showcase',
  '/challenge',
  '/memory',
  '/memory-duel',
  '/coop',
  '/match3',
  '/puzzle',
  '/online',
  '/leaderboard',
  '/online/game/test-room',
];

/// Окна: узкий телефон, обычный телефон, короткое окно (ландшафт/ресайз),
/// планшет, десктоп.
const Map<String, Size> _viewports = {
  'телефон 320×568': Size(320, 568),
  'телефон 390×844': Size(390, 844),
  'короткое 740×360': Size(740, 360),
  'планшет 820×1180': Size(820, 1180),
  'десктоп 1440×900': Size(1440, 900),
  // Steam: Deck, Full HD и 4K — здесь включается десктопное масштабирование.
  'Steam Deck 1280×800': Size(1280, 800),
  'Full HD 1920×1080': Size(1920, 1080),
  '4K 3840×2160': Size(3840, 2160),
};

void main() {
  for (final theme in ['neutral', 'candy', 'night']) {
    for (final vp in _viewports.entries) {
      testWidgets('все экраны без ошибок рендера: $theme, ${vp.key}', (
        tester,
      ) async {
        final problems = <String>[];
        for (final route in _routes) {
          final errors = await collectRenderErrors(() async {
            await pumpApp(
              tester,
              route: route,
              size: vp.value,
              prefsValues: {PrefKeys.theme: theme},
            );
            // Дать экрану пожить: таймеры хода, ход бота, анимации появления.
            await settle(tester, 8);
            await disposeApp(tester);
          });
          for (final e in errors.toSet()) {
            problems.add('$route → $e');
          }
        }
        expect(
          problems,
          isEmpty,
          reason:
              '${problems.length} экран(ов) с ошибкой рендера '
              '($theme, ${vp.key}):\n${problems.join('\n')}',
        );
      });
    }
  }
}
