/// l10n_dups.dart — поиск ключей, попавших в несколько частей словаря.
///
/// За что отвечает файл:
///   Печатает каждый русский ключ, встречающийся более чем в одной части
///   английского словаря (`enParts`), с номерами частей и переводами.
///   Нужен при слиянии веток перевода. Запуск: `dart run tools/l10n_dups.dart`.
library;

import 'dart:io';

import 'package:block_duel/l10n/en/en.dart';

void main() {
  final seen = <String, List<int>>{};
  for (var i = 0; i < enParts.length; i++) {
    for (final k in enParts[i].keys) {
      seen.putIfAbsent(k, () => []).add(i);
    }
  }
  var n = 0;
  seen.forEach((k, parts) {
    if (parts.length < 2) return;
    n++;
    final values = parts.map((i) => '[$i] ${enParts[i][k]}').join(' | ');
    stdout.writeln('${k.replaceAll('\n', r'\n')} => $values');
  });
  stdout.writeln('Дублей: $n');
}
