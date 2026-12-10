/// online_auth_test.dart — подтверждение личности в заявках на матч.
///
/// Проверяет, что лобби прикладывает поле `auth`, когда источник его выдал,
/// обходится без него у гостя и читает новые необязательные поля `matched`.
library;

import 'dart:async';

import 'package:block_duel/online/lobby_notifier.dart';
import 'package:block_duel/online/online_auth.dart';
import 'package:block_duel/online/online_models.dart';
import 'package:block_duel/online/transport.dart';
import 'package:block_duel/online/transport_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeTransport implements ITransport {
  final _incoming = StreamController<Map<String, dynamic>>.broadcast();
  final _status = StreamController<TransportStatus>.broadcast();
  final sent = <Map<String, dynamic>>[];

  @override
  Stream<Map<String, dynamic>> get incoming => _incoming.stream;
  @override
  Stream<TransportStatus> get status => _status.stream;
  @override
  void send(Map<String, dynamic> message) => sent.add(message);
  @override
  Future<void> close() async {}

  void open() => _status.add(TransportStatus.open);
  void receive(Map<String, dynamic> m) => _incoming.add(m);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _me = OnlineProfile(id: 'local-1', nick: 'Я', avatar: 'cat');

Future<void> _flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('withOnlineAuth добавляет поле только при наличии подтверждения', () {
    expect(withOnlineAuth({'type': 'queue'}, null), {'type': 'queue'});
    expect(withOnlineAuth({'type': 'queue'}, const OnlineAuth('steam', 'ab')), {
      'type': 'queue',
      'auth': {'provider': 'steam', 'token': 'ab'},
    });
  });

  test(
    'лобби: заявка уходит с auth, matched отдаёт серверный профиль',
    () async {
      final t = _FakeTransport();
      final c = ProviderContainer(
        overrides: [
          transportFactoryProvider.overrideWithValue((_) => t),
          onlineAuthSourceProvider.overrideWithValue(
            () async => const OnlineAuth('steam', 'deadbeef'),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.read(lobbyProvider.notifier).queue(_me);
      t.open();
      await _flush();
      expect(t.sent.single['auth'], {'provider': 'steam', 'token': 'deadbeef'});

      t.receive({
        'type': 'matched',
        'roomId': 'r1',
        'token': 'tok',
        'opponent': {'id': 'x', 'nick': 'Он', 'avatar': 'fox'},
        'you': {'id': 'steam:42', 'nick': 'Я', 'avatar': 'cat'},
        'rated': true,
      });
      await _flush();
      final s = c.read(lobbyProvider) as LobbyMatched;
      expect(s.me?.id, 'steam:42');
      expect(s.rated, isTrue);
    },
  );

  test('лобби: гость уходит без auth, старый сервер без you/rated', () async {
    final t = _FakeTransport();
    final c = ProviderContainer(
      overrides: [
        transportFactoryProvider.overrideWithValue((_) => t),
        onlineAuthSourceProvider.overrideWithValue(() async => null),
      ],
    );
    addTearDown(c.dispose);
    c.read(lobbyProvider.notifier).queue(_me);
    t.open();
    await _flush();
    expect(t.sent.single.containsKey('auth'), isFalse);
    t.receive({
      'type': 'matched',
      'roomId': 'r1',
      'opponent': {'id': 'x', 'nick': 'Он', 'avatar': 'fox'},
    });
    await _flush();
    final s = c.read(lobbyProvider) as LobbyMatched;
    expect(s.me, isNull);
    expect(s.rated, isNull);
  });

  test('источник по умолчанию без Steam и Firebase — гость', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(await c.read(onlineAuthSourceProvider)(), isNull);
  });
}
