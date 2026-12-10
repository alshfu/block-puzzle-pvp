/// steam_achievements.dart — список достижений для Steamworks.
///
/// За что отвечает файл:
///   Печатает CSV со всеми ачивками игры в виде, удобном для заведения
///   достижений в Steamworks: API-имя (равно id ачивки — именно его клиент
///   передаёт в Steam), название и описание на русском и английском.
///   Английский берётся из словаря `lib/l10n/en/`; пока перевода нет, в
///   колонке остаётся русский текст.
///
/// Запуск: `dart run tools/steam_achievements.dart > steam/achievements.csv`
library;

import 'dart:io';

import 'package:block_duel/achievements/definitions.dart';
import 'package:block_duel/l10n/tr.dart';

String _csv(String s) => '"${s.replaceAll('"', '""')}"';

void main() {
  stdout.writeln('api_name,title_ru,description_ru,title_en,description_en');
  for (final def in achievementsById.values) {
    stdout.writeln(
      [
        def.id,
        _csv(def.title),
        _csv(def.description),
        _csv(translationFor(def.title, AppLanguage.en) ?? def.title),
        _csv(
          translationFor(def.description, AppLanguage.en) ?? def.description,
        ),
      ].join(','),
    );
  }
}
