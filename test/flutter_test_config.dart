/// flutter_test_config.dart — общая настройка всех тестов.
///
/// За что отвечает файл:
///   Flutter выполняет [testExecutable] перед каждым тестовым файлом. Здесь
///   тестовой «системе» задаётся русский язык: исходный язык строк в коде —
///   русский, и тесты ищут русские подписи. Без этого приложение в режиме
///   языка «как в системе» выбрало бы английский (тестовая локаль по
///   умолчанию — en_US), и тесты зависели бы от полноты словаря.
///
///   Тесты английского интерфейса задают язык явно (настройка `language`
///   или `currentLanguage`).
///
///   Часы blitz-таймера: в приложении это монотонный `Stopwatch`, а в тестах —
///   часы виртуального времени (`package:clock`, ими управляют и `fakeAsync`,
///   и `testWidgets`). Иначе таймер хода шёл бы по настоящему времени, пока
///   тест «проматывает» виртуальное, и тесты перестали бы быть
///   детерминированными. Тест настоящих часов подменяет `blitzClockProvider`.
library;

import 'dart:async';
import 'dart:ui';

import 'package:block_duel/game/game_notifier.dart';
// `clock` приходит транзитивно с flutter_test/fake_async; pubspec не трогаем.
// ignore: depend_on_referenced_packages
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

/// Точка входа тестового файла: русская локаль системы, затем сами тесты.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .localeTestValue = const Locale(
    'ru',
  );
  debugBlitzClockFactory = () {
    final watch = clock.stopwatch()..start();
    return () => watch.elapsed;
  };
  await testMain();
}
