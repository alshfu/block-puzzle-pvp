/// build_flags.dart — флаги сборки и платформенные возможности (Model-слой).
///
/// За что отвечает файл:
///   Единственное место, где решается «что показывать на этой платформе».
///   Виджеты не проверяют платформу сами — они спрашивают именованную
///   возможность отсюда. Нужен для десктопных сборок и Steam
///   (см. `STEAM_STRATEGY.md`, этап 2).
///
/// Ключевые элементы:
///   [steamBuild]            — сборка для Steam (`--dart-define=STEAM=true`).
///   [isDesktopNative]       — нативный десктоп (Windows / Linux / macOS), не web.
///   [supportsHaptics]       — есть ли смысл в настройках вибрации.
///   [supportsPushSettings]  — показывать ли раздел push-уведомлений.
///   [supportsStoreRating]   — показывать ли запрос «оцените в сторе».
///   [showsRealMoneyPacks]   — показывать ли пакеты кристаллов за деньги.
///   [showsShowcaseMode]     — показывать ли режим «Авто-шоу» (стрим-инструмент).
///   [showsCloudAccount]     — показывать ли вход через Google / Firebase.
///   [isModeInRelease]       — входит ли режим в состав сборки (в Steam-
///                             релизе 1.0 — дуэль 9×9 и «Силуэты»).
///   [showsMode]             — то же для текущей сборки.
///   [steamBlockedRoutes]    — маршруты скрытых режимов.
///   [releaseRedirect]       — куда увести переход на скрытый маршрут
///                             (используется роутером: режим недоступен не
///                             только из меню, но и по прямому адресу).
///
/// Платформа берётся из `defaultTargetPlatform`, поэтому в тестах её можно
/// подменить через `debugDefaultTargetPlatformOverride`.
library;

import 'package:flutter/foundation.dart';

/// Сборка для Steam. Включается `--dart-define=STEAM=true`.
///
/// В Steam-сборке скрыто всё, что противоречит правилам площадки или не имеет
/// там смысла: оплата мимо Steam, вход через сторонний аккаунт, ссылки на
/// веб-версию, инструменты стриминга.
const bool steamBuild = bool.fromEnvironment('STEAM');

/// Нативный десктоп: Windows, Linux или macOS (не web).
bool get isDesktopNative =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Есть ли на платформе вибрация (на десктопе настройка бессмысленна).
bool get supportsHaptics => !isDesktopNative;

/// Показывать ли настройки push-уведомлений (на десктопе их нет).
bool get supportsPushSettings => !isDesktopNative;

/// Показывать ли запрос «оцените приложение в сторе» (на десктопе стора нет,
/// в Steam отзывы оставляют на странице магазина).
bool get supportsStoreRating => !isDesktopNative;

/// Показывать ли пакеты кристаллов за реальные деньги. В Steam любая оплата
/// обязана идти через Steam, поэтому собственные пакеты там скрыты.
bool get showsRealMoneyPacks => !steamBuild;

/// Показывать ли режим «Авто-шоу»: это инструмент ведущего эфира (захват
/// экрана, ключ трансляции, ссылка на веб-версию), а не игровой режим.
bool get showsShowcaseMode => !steamBuild;

/// Показывать ли раздел облачного аккаунта (Google / Firebase). В Steam
/// личность игрока — это Steam-аккаунт.
bool get showsCloudAccount => !steamBuild;

/// Режимы, не входящие в Steam-релиз 1.0: прототипы, которые пока не
/// доведены до уровня основной игры. Имена — как у `GameMode.name`.
const Set<String> steamHiddenModes = {
  'memoryDuel',
  'match3',
  'coop',
  'memorySolo',
  'showcase',
};

/// Входит ли режим [modeName] в состав сборки. Вне Steam доступны все режимы.
bool isModeInRelease(String modeName, {required bool steam}) =>
    !steam || !steamHiddenModes.contains(modeName);

/// Показывать ли режим [modeName] в текущей сборке.
bool showsMode(String modeName) => isModeInRelease(modeName, steam: steamBuild);

/// Маршруты режимов, скрытых в Steam-сборке (см. [steamHiddenModes]), плюс
/// очередь зрителей эфира `/challenge` — она существует только ради
/// «Авто-шоу».
const Set<String> steamBlockedRoutes = {
  '/memory',
  '/memory-duel',
  '/match3',
  '/coop',
  '/showcase',
  '/challenge',
};

/// Куда перенаправить переход на [path]: `'/'`, если маршрут скрыт в этой
/// сборке, иначе `null` (переход разрешён). Вне Steam открыто всё.
String? releaseRedirect(String path, {required bool steam}) {
  if (!steam) return null;
  final bare = path.split('?').first.split('#').first;
  final first = bare.split('/').where((s) => s.isNotEmpty).firstOrNull;
  if (first == null) return null;
  return steamBlockedRoutes.contains('/$first') ? '/' : null;
}
