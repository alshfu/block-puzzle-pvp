/// settings_en_test.dart — настройки на английском и помощники перевода.
///
/// За что отвечает файл:
///   Сквозная проверка перевода экрана настроек: `/settings` открывается с
///   языком `en` в десктопном и узком окне, тест проходит по всем вкладкам
///   (включая подтверждение сброса прогресса) и убеждается, что ни один
///   видимый текст ([Text] / [RichText]) и ни одна подсказка ([Tooltip]) не
///   содержат кириллицы. Плюс чистые тесты функций, которые переводят данные
///   в месте показа: [lobbyReasonText] и [displayNick], и перевод имён
///   игроков в [Scoreboard]-логике через `tr`.
///
/// Ключевые элементы:
///   [_cyrillicTexts] — видимые строки и подсказки экрана с кириллицей;
///   [_allowed]       — строки, которые намеренно остаются русскими.
library;

import 'package:block_duel/l10n/tr.dart';
import 'package:block_duel/online/lobby_reason.dart';
import 'package:block_duel/profile/display_nick.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../invariants/support.dart';

/// Настройки теста: тихо, без анимаций, английский язык.
const String _quietEn =
    '{"soundOn":false,"musicOn":false,"reduceMotion":true,"language":"en"}';

/// Десктопное окно (основная раскладка Steam-сборки).
const Size _desktop = Size(1440, 900);

/// Узкое окно (телефонная раскладка).
const Size _narrow = Size(390, 844);

final RegExp _cyrillic = RegExp('[А-Яа-яЁё]');

/// Строки, которые остаются русскими намеренно.
const Set<String> _allowed = {
  // Вариант выбора языка показывается на самом этом языке.
  'Русский',
};

/// Видимые строки и подсказки текущего экрана, в которых осталась кириллица.
List<String> _cyrillicTexts(WidgetTester tester) {
  final found = <String>{};
  for (final w in tester.widgetList<Text>(find.byType(Text))) {
    found.add(w.data ?? w.textSpan?.toPlainText() ?? '');
  }
  for (final w in tester.widgetList<RichText>(find.byType(RichText))) {
    found.add(w.text.toPlainText());
  }
  for (final w in tester.widgetList<Tooltip>(find.byType(Tooltip))) {
    found.add(w.message ?? w.richMessage?.toPlainText() ?? '');
  }
  return found
      .where((s) => !_allowed.contains(s) && _cyrillic.hasMatch(s))
      .toList();
}

void main() {
  tearDown(() => currentLanguage = AppLanguage.ru);

  for (final size in const [_desktop, _narrow]) {
    testWidgets('en: настройки ${size.width.toInt()}×${size.height.toInt()} — '
        'на всех вкладках нет русского текста', (tester) async {
      await pumpApp(
        tester,
        route: '/settings',
        size: size,
        prefsValues: {PrefKeys.settings: _quietEn},
      );
      expect(currentLanguage, AppLanguage.en);
      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Sound effects'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);

      await tester.tap(find.text('Display'));
      await settle(tester);
      expect(find.text('THEME'), findsOneWidget);
      expect(find.text('Reduce motion'), findsOneWidget);
      // Вариант языка «Русский» остаётся русским — он в списке разрешённых.
      expect(find.text('Русский'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);

      await tester.tap(find.text('Game'));
      await settle(tester);
      expect(find.text('GAMEPLAY'), findsOneWidget);
      expect(find.text('DEFAULT MATCH'), findsOneWidget);
      expect(find.text('Hard'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);

      await tester.tap(find.text('Account'));
      await settle(tester);
      expect(find.text('DATA'), findsOneWidget);
      expect(find.textContaining('v2.0.0'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);

      // Второй шаг сброса прогресса — предупреждение и подтверждение.
      final reset = find.text('Reset all progress');
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await settle(tester);
      expect(find.text('Yes, delete everything'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(_cyrillicTexts(tester), isEmpty);
      await disposeApp(tester);
    });
  }

  group('lobbyReasonText', () {
    test('известная причина сервера → понятный текст на активном языке', () {
      expect(
        lobbyReasonText('auth required'),
        'Для онлайн-игры нужно войти в аккаунт',
      );
      currentLanguage = AppLanguage.en;
      expect(lobbyReasonText('auth required'), 'Sign in to play online');
      for (final reason in knownServerReasons.keys) {
        final text = lobbyReasonText(reason);
        expect(text, isNot(reason), reason: reason);
        expect(_cyrillic.hasMatch(text), isFalse, reason: reason);
      }
    });

    test('в таблице есть все причины лобби, которые шлёт сервер', () {
      expect(
        knownServerReasons.keys,
        containsAll(const [
          'auth required',
          'auth failed',
          'auth unavailable',
          'reserved id',
          'queued from another session',
          'server restarting',
        ]),
      );
    });

    test('русская причина клиента переводится, неизвестная — как есть', () {
      expect(lobbyReasonText('соединение потеряно'), 'соединение потеряно');
      expect(lobbyReasonText('something odd'), 'something odd');
      currentLanguage = AppLanguage.en;
      expect(lobbyReasonText('соединение потеряно'), 'connection lost');
      expect(
        lobbyReasonText('не удалось подключиться к серверу'),
        'could not connect to the server',
      );
      expect(lobbyReasonText('ошибка'), 'error');
      expect(lobbyReasonText('something odd'), 'something odd');
    });
  });

  group('displayNick', () {
    test('ник по умолчанию переводится только на другом языке', () {
      expect(defaultNick, 'Игрок');
      expect(displayNick(defaultNick), 'Игрок');
      currentLanguage = AppLanguage.en;
      expect(displayNick(defaultNick), 'Player');
    });

    test('свой ник не меняется, даже если совпал с ключом словаря', () {
      currentLanguage = AppLanguage.en;
      expect(displayNick('Маша'), 'Маша');
      expect(displayNick('Бот'), 'Бот');
      expect(displayNick(''), '');
    });
  });

  test('имена игроков переводятся при показе, свои — проходят как есть', () {
    currentLanguage = AppLanguage.en;
    expect(tr('Ты'), 'You');
    expect(tr('Бот'), 'Bot');
    expect(tr('Игрок 1'), 'Player 1');
    expect(tr('Игрок 2'), 'Player 2');
    expect(tr('Zorro_77'), 'Zorro_77');
  });
}
