/// challenge_notifier_test.dart — тесты ViewModel очереди зрителей эфира.
///
/// За что отвечает файл:
///   Проверяет обе роли [ChallengeNotifier] на поддельном транспорте: зритель
///   (`queue` → позиция → `matched`, обрыв связи, выход) и ведущий (`host` с
///   ключом, счётчик ожидающих, `next` → `matched`/`none`, отклонённый ключ).
///   Отдельно — белый список хостов для переопределения сервера ссылкой
///   (`?pvp=`, [applyPartyHostOverride]).
library;

import 'package:block_duel/online/challenge_notifier.dart';
import 'package:block_duel/online/online_models.dart';
import 'package:block_duel/online/party_host.dart';
import 'package:block_duel/online/transport.dart';
import 'package:block_duel/online/transport_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_transport.dart';

const _me = OnlineProfile(id: 'viewer-1', nick: 'Alice', avatar: '🦊');
const _host = OnlineProfile(
  id: 'stream-ai-host',
  nick: 'Stream AI',
  avatar: '🤖',
);

/// Контейнер с фабрикой, запоминающей каждый созданный транспорт и его URI.
(ProviderContainer, List<FakeTransport>, List<Uri>) _setup() {
  final transports = <FakeTransport>[];
  final uris = <Uri>[];
  final c = ProviderContainer(
    overrides: [
      transportFactoryProvider.overrideWithValue((uri) {
        uris.add(uri);
        final t = FakeTransport();
        transports.add(t);
        return t;
      }),
    ],
  );
  addTearDown(c.dispose);
  return (c, transports, uris);
}

/// Даёт отработать подпискам на стримы транспорта.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('зритель: queue после open, позиция, затем matched', () async {
    final (c, transports, uris) = _setup();
    c.read(challengeProvider.notifier).join(_me);
    final t = transports.single;
    expect(uris.single.path, '/parties/challenge/main');

    t.emitStatus(TransportStatus.open);
    await _settle();
    expect(t.sent.single, {'type': 'queue', 'profile': _me.toJson()});

    t.emit({'type': 'queued', 'position': 2, 'waitedSec': 7, 'live': true});
    await _settle();
    final queued = c.read(challengeProvider) as ChallengeQueued;
    expect((queued.position, queued.waitedSec, queued.live), (2, 7, true));

    t.emit({
      'type': 'matched',
      'roomId': 'm_1',
      'opponent': _host.toJson(),
      'token': 'tok',
    });
    await _settle();
    final matched = c.read(challengeProvider) as ChallengeMatched;
    expect(
      (matched.roomId, matched.opponent.nick, matched.token),
      ('m_1', 'Stream AI', 'tok'),
    );
  });

  test(
    'зритель: обрыв связи в очереди → ошибка, без переподключения',
    () async {
      final (c, transports, _) = _setup();
      c.read(challengeProvider.notifier).join(_me);
      final t = transports.single;
      t.emitStatus(TransportStatus.open);
      t.emit({'type': 'queued', 'position': 1, 'waitedSec': 0, 'live': false});
      await _settle();
      t.emitStatus(TransportStatus.closed);
      await _settle();
      expect(c.read(challengeProvider), isA<ChallengeError>());
      expect(transports.length, 1);
    },
  );

  test('зритель: leave шлёт cancel, закрывает транспорт, idle', () async {
    final (c, transports, _) = _setup();
    final vm = c.read(challengeProvider.notifier);
    vm.join(_me);
    final t = transports.single;
    t.emitStatus(TransportStatus.open);
    await _settle();
    vm.leave();
    expect(t.sent.last, {'type': 'cancel'});
    expect(t.closed, isTrue);
    expect(c.read(challengeProvider), isA<ChallengeIdle>());
  });

  test('ведущий: host с ключом, waiting, next → none и matched', () async {
    final (c, transports, _) = _setup();
    final vm = c.read(challengeProvider.notifier);
    vm.host(_host, 'key-1');
    final t = transports.single;
    t.emitStatus(TransportStatus.open);
    await _settle();
    expect(t.sent.single, {
      'type': 'host',
      'profile': _host.toJson(),
      'key': 'key-1',
    });

    t.emit({'type': 'waiting', 'count': 3});
    await _settle();
    expect((c.read(challengeProvider) as ChallengeHosting).waiting, 3);

    vm.next();
    expect(t.sent.last, {'type': 'next'});
    t.emit({'type': 'none'});
    await _settle();
    expect(c.read(challengeProvider), isA<ChallengeNone>());

    t.emit({
      'type': 'matched',
      'roomId': 'm_2',
      'opponent': _me.toJson(),
      'token': 'h',
    });
    await _settle();
    expect((c.read(challengeProvider) as ChallengeMatched).roomId, 'm_2');
  });

  test('ведущий: отклонённый ключ → ошибка, обрыв не переподключает', () async {
    final (c, transports, _) = _setup();
    c.read(challengeProvider.notifier).host(_host, 'wrong');
    final t = transports.single;
    t.emitStatus(TransportStatus.open);
    t.emit({'type': 'error', 'reason': 'host key rejected'});
    await _settle();
    expect(
      (c.read(challengeProvider) as ChallengeError).reason,
      'host key rejected',
    );
    t.emitStatus(TransportStatus.closed);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transports.length, 1);
  });

  group('переопределение сервера ссылкой (?pvp=)', () {
    tearDown(() => applyPartyHostOverride(Uri.parse('https://x.test/')));

    test('белый список хостов', () {
      expect(isAllowedPartyHostOverride('abc-def.trycloudflare.com'), isTrue);
      expect(isAllowedPartyHostOverride('pvp.alshfu.com'), isTrue);
      expect(isAllowedPartyHostOverride('localhost:1999'), isTrue);
      expect(isAllowedPartyHostOverride('evil.example.com'), isFalse);
      expect(isAllowedPartyHostOverride('trycloudflare.com.evil.io'), isFalse);
      expect(isAllowedPartyHostOverride('a.trycloudflare.com/path'), isFalse);
      expect(isAllowedPartyHostOverride('user@a.trycloudflare.com'), isFalse);
    });

    test('разрешённый хост меняет адрес сервера на wss и даёт ?pvp=', () {
      final applied = applyPartyHostOverride(
        Uri.parse('https://x.test/app/?pvp=Abc.TryCloudflare.com#/challenge'),
      );
      expect(applied, 'abc.trycloudflare.com');
      expect(
        partyUriChallenge().toString(),
        'wss://abc.trycloudflare.com/parties/challenge/main',
      );
      expect(partyHostQuery, '?pvp=abc.trycloudflare.com');
    });

    test('чужой хост игнорируется — остаётся зашитый при сборке', () {
      final applied = applyPartyHostOverride(
        Uri.parse('https://x.test/?pvp=evil.example.com'),
      );
      expect(applied, isNull);
      expect(partyUriChallenge().host, isNot('evil.example.com'));
      expect(partyHostQuery, '');
    });

    test('localhost идёт без TLS', () {
      applyPartyHostOverride(Uri.parse('http://x.test/?pvp=localhost:1999'));
      expect(
        partyUriRoom('r1').toString(),
        'ws://localhost:1999/parties/room/r1',
      );
    });
  });
}
