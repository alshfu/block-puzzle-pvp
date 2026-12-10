/// l10n_scan.dart — поиск русских строк в коде и проверка их перевода.
///
/// За что отвечает файл:
///   Статический сканер исходников `lib/`: находит строковые литералы с
///   кириллицей и сообщает, для каких нет записи в английском словаре
///   (`lib/l10n/en/`). Используется тестом `test/l10n/dictionary_test.dart`
///   и как отчёт из командной строки:
///
///     dart run tools/l10n_scan.dart            # сводка по файлам
///     dart run tools/l10n_scan.dart lib/ui     # только строки из каталога
///
/// Что считается строкой к переводу:
///   литерал в одинарных/двойных/тройных кавычках, содержащий кириллицу и
///   стоящий вне комментария. Соседние литералы, разделённые только пробелами
///   и переводами строк, склеиваются (так их видит компилятор) — ключ словаря
///   равен склеенной строке.
///
/// Что считается ошибкой, даже если перевод есть:
///   литерал с интерполяцией (`$x`, `${...}`) — его нельзя найти в словаре;
///   нужно переписать через `tr('… {x} …', {'x': x})`.
///
/// Исключения:
///   каталог `lib/l10n/`; строка с маркером `// l10n-ignore` в той же строке
///   кода (для текста, который намеренно не переводится).
library;

import 'dart:io';

import 'package:block_duel/l10n/en/en.dart';

/// Найденная русская строка.
class RuLiteral {
  /// Файл (путь от корня репозитория).
  final String file;

  /// Номер строки начала литерала (с 1).
  final int line;

  /// Значение литерала (после склейки соседних и снятия экранирования).
  final String value;

  /// Есть ли в литерале интерполяция `$…`.
  final bool interpolated;

  /// Создаёт запись о строке.
  const RuLiteral(this.file, this.line, this.value, this.interpolated);

  /// Нужна ли правка: интерполяция либо нет перевода.
  bool get untranslated => interpolated || !enTranslations.containsKey(value);
}

final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');

/// Все русские литералы в каталоге [root] (по умолчанию `lib`).
List<RuLiteral> scanRussianLiterals([String root = 'lib']) {
  final out = <RuLiteral>[];
  final files =
      Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) => !f.path.contains('lib/l10n/'))
          .where((f) => !f.path.endsWith('.g.dart'))
          .where((f) => !f.path.endsWith('.freezed.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in files) {
    out.addAll(_scanSource(f.path, f.readAsStringSync()));
  }
  return out;
}

/// Разбирает исходник [src] и возвращает русские литералы.
List<RuLiteral> _scanSource(String path, String src) {
  final out = <RuLiteral>[];
  final lines = src.split('\n');
  var i = 0;
  var line = 1;
  // Текущая склейка соседних литералов.
  StringBuffer? acc;
  var accLine = 0;
  var accInterp = false;

  void flush() {
    final a = acc;
    if (a == null) return;
    final value = a.toString();
    acc = null;
    if (!_cyrillic.hasMatch(value)) return;
    if (lines[accLine - 1].contains('// l10n-ignore')) return;
    out.add(RuLiteral(path, accLine, value, accInterp));
  }

  while (i < src.length) {
    final c = src[i];
    if (c == '\n') {
      line++;
      i++;
      continue;
    }
    if (c == ' ' || c == '\t' || c == '\r') {
      i++;
      continue;
    }
    // Комментарии не рвут склейку соседних литералов.
    if (src.startsWith('//', i)) {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
      continue;
    }
    if (src.startsWith('/*', i)) {
      final end = src.indexOf('*/', i + 2);
      final stop = end < 0 ? src.length : end + 2;
      line += '\n'.allMatches(src.substring(i, stop)).length;
      i = stop;
      continue;
    }
    final raw = c == 'r' && i + 1 < src.length && _isQuote(src[i + 1]);
    if (_isQuote(c) || raw) {
      if (raw) i++;
      final quote = src[i];
      final triple = src.startsWith(quote * 3, i);
      final delim = triple ? quote * 3 : quote;
      final startLine = line;
      i += delim.length;
      final buf = StringBuffer();
      var interp = false;
      while (i < src.length && !src.startsWith(delim, i)) {
        final ch = src[i];
        if (ch == '\n') line++;
        if (!raw && ch == r'\' && i + 1 < src.length) {
          final next = src[i + 1];
          buf.write(switch (next) {
            'n' => '\n',
            't' => '\t',
            _ => next,
          });
          i += 2;
          continue;
        }
        if (!raw && ch == r'$') {
          interp = true;
          if (i + 1 < src.length && src[i + 1] == '{') {
            // Пропускаем выражение целиком (с вложенными скобками/строками).
            var depth = 0;
            do {
              if (src[i] == '{') depth++;
              if (src[i] == '}') depth--;
              if (src[i] == '\n') line++;
              i++;
            } while (i < src.length && depth > 0);
            buf.write(r'${}');
            continue;
          }
        }
        buf.write(ch);
        i++;
      }
      i += delim.length;
      if (acc == null) {
        acc = StringBuffer();
        accLine = startLine;
        accInterp = false;
      }
      acc!.write(buf);
      accInterp = accInterp || interp;
      continue;
    }
    // Любой другой символ завершает склейку.
    flush();
    i++;
  }
  flush();
  return out;
}

bool _isQuote(String c) => c == "'" || c == '"';

/// Отчёт из командной строки: непереведённые строки по файлам.
void main(List<String> args) {
  final prefix = args.isEmpty ? 'lib' : args.first;
  final all = scanRussianLiterals().where((l) => l.file.startsWith(prefix));
  final bad = all.where((l) => l.untranslated).toList();
  final byFile = <String, List<RuLiteral>>{};
  for (final l in bad) {
    byFile.putIfAbsent(l.file, () => []).add(l);
  }
  for (final e in byFile.entries) {
    stdout.writeln('${e.key} — ${e.value.length}');
    if (args.isNotEmpty) {
      for (final l in e.value) {
        final mark = l.interpolated ? ' [интерполяция]' : '';
        stdout.writeln('  ${l.line}: ${l.value.replaceAll('\n', r'\n')}$mark');
      }
    }
  }
  stdout.writeln(
    'Итого: ${bad.length} без перевода из ${all.length} русских строк '
    '($prefix).',
  );
}
