/// lead_to_win_test.dart — тесты досрочной победы по отрыву (ViewModel).
///
/// За что отвечает файл:
///   Проверяет зрительскую надстройку «Авто-шоу» в [GameNotifier]:
///   `MatchConfig.leadToWin` завершает партию, как только разница в счёте
///   достигает порога, а без него (по умолчанию) правила ТЗ не меняются.
///   Также фиксирует, что новые поля участвуют в равенстве [MatchConfig]
///   (он служит ключом семейства провайдера).
library;

import 'package:block_duel/game/game_notifier.dart';
import 'package:block_duel/game/match_config.dart';
import 'package:block_duel/storage/prefs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Изолированный контейнер провайдеров с mock-prefs (нужен автосохранению).
Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  return c;
}

/// Делает первый ход игрока 0: первая фигура руки в левый верхний угол.
void _firstMove(ProviderContainer c, MatchConfig config) {
  final vm = c.read(gameProvider(config).notifier);
  final id = c.read(gameProvider(config)).players[0].hand.first.id;
  vm.selectPiece(id);
  vm.placeAt(0, 0);
}

void main() {
  test(
    'leadToWin: отрыв достигнут — партия завершена, победил лидер',
    () async {
      const config = MatchConfig(
        mode: MatchMode.hotseat,
        seed: 12345,
        leadToWin: 1,
      );
      final c = await _container();
      _firstMove(c, config);
      final state = c.read(gameProvider(config));
      expect(state.players[0].score, greaterThan(0));
      expect(state.gameOver, isTrue);
      expect(state.winner, 0);
    },
  );

  test('leadToWin: порог не достигнут — партия продолжается', () async {
    const config = MatchConfig(
      mode: MatchMode.hotseat,
      seed: 12345,
      leadToWin: 500,
    );
    final c = await _container();
    _firstMove(c, config);
    final state = c.read(gameProvider(config));
    expect(state.gameOver, isFalse);
    expect(state.current, 1);
  });

  test('без leadToWin первый ход партию не завершает (правила ТЗ)', () async {
    const config = MatchConfig(mode: MatchMode.hotseat, seed: 12345);
    final c = await _container();
    _firstMove(c, config);
    expect(c.read(gameProvider(config)).gameOver, isFalse);
  });

  test('leadToWin и botThinkDelay участвуют в равенстве MatchConfig', () {
    const base = MatchConfig(mode: MatchMode.botvbot, seed: 1);
    const withLead = MatchConfig(
      mode: MatchMode.botvbot,
      seed: 1,
      leadToWin: 500,
    );
    const withDelay = MatchConfig(
      mode: MatchMode.botvbot,
      seed: 1,
      botThinkDelay: Duration(milliseconds: 500),
    );
    expect(base == withLead, isFalse);
    expect(base == withDelay, isFalse);
    expect(
      withLead ==
          const MatchConfig(mode: MatchMode.botvbot, seed: 1, leadToWin: 500),
      isTrue,
    );
  });
}
