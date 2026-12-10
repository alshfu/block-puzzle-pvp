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
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// Точка входа тестового файла: русская локаль системы, затем сами тесты.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .localeTestValue = const Locale(
    'ru',
  );
  await testMain();
}
