/// dictionary_test.dart — тесты локализации (словарь и функции перевода).
///
/// За что отвечает файл:
///   Проверяет `lib/l10n/tr.dart` и целостность английского словаря, а также
///   держит «храповик» по непереведённым строкам: их число в `lib/` может
///   только уменьшаться. Цель — ноль; тогда храповик заменяется строгим
///   равенством нулю.
///
/// Тесты:
///   - `tr` подставляет аргументы и откатывается на русский без перевода;
///   - `plural` выбирает русские и английские формы;
///   - `resolveLanguage` учитывает настройку и язык системы;
///   - в частях словаря нет дублей ключей, плейсхолдеры ключа и значения
///     совпадают, переводы не содержат кириллицы;
///   - непереведённых русских строк не больше [maxUntranslated].
library;

import 'package:block_duel/l10n/en/en.dart';
import 'package:block_duel/l10n/tr.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tools/l10n_scan.dart';

/// Потолок непереведённых строк. Только уменьшать. Список —
/// `dart run tools/l10n_scan.dart lib`.
const int maxUntranslated = 849;

final RegExp _placeholder = RegExp(r'\{(\w+)\}');
final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');

Set<String> _placeholders(String s) =>
    _placeholder.allMatches(s).map((m) => m.group(1)!).toSet();

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  test('tr: русский — исходная строка, аргументы подставляются', () {
    expect(tr('Нет такого ключа {n}', {'n': 3}), 'Нет такого ключа 3');
  });

  test('tr: английский берётся из словаря, без перевода — русский', () {
    currentLanguage = AppLanguage.en;
    expect(tr('Выйти из игры'), 'Quit game');
    expect(tr('Строка без перевода'), 'Строка без перевода');
  });

  test('plural: русские формы one/few/many', () {
    String f(int n) => plural(n, one: 'ход', few: 'хода', many: 'ходов');
    expect(f(1), 'ход');
    expect(f(2), 'хода');
    expect(f(5), 'ходов');
    expect(f(11), 'ходов');
    expect(f(21), 'ход');
    expect(f(112), 'ходов');
  });

  test(
    'resolveLanguage: настройка важнее системы; system → ru только для ru',
    () {
      expect(resolveLanguage('ru', 'en'), AppLanguage.ru);
      expect(resolveLanguage('en', 'ru'), AppLanguage.en);
      expect(resolveLanguage('system', 'ru'), AppLanguage.ru);
      expect(resolveLanguage('system', 'de'), AppLanguage.en);
      expect(resolveLanguage('мусор', 'en'), AppLanguage.en);
    },
  );

  test('словарь: нет дублей ключей между частями', () {
    final seen = <String>{};
    final dups = <String>[];
    for (final part in enParts) {
      for (final key in part.keys) {
        if (!seen.add(key)) dups.add(key);
      }
    }
    expect(dups, isEmpty, reason: 'дубли ключей: ${dups.join(' | ')}');
  });

  test('словарь: плейсхолдеры совпадают, в переводе нет кириллицы', () {
    final problems = <String>[];
    enTranslations.forEach((ru, en) {
      if (!_placeholders(ru).containsAll(_placeholders(en)) ||
          !_placeholders(en).containsAll(_placeholders(ru))) {
        problems.add('плейсхолдеры: "$ru" → "$en"');
      }
      if (_cyrillic.hasMatch(en)) problems.add('кириллица в переводе: "$en"');
      if (en.trim().isEmpty) problems.add('пустой перевод: "$ru"');
    });
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('храповик: непереведённых русских строк не становится больше', () {
    final bad = scanRussianLiterals().where((l) => l.untranslated).toList();
    expect(
      bad.length,
      lessThanOrEqualTo(maxUntranslated),
      reason:
          'Появились новые русские строки без перевода. Добавь их в '
          'lib/l10n/en/ (интерполяцию перепиши через tr с аргументами). '
          'Список: dart run tools/l10n_scan.dart lib',
    );
  });
}
