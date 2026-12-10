/// reconnect_regression_test.dart — регрессии обрыва соединения в онлайне.
///
/// За что отвечает файл:
///   • [WsTransport] шлёт `closed` ровно один раз на транспорт (раньше — из
///     `ready.catchError`, `onError` и `onDone` сразу);
///   • на один обрыв планируется одна попытка reconnect, даже если `closed`
///     пришёл дважды;
///   • попытки ограничены ([maxReconnectAttempts]) и прекращаются на фатальной
///     ошибке сервера — состояние получает `connectionLost`;
///   • ремач по мёртвому сокету сообщает об ошибке, а не «висит»;
///   • лобби показывает ошибку, если подключиться не удалось вовсе.
///
/// Тесты НЕ инициализируют Flutter-binding: транспортному тесту нужен
/// настоящий сокет (binding подменяет HTTP-клиент заглушкой).
library;

import 'dart:io';

import 'package:block_duel/online/lobby_notifier.dart';
import 'package:block_duel/online/online_game_notifier.dart';
import 'package:block_duel/online/online_match_state.dart';
import 'package:block_duel/online/online_models.dart';
import 'package:block_duel/online/transport.dart';
import 'package:block_duel/online/transport_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_transport.dart';
import 'online_samples.dart';

const _me = OnlineProfile(id: 'u-me', nick: 'Я', avatar: '🙂');
const _args = OnlineMatchArgs(roomId: 'm_1', me: _me, token: 'tok');

