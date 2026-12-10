/// online_auth.dart — подтверждение личности игрока для сервера матчей.
///
/// За что отвечает файл:
///   Сервер матчей умеет проверять, что игрок — тот, за кого себя выдаёт
///   (режим `AUTH_MODE` на сервере). Для этого клиент прикладывает к заявке
///   в очередь необязательное поле `auth` с билетом Steam или токеном
///   Firebase. Здесь — единственное место, где решается, чем подтверждать.
///
/// Ключевые объявления:
///   [OnlineAuth]               — провайдер (`steam` / `firebase`) и токен.
///   [OnlineAuthSource]         — функция, выдающая подтверждение или `null`.
///   [onlineAuthSourceProvider] — источник по умолчанию: в Steam-сборке —
///                                билет Steam, иначе токен вошедшего
///                                пользователя Firebase, иначе `null` (гость).
///   [withOnlineAuth]           — добавляет поле `auth` в сообщение.
///
/// Получение подтверждения не должно мешать игре: любая ошибка или задержка
/// дольше [onlineAuthTimeout] приводит к отправке заявки без `auth` — сервер
/// сам решит, пускать ли гостя.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../steam/steam_service.dart';
import '../util/log.dart';

/// Сколько ждём подтверждение личности, прежде чем идти без него.
const Duration onlineAuthTimeout = Duration(seconds: 6);

/// Подтверждение личности для сервера матчей.
class OnlineAuth {
  /// `steam` или `firebase` — как их понимает сервер.
  final String provider;

  /// Билет сессии Steam (hex) либо ID-токен Firebase.
  final String token;

  /// Создаёт подтверждение.
  const OnlineAuth(this.provider, this.token);

  /// Вид для протокола.
  Map<String, dynamic> toJson() => {'provider': provider, 'token': token};
}

/// Выдаёт подтверждение личности или `null`, если подтверждать нечем.
typedef OnlineAuthSource = Future<OnlineAuth?> Function();

/// Источник подтверждения по умолчанию (Steam → Firebase → гость).
final onlineAuthSourceProvider = Provider<OnlineAuthSource>((ref) {
  return () async {
    try {
      final steam = ref.read(steamServiceProvider);
      if (steam.available) {
        final ticket = await steam.webApiTicket().timeout(onlineAuthTimeout);
        if (ticket != null && ticket.isNotEmpty) {
          return OnlineAuth('steam', ticket);
        }
      }
      final token = await ref
          .read(authControllerProvider.notifier)
          .idToken()
          .timeout(onlineAuthTimeout);
      if (token != null && token.isNotEmpty) {
        return OnlineAuth('firebase', token);
      }
    } catch (e, st) {
      logSwallowed('online.auth', e, st);
    }
    return null;
  };
});

/// Возвращает копию [message] с полем `auth`, если [auth] не `null`.
Map<String, dynamic> withOnlineAuth(
  Map<String, dynamic> message,
  OnlineAuth? auth,
) => auth == null ? message : {...message, 'auth': auth.toJson()};
