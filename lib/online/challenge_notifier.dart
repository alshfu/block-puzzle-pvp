/// challenge_notifier.dart — ViewModel очереди зрителей эфира (MVVM, ViewModel).
///
/// За что отвечает файл:
///   Клиент «партии» `/parties/challenge/main` (server/challenge.ts) в двух
///   ролях. Зритель: [ChallengeNotifier.join] ставит в очередь, состояние —
///   [ChallengeQueued] с позицией, затем [ChallengeMatched]. Ведущий эфира
///   (Авто-шоу): [ChallengeNotifier.host] регистрирует хоста по ключу,
///   [ChallengeNotifier.next] просит следующего претендента — ответ
///   [ChallengeMatched] либо [ChallengeNone]; [ChallengeHosting] несёт длину
///   очереди для подписи в кадре. Без BuildContext.
///
///   Соединение ведущего живёт весь эфир и само переподключается ([_retry]),
///   чтобы очередь не «отваливалась» при обрыве сети.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'online_auth.dart';
import 'online_models.dart';
import 'party_host.dart';
import 'transport.dart';
import 'transport_provider.dart';

/// Состояние очереди зрителей.
sealed class ChallengeState {
  const ChallengeState();
}

/// Не подключены.
class ChallengeIdle extends ChallengeState {
  const ChallengeIdle();
}

/// Зритель в очереди: позиция, время ожидания и идёт ли сейчас эфир.
class ChallengeQueued extends ChallengeState {
  final int position;
  final int waitedSec;
  final bool live;
  const ChallengeQueued(this.position, this.waitedSec, {required this.live});
}

/// Ведущий зарегистрирован; [waiting] — сколько зрителей ждут.
class ChallengeHosting extends ChallengeState {
  final int waiting;
  const ChallengeHosting(this.waiting);
}

/// Ведущему: очередь пуста, претендента нет.
class ChallengeNone extends ChallengeState {
  const ChallengeNone();
}

/// Матч создан: комната, соперник и токен слота.
class ChallengeMatched extends ChallengeState {
  final String roomId;
  final OnlineProfile opponent;
  final String? token;

  /// Мой профиль, каким его видит сервер (после проверки личности id может
  /// отличаться от локального). `null` у старого сервера.
  final OnlineProfile? me;

  /// Пойдёт ли матч в рейтинг; `null`, если сервер не сообщил.
  final bool? rated;

  const ChallengeMatched(
    this.roomId,
    this.opponent, {
    this.token,
    this.me,
    this.rated,
  });
}

/// Ошибка (нет связи, отклонён ключ ведущего, очередь переполнена).
class ChallengeError extends ChallengeState {
  final String reason;
  const ChallengeError(this.reason);
}

/// Пауза перед переподключением ведущего.
const Duration _hostRetryDelay = Duration(seconds: 5);

/// ViewModel очереди зрителей эфира.
class ChallengeNotifier extends Notifier<ChallengeState> {
  ITransport? _transport;
  Timer? _retry;

  /// Профиль и ключ ведущего (заданы — значит мы хост и переподключаемся).
  OnlineProfile? _hostProfile;
  String? _hostKey;

  @override
  ChallengeState build() {
    ref.onDispose(() {
      _retry?.cancel();
      _transport?.close();
    });
    return const ChallengeIdle();
  }

  /// Зритель: встать в очередь под профилем [me].
  void join(OnlineProfile me) {
    _hostProfile = null;
    _hostKey = null;
    _connect({'type': 'queue', 'profile': me.toJson()});
  }

  /// Ведущий: зарегистрироваться хостом очереди с ключом [key].
  void host(OnlineProfile me, String key) {
    _hostProfile = me;
    _hostKey = key;
    _connect({'type': 'host', 'profile': me.toJson(), 'key': key});
  }

  /// Ведущий: запросить следующего претендента (ответ — matched / none).
  void next() => _transport?.send({'type': 'next'});

  /// Покинуть очередь / снять хоста и вернуться в idle.
  void leave() {
    _retry?.cancel();
    _hostProfile = null;
    _hostKey = null;
    _transport?.send({'type': 'cancel'});
    _transport?.close();
    _transport = null;
    state = const ChallengeIdle();
  }

  /// Открывает соединение и шлёт [hello] первым сообщением.
  void _connect(Map<String, dynamic> hello) {
    _retry?.cancel();
    _transport?.close();
    final transport = ref.read(transportFactoryProvider)(partyUriChallenge());
    _transport = transport;
    transport.incoming.listen((msg) {
      if (identical(_transport, transport)) _onMessage(msg);
    });
    transport.status.listen((s) {
      if (!identical(_transport, transport)) return;
      if (s == TransportStatus.open) {
        unawaited(
          ref.read(onlineAuthSourceProvider)().then((auth) {
            if (!identical(_transport, transport)) return;
            transport.send(withOnlineAuth(hello, auth));
          }),
        );
      } else if (s == TransportStatus.closed) {
        _onClosed();
      }
    });
  }

  /// Обрыв связи: ведущий переподключается сам, зрителю показываем ошибку
  /// (кроме случая, когда матч уже найден — соединение тогда не нужно).
  void _onClosed() {
    final profile = _hostProfile;
    final key = _hostKey;
    if (profile != null && key != null) {
      _retry?.cancel();
      _retry = Timer(_hostRetryDelay, () => host(profile, key));
      return;
    }
    if (state is ChallengeQueued) {
      state = const ChallengeError('connection lost');
    }
  }

  void _onMessage(Map<String, dynamic> msg) {
    switch (msg['type']) {
      case 'queued':
        state = ChallengeQueued(
          (msg['position'] as num?)?.toInt() ?? 0,
          (msg['waitedSec'] as num?)?.toInt() ?? 0,
          live: msg['live'] == true,
        );
      case 'waiting':
        state = ChallengeHosting((msg['count'] as num?)?.toInt() ?? 0);
      case 'none':
        state = const ChallengeNone();
      case 'matched':
        state = ChallengeMatched(
          msg['roomId'] as String,
          OnlineProfile.fromJson(msg['opponent'] as Map<String, dynamic>),
          token: msg['token'] as String?,
          me: _profileOrNull(msg['you']),
          rated: msg['rated'] as bool?,
        );
      case 'error':
        // Отклонённый ключ бессмысленно повторять — снимаем авто-переподключение.
        _hostProfile = null;
        _hostKey = null;
        state = ChallengeError(msg['reason'] as String? ?? 'error');
    }
  }
}

/// Провайдер ViewModel очереди зрителей.
final challengeProvider = NotifierProvider<ChallengeNotifier, ChallengeState>(
  ChallengeNotifier.new,
);

/// Разбирает необязательный профиль из сообщения сервера.
OnlineProfile? _profileOrNull(Object? raw) {
  if (raw is! Map<String, dynamic>) return null;
  try {
    return OnlineProfile.fromJson(raw);
  } catch (_) {
    return null;
  }
}