/// Контейнер, в котором каждый новый транспорт — отдельный [FakeTransport],
/// складываемый в [made].
ProviderContainer _container(List<FakeTransport> made) {
  final c = ProviderContainer(
    overrides: [
      transportFactoryProvider.overrideWithValue((uri) {
        final t = FakeTransport();
        made.add(t);
        return t;
      }),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('WsTransport: отказ соединения → closed ровно один раз', () async {
    // Свободный порт, на котором никто не слушает.
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();

    final transport = WsTransport(Uri.parse('ws://127.0.0.1:$port/x'));
    final statuses = <TransportStatus>[];
    final sub = transport.status.listen(statuses.add);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await sub.cancel();
    await transport.close();

    expect(
      statuses.where((s) => s == TransportStatus.closed).length,
      1,
      reason: 'статусы: $statuses',
    );
    expect(statuses, isNot(contains(TransportStatus.open)));
  });

  test('WsTransport: сервер закрыл сокет → closed ровно один раз', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final ws = await WebSocketTransformer.upgrade(req);
      await ws.close();
    });
    addTearDown(() => server.close(force: true));

    final transport = WsTransport(Uri.parse('ws://127.0.0.1:${server.port}/x'));
    final statuses = <TransportStatus>[];
    final sub = transport.status.listen(statuses.add);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await sub.cancel();
    await transport.close();

    expect(statuses.where((s) => s == TransportStatus.closed).length, 1);
    expect(statuses.last, TransportStatus.closed);
  });

  group('reconnect матча', () {
    test(
      'двойной closed → одна попытка, backoff не удваивается лишний раз',
      () {
        fakeAsync((async) {
          final made = <FakeTransport>[];
          final c = _container(made);
          c.read(onlineGameProvider(_args));
          expect(made, hasLength(1));

          made[0].emitStatus(TransportStatus.closed);
          made[0].emitStatus(TransportStatus.closed);
          async.flushMicrotasks();
          // Первая попытка — через 500–600 мс (база + джиттер до 20%).
          async.elapse(const Duration(milliseconds: 650));
          expect(made, hasLength(2), reason: 'ровно один reconnect');

          // Вторая попытка — через 1000–1200 мс, а не 2000+ (как при двойном
          // инкременте счётчика).
          made[1].emitStatus(TransportStatus.closed);
          made[1].emitStatus(TransportStatus.closed);
          async.flushMicrotasks();
          async.elapse(const Duration(milliseconds: 1250));
          expect(made, hasLength(3));
        });
      },
    );

    test('попытки ограничены → connectionLost и остановка', () {
      fakeAsync((async) {
        final made = <FakeTransport>[];
        final c = _container(made);
        c.read(onlineGameProvider(_args));

        // Сервер недоступен: каждый транспорт сразу закрывается.
        for (int i = 0; i < maxReconnectAttempts + 5; i++) {
          if (i < made.length) made[i].emitStatus(TransportStatus.closed);
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 40));
        }

        expect(made, hasLength(1 + maxReconnectAttempts));
        final s = c.read(onlineGameProvider(_args));
        expect(s.connectionLost, isTrue);
        expect(s.connected, isFalse);
        expect(s.lastError, isNotNull);

        // И дальше — тишина.
        async.elapse(const Duration(minutes: 10));
        expect(made, hasLength(1 + maxReconnectAttempts));
      });
    });

    test('open без joined не сбрасывает счётчик попыток', () {
      fakeAsync((async) {
        final made = <FakeTransport>[];
        final c = _container(made);
        c.read(onlineGameProvider(_args));

        // Цикл «подключились → сервер сразу закрыл» не должен быть вечным.
        for (int i = 0; i < maxReconnectAttempts + 5; i++) {
          if (i < made.length) {
            made[i].emitStatus(TransportStatus.open);
            made[i].emitStatus(TransportStatus.closed);
          }
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 40));
        }
        expect(made, hasLength(1 + maxReconnectAttempts));
        expect(c.read(onlineGameProvider(_args)).connectionLost, isTrue);
      });
    });

    test('успешный joined сбрасывает счётчик и флаг потери связи', () {
      fakeAsync((async) {
        final made = <FakeTransport>[];
        final c = _container(made);
        c.read(onlineGameProvider(_args));

        made[0].emitStatus(TransportStatus.closed);
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 650));
        expect(made, hasLength(2));

        made[1].emitStatus(TransportStatus.open);
        made[1].emit({'type': 'joined', 'you': 0, 'state': sampleStateJson()});
        async.flushMicrotasks();
        var s = c.read(onlineGameProvider(_args));
        expect(s.connected, isTrue);
        expect(s.connectionLost, isFalse);

        // Следующий обрыв снова начинается с короткой задержки.
        made[1].emitStatus(TransportStatus.closed);
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 650));
        expect(made, hasLength(3));
        s = c.read(onlineGameProvider(_args));
        expect(s.connectionLost, isFalse);
      });
    });

    test('фатальная ошибка сервера (invalid token) → без reconnect', () {
      fakeAsync((async) {
        final made = <FakeTransport>[];
        final c = _container(made);
        c.read(onlineGameProvider(_args));

        made[0].emitStatus(TransportStatus.open);
        made[0].emit({'type': 'error', 'reason': 'invalid token'});
        made[0].emitStatus(TransportStatus.closed);
        async.flushMicrotasks();
        async.elapse(const Duration(minutes: 5));

        expect(made, hasLength(1), reason: 'переподключаться бессмысленно');
        final s = c.read(onlineGameProvider(_args));
        expect(s.connectionLost, isTrue);
        expect(s.connected, isFalse);
        expect(s.lastError, 'invalid token');
      });
    });

    test('нефатальная ошибка сервера не останавливает reconnect', () {
      fakeAsync((async) {
        final made = <FakeTransport>[];
        final c = _container(made);
        c.read(onlineGameProvider(_args));

        made[0].emitStatus(TransportStatus.open);
        made[0].emit({'type': 'error', 'reason': 'slot already connected'});
        made[0].emitStatus(TransportStatus.closed);
        async.flushMicrotasks();
        async.elapse(const Duration(milliseconds: 650));

        expect(made, hasLength(2));
        expect(c.read(onlineGameProvider(_args)).connectionLost, isFalse);
      });
    });
  });

  group('ремач', () {
    Map<String, dynamic> over() => sampleStateJson(
      status: 'over',
      result: {
        'winner': 0,
        'scores': [30, 15],
        'reason': 'no_moves',
      },
    );

    test('по мёртвому сокету сообщает об ошибке', () async {
      final made = <FakeTransport>[];
      final c = _container(made);
      c.read(onlineGameProvider(_args));
      made[0].emitStatus(TransportStatus.open);
      made[0].emit({'type': 'joined', 'you': 0, 'state': over()});
      await Future<void>.delayed(Duration.zero);
      made[0].emitStatus(TransportStatus.closed);
      await Future<void>.delayed(Duration.zero);
      final sentBefore = made[0].sent.length;

      c.read(onlineGameProvider(_args).notifier).requestRematch();

      final s = c.read(onlineGameProvider(_args));
      expect(s.rematchYours, isFalse, reason: 'кнопка не должна «ждать»');
      expect(s.connectionLost, isTrue);
      expect(s.lastError, isNotNull);
      expect(made[0].sent.length, sentBefore);
      expect(made, hasLength(1), reason: 'после конца матча reconnect нет');
    });

    test('по живому сокету работает как раньше', () async {
      final made = <FakeTransport>[];
      final c = _container(made);
      c.read(onlineGameProvider(_args));
      made[0].emitStatus(TransportStatus.open);
      made[0].emit({'type': 'joined', 'you': 0, 'state': over()});
      await Future<void>.delayed(Duration.zero);

      c.read(onlineGameProvider(_args).notifier).requestRematch();

      final s = c.read(onlineGameProvider(_args));
      expect(s.rematchYours, isTrue);
      expect(s.connectionLost, isFalse);
      expect(made[0].sent.last['type'], 'rematch_request');
    });
  });

  group('лобби', () {
    test('подключиться не удалось → LobbyError (а не тихий idle)', () async {
      final made = <FakeTransport>[];
      final c = _container(made);
      c.read(lobbyProvider.notifier).queue(_me);
      made[0].emitStatus(TransportStatus.connecting);
      made[0].emitStatus(TransportStatus.closed);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(lobbyProvider), isA<LobbyError>());
    });

    test('обрыв в очереди → LobbyError', () async {
      final made = <FakeTransport>[];
      final c = _container(made);
      c.read(lobbyProvider.notifier).queue(_me);
      made[0].emit({'type': 'queued', 'position': 1, 'waitedSec': 0});
      await Future<void>.delayed(Duration.zero);
      made[0].emitStatus(TransportStatus.closed);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(lobbyProvider), isA<LobbyError>());
    });

    test('закрытие после matched ошибкой не считается', () async {
      final made = <FakeTransport>[];
      final c = _container(made);
      c.read(lobbyProvider.notifier).queue(_me);
      made[0].emit({
        'type': 'matched',
        'roomId': 'm_9',
        'opponent': {'id': 'u-b', 'nick': 'Боб', 'avatar': '🐼'},
      });
      await Future<void>.delayed(Duration.zero);
      made[0].emitStatus(TransportStatus.closed);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(lobbyProvider), isA<LobbyMatched>());
    });
  });
}
