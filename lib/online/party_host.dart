/// party_host.dart — адрес WS-сервера онлайна (единственный источник URL).
///
/// За что отвечает файл:
///   Хранит хост PartyKit-совместимого Node-сервера и строит WS-URL вида
///   `ws://<host>/parties/<party>/<room>` (party ∈ lobby/room/leaderboard).
///   Хост задаётся при сборке через `--dart-define=PARTY_HOST=...` (аналог
///   `VITE_PARTY_HOST` в TS). Без флага: release-сборка идёт на прод-сервер
///   [prodPartyHost] по TLS, debug/profile — на локальный dev-сервер. Раньше
///   дефолт всегда был localhost, и релизная сборка, собранная без флага,
///   молча оставалась без онлайна.
///
/// Соответствие TS: `src/ui/online/client.ts` (PARTY_HOST + URL-сборка).
library;

/// Хост сервера (host:port). Переопределяется `--dart-define=PARTY_HOST=...`.
/// Должен быть `const` — иначе `String.fromEnvironment` не подставит значение.
const String partyHost = String.fromEnvironment(
  'PARTY_HOST',
  defaultValue: _releaseBuild ? prodPartyHost : devPartyHost,
);

/// Прод-сервер матчей (дефолт release-сборок).
const String prodPartyHost = 'pvp.alshfu.com';

/// Локальный dev-сервер (дефолт debug/profile-сборок).
const String devPartyHost = 'localhost:1999';

/// Release-сборка (то же условие, что `kReleaseMode`; здесь без импорта
/// Flutter, чтобы значение было `const`).
const bool _releaseBuild = bool.fromEnvironment('dart.vm.product');

/// Использовать ли TLS (`wss`). Задаётся `--dart-define=PARTY_TLS=true`.
/// Без флага TLS включён только вместе с прод-дефолтом хоста: если хост задан
/// явно, а TLS нет — остаётся `ws` (как раньше).
const bool partyTls = bool.fromEnvironment(
  'PARTY_TLS',
  defaultValue: _releaseBuild && !bool.hasEnvironment('PARTY_HOST'),
);

/// Суффиксы хостов, которые разрешено подставлять через `?pvp=` в адресе
/// страницы. Белый список нужен, чтобы чужая ссылка не увела клиента на
/// произвольный сервер.
const List<String> _overrideHostSuffixes = [
  '.trycloudflare.com',
  '.alshfu.com',
];

/// Адрес сервера, переопределённый на время сессии ссылкой (`?pvp=host`).
/// `null` — используется зашитый при сборке [partyHost] / [partyTls].
String? _hostOverride;

/// Применяет переопределение сервера из адреса страницы [base] (параметр
/// `pvp=<host>` до `#`). Нужен для эфиров: прод-клиент на GitHub Pages
/// подключается к серверу ведущего (временный туннель), пока основной домен
/// недоступен. Хост вне белого списка и не-localhost игнорируется.
/// Возвращает применённый хост либо `null`.
String? applyPartyHostOverride(Uri base) {
  final raw = base.queryParameters['pvp']?.trim().toLowerCase();
  _hostOverride = (raw != null && isAllowedPartyHostOverride(raw)) ? raw : null;
  return _hostOverride;
}

/// Допустим ли [host] как переопределение сервера: только имя хоста (с
/// необязательным портом) из белого списка либо localhost.
bool isAllowedPartyHostOverride(String host) {
  if (!RegExp(r'^[a-z0-9.-]+(:\d{1,5})?$').hasMatch(host)) return false;
  final name = host.split(':').first;
  if (name == 'localhost' || name == '127.0.0.1') return true;
  return _overrideHostSuffixes.any(name.endsWith);
}

/// Действующий хост сервера с учётом переопределения.
String get effectivePartyHost => _hostOverride ?? partyHost;

/// Параметр `pvp=<host>` для ссылок на эту же сессию (пусто, если сервер не
/// переопределён) — чтобы приглашение зрителю вело на тот же сервер.
String get partyHostQuery => _hostOverride == null ? '' : '?pvp=$_hostOverride';

/// Строит WS-URL комнаты [room] в «партии» [party]. Для lobby/leaderboard
/// [room] — литерал `'main'`.
Uri partyUri(String party, String room) {
  final override = _hostOverride;
  if (override != null) {
    // Туннели и домен — только TLS; localhost — без него.
    final local =
        override.startsWith('localhost') || override.startsWith('127.0.0.1');
    return Uri.parse(
      '${local ? 'ws' : 'wss'}://$override/parties/$party/$room',
    );
  }
  final scheme = partyTls ? 'wss' : 'ws';
  return Uri.parse('$scheme://$partyHost/parties/$party/$room');
}

/// URL лобби (матчмейкинг).
Uri partyUriLobby() => partyUri('lobby', 'main');

/// URL игровой комнаты [roomId].
Uri partyUriRoom(String roomId) => partyUri('room', roomId);

/// URL лидерборда.
Uri partyUriLeaderboard() => partyUri('leaderboard', 'main');

/// URL очереди зрителей эфира («сыграй против ИИ»).
Uri partyUriChallenge() => partyUri('challenge', 'main');
