/// tr.dart — локализация интерфейса (русский → другие языки), слой Model.
///
/// За что отвечает файл:
///   Лёгкая локализация в стиле gettext: исходный язык строк в коде —
///   русский, перевод ищется по самой русской строке в словаре языка.
///   Работает без `BuildContext`, поэтому годится и для ViewModel, и для
///   данных (ачивки, квесты), которые объявлены `const` и остаются на русском:
///   переводится строка в момент показа — `tr(def.title)`.
///
///   Почему не ARB/`AppLocalizations`: в проекте ~850 русских строк, большая
///   часть — в `const`-данных и нотифайерах без контекста. Словарь по исходной
///   строке позволяет не переписывать данные и переводить файлы независимо.
///
/// Ключевые элементы:
///   [AppLanguage]        — поддерживаемые языки ([AppLanguage.ru] — исходный).
///   [currentLanguage]    — активный язык (выставляет `app.dart` из настроек).
///   [resolveLanguage]    — настройка (`system`/`ru`/`en`) + язык системы → язык.
///   [tr]                 — перевод строки; `{имя}` подставляется из `args`.
///   [plural]             — выбор формы числа (one/few/many) и её перевод.
///   [translationFor]     — есть ли перевод (для тестов полноты словаря).
///
/// Правила для кода:
///   - интерполяцию `'Счёт $x'` писать как `tr('Счёт {x}', {'x': x})`;
///   - числовые формы — через [plural];
///   - новая русская строка → запись в словаре `lib/l10n/en/` (следит тест
///     `test/l10n/`).
library;

import 'en/en.dart';

/// Поддерживаемые языки интерфейса.
enum AppLanguage {
  /// Русский — исходный язык строк в коде.
  ru,

  /// Английский — основной язык для Steam.
  en,
}

/// Активный язык интерфейса. По умолчанию русский (исходный): так ведут себя
/// тесты и код, запущенный без `app.dart`.
AppLanguage currentLanguage = AppLanguage.ru;

/// Определяет язык по настройке [setting] (`system`, `ru`, `en`) и коду языка
/// системы [systemLanguageCode]. В режиме `system` русский включается только
/// для русской системы, во всех остальных случаях — английский.
AppLanguage resolveLanguage(String setting, String systemLanguageCode) {
  switch (setting) {
    case 'ru':
      return AppLanguage.ru;
    case 'en':
      return AppLanguage.en;
    default:
      return systemLanguageCode.toLowerCase().startsWith('ru')
          ? AppLanguage.ru
          : AppLanguage.en;
  }
}

/// Словарь языка [language] (русская строка → перевод). У исходного языка
/// словаря нет.
Map<String, String>? _dictionary(AppLanguage language) =>
    language == AppLanguage.en ? enTranslations : null;

/// Перевод русской строки [ru] на [language] или `null`, если его нет.
String? translationFor(String ru, AppLanguage language) =>
    _dictionary(language)?[ru];

/// Переводит русскую строку [ru] на активный язык и подставляет [args] на
/// места `{имя}`. Если перевода нет — возвращает исходную строку (лучше
/// русский текст, чем пустое место).
String tr(String ru, [Map<String, Object?> args = const {}]) {
  var text = _dictionary(currentLanguage)?[ru] ?? ru;
  if (args.isEmpty) return text;
  args.forEach((name, value) {
    text = text.replaceAll('{$name}', '$value');
  });
  return text;
}

/// Выбирает форму числа [n] и переводит её.
///
/// [one] — «1 ход», [few] — «2 хода», [many] — «5 ходов». В русском
/// используются все три формы, в английском — [one] для 1 и [many] для
/// остальных (их переводы — «move» и «moves»). Само число не добавляется:
/// `'$n ${plural(n, one: 'ход', few: 'хода', many: 'ходов')}'`.
String plural(
  int n, {
  required String one,
  required String few,
  required String many,
}) {
  final abs = n.abs();
  if (currentLanguage == AppLanguage.ru) {
    final mod10 = abs % 10;
    final mod100 = abs % 100;
    if (mod10 == 1 && mod100 != 11) return one;
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return few;
    return many;
  }
  return tr(abs == 1 ? one : many);
}
