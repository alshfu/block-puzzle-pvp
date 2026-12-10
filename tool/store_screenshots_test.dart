/// store_screenshots_test.dart — заготовки скриншотов для страницы Steam.
///
/// За что отвечает файл:
///   Рендерит экраны игры в 1920×1080 на английском и сохраняет PNG в
///   `steam/store/screenshots/`. Это не тест поведения, а генератор картинок:
///   он лежит вне `test/` и в обычный `flutter test` не входит.
///
/// Запуск: `flutter test tool/store_screenshots_test.dart --update-goldens`
///
/// Ограничение: рендер идёт движком тестов (без тени текста от шейдеров
/// платформы и без анимаций) — для финальной страницы скриншоты партии лучше
/// переснять с живой десктопной сборки.
library;

import 'dart:io';

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/invariants/support.dart';

const _size = Size(1920, 1080);

const _settings =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

Future<void> _loadIconFont() async {
  // Material Icons лежат в кэше Flutter SDK; без них иконки — пустые квадраты.
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final file = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (!file.existsSync()) return;
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
  await loader.load();
}

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  const shots = <(String, String, String)>[
    ('01_menu', '/', 'night'),
    ('02_game', '/game/botvbot', 'night'),
    ('03_silhouettes', '/puzzle', 'candy'),
    ('04_achievements', '/achievements', 'night'),
    ('05_theme_builder', '/theme-builder', 'neutral'),
    ('06_game_candy', '/game/botvbot', 'candy'),
  ];

  for (final (name, route, theme) in shots) {
    testWidgets('скриншот $name', (tester) async {
      await _loadIconFont();
      await pumpApp(
        tester,
        route: route,
        size: _size,
        prefsValues: {PrefKeys.settings: _settings, PrefKeys.theme: theme},
      );
      await settle(tester, 12);
      if (route.startsWith('/game/')) {
        // Партия ИИ против ИИ: даём сыграть несколько десятков ходов, чтобы
        // на снимке была живая позиция, а не пустая доска.
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        // Дать доиграть анимации подсветки активного игрока.
        await tester.pump(const Duration(milliseconds: 400));
      }
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('../steam/store/screenshots/$name.png'),
      );
      await disposeApp(tester);
    });
  }
}
