/// steam_service_ffi.dart — сервис Steam на пакете `steamworks` (FFI).
///
/// За что отвечает файл:
///   Реализация [SteamService] поверх Steamworks SDK. Подключается только в
///   Steam-сборке (`--dart-define=STEAM=true`) и только на Windows: пакет
///   `steamworks` из-за ограничения Dart FFI (упаковка структур) рассчитан на
///   Windows. На Steam Deck игра идёт той же Windows-сборкой через Proton.
///
///   Рядом с исполняемым файлом должна лежать `steam_api64.dll` из
///   Steamworks SDK (её кладёт сборочный скрипт, в репозитории её нет).
///   Если библиотека не найдена или клиент Steam не запущен, сервис
///   превращается в заглушку — игра запускается без Steam-функций.
///
/// Ключевые элементы:
///   [createSteamService]  — фабрика (выбирается условным импортом).
///   [FfiSteamService]     — реализация; колбэки Steam прокачиваются таймером
///                           раз в [_pumpInterval].
///
/// ВНИМАНИЕ: код написан по документации пакета и SDK и НЕ проверен на живом
/// клиенте Steam — нужен AppID и библиотека из SDK. Первая проверка — после
/// регистрации в Steamworks (см. STEAM_STRATEGY.md).
library;

import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:steamworks/steamworks.dart';

import '../platform/build_flags.dart';
import '../util/log.dart';
import 'steam_service.dart';

/// Как часто обрабатывать колбэки Steam.
const Duration _pumpInterval = Duration(milliseconds: 100);

/// Сколько ждать билет Web API.
const Duration _ticketTimeout = Duration(seconds: 10);

/// Идентификатор получателя билета: должен совпадать с тем, что проверяет
/// сервер (`identity` в `AuthenticateUserTicket`).
const String _ticketIdentity = 'blockduel-pvp';

/// Создаёт сервис Steam: реальный — только в Steam-сборке на Windows и при
/// успешном подключении к клиенту; иначе заглушка.
SteamService createSteamService() {
  if (!steamBuild || kIsWeb) return const NoopSteamService();
  if (defaultTargetPlatform != TargetPlatform.windows) {
    return const NoopSteamService();
  }
  try {
    SteamClient.init(appId: steamAppId == 0 ? null : steamAppId);
    return FfiSteamService._(SteamClient.instance);
  } catch (e, st) {
    // Нет steam_api64.dll, не запущен клиент Steam либо Steam просит
    // перезапуск через себя — работаем без Steam.
    logSwallowed('steam.init', e, st);
    return const NoopSteamService();
  }
}

/// Сервис Steam поверх `steamworks`.
class FfiSteamService extends SteamService {
  final SteamClient _client;
  Timer? _pump;

  FfiSteamService._(this._client) {
    _pump = Timer.periodic(_pumpInterval, (_) => _client.runFrame());
  }

  @override
  bool get available => true;

  @override
  String? get steamId {
    try {
      return _client.steamUser.getSteamId().toString();
    } catch (e, st) {
      logSwallowed('steam.id', e, st);
      return null;
    }
  }

  @override
  String? get personaName {
    try {
      return _client.steamFriends.getPersonaName().toDartString();
    } catch (e, st) {
      logSwallowed('steam.name', e, st);
      return null;
    }
  }

  @override
  Future<String?> webApiTicket() {
    final done = Completer<String?>();
    Callback<GetTicketForWebApiResponse>? callback;

    void finish(String? value) {
      final cb = callback;
      if (cb != null) _client.unregisterCallback(callback: cb);
      callback = null;
      if (!done.isCompleted) done.complete(value);
    }

    try {
      callback = _client.registerCallback<GetTicketForWebApiResponse>(
        cb: (data) {
          if (data.result != EResult.eResultOK) {
            finish(null);
            return;
          }
          final length = data.ticket;
          final bytes = data.ticketAsArray;
          final hex = StringBuffer();
          for (var i = 0; i < length; i++) {
            hex.write(bytes[i].toRadixString(16).padLeft(2, '0'));
          }
          finish(hex.toString());
        },
      );
      final identity = _ticketIdentity.toNativeUtf8();
      try {
        _client.steamUser.getAuthTicketForWebApi(identity);
      } finally {
        calloc.free(identity);
      }
    } catch (e, st) {
      logSwallowed('steam.ticket', e, st);
      finish(null);
    }
    return done.future.timeout(
      _ticketTimeout,
      onTimeout: () {
        finish(null);
        return null;
      },
    );
  }

  @override
  void unlockAchievement(String apiName) {
    final name = apiName.toNativeUtf8();
    try {
      if (_client.steamUserStats.setAchievement(name)) {
        _client.steamUserStats.storeStats();
      }
    } catch (e, st) {
      logSwallowed('steam.achievement', e, st);
    } finally {
      calloc.free(name);
    }
  }

  @override
  bool ownsDlc(int dlcAppId) {
    try {
      return _client.steamApps.isDlcInstalled(dlcAppId);
    } catch (e, st) {
      logSwallowed('steam.dlc', e, st);
      return false;
    }
  }

  @override
  void setRichPresence(String key, String value) {
    final k = key.toNativeUtf8();
    final v = value.toNativeUtf8();
    try {
      _client.steamFriends.setRichPresence(k, v);
    } catch (e, st) {
      logSwallowed('steam.presence', e, st);
    } finally {
      calloc.free(k);
      calloc.free(v);
    }
  }

  @override
  void dispose() {
    _pump?.cancel();
    _pump = null;
  }
}
