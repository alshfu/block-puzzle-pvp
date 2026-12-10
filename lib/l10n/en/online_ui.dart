/// online_ui.dart — английский словарь: онлайн-экраны и эфир «Авто-шоу».
///
/// За что отвечает файл:
///   Часть [enTranslations] со строками `online_menu_screen.dart` (лобби),
///   `leaderboard_screen.dart` (таблица лидеров), `online_overlays.dart`
///   (потеря связи, итог матча, реванш), заглушки соперника из `router.dart`
///   и операторских диалогов `showcase_screen.dart` (эфир/запись клипа).
library;

/// Строки онлайн-экранов и операторских диалогов эфира.
const Map<String, String> enOnlineUi = {
  // --- Лобби ---
  'Рейтинговая дуэль 1 на 1 — соперник подбирается по рейтингу ELO.':
      'Ranked 1v1 duel — opponents are matched by ELO rating.',
  'Найти соперника': 'Find Match',
  'Поиск соперника…': 'Searching for an opponent…',
  'позиция {position} · ждём {sec} с': 'position {position} · waiting {sec}s',
  'Отмена': 'Cancel',
  'Соперник не найден — играем с ботом.':
      'No opponent found — play against a bot instead.',
  'Играть с ботом': 'Play vs Bot',
  'Ошибка: {reason}': 'Error: {reason}',
  'Повторить': 'Retry',

  // --- Таблица лидеров ---
  'Таблица лидеров': 'Leaderboard',
  'Загрузка таблицы…': 'Loading leaderboard…',
  'Пока никто не сыграл онлайн.\nСтань первым в рейтинге!':
      'No one has played online yet.\nBe the first on the leaderboard!',
  'ИГРОК': 'PLAYER',
  'ELO · В/П/Н': 'ELO · W/L/D',
  'Ваше место': 'Your rank',
  'всего игроков: {total}': 'total players: {total}',
  'Место {rank}, {nick}, ELO {elo}': 'Rank {rank}, {nick}, ELO {elo}',
  ', это вы': ', this is you',
  'вы': 'you',
  'Нет соединения с сервером': "Can't reach the server",
  'Проверьте интернет и попробуйте снова.':
      'Check your connection and try again.',
  'Нет соединения — показаны последние данные':
      'Offline — showing the last loaded data',

  // --- Оверлеи онлайн-матча ---
  'Соперник': 'Opponent',
  'Соперник отключился, ждём…': 'Opponent disconnected, waiting…',
  'Соперник отключился, ждём {secs} с…':
      'Opponent disconnected, waiting {secs}s…',
  'Ничья': 'Draw',
  'Победа!': 'Victory!',
  'Поражение': 'Defeat',
  'счёт {a} : {b}': 'score {a} : {b}',
  'рейтинг обновлён': 'rating updated',
  'Соперник хочет реванш': 'Opponent wants a rematch',
  'Ждём…': 'Waiting…',
  'Реванш': 'Rematch',
  'Меню': 'Menu',

  // --- «Авто-шоу»: операторские диалоги эфира ---
  'Релей: ошибка эфира. Проверьте ключ и сервер.':
      'Relay: stream error. Check the key and the server.',
  'Вы в эфире на YouTube!': "You're live on YouTube!",
  'Эфир завершён.': 'Stream ended.',
  'Трансляция доступна только в веб-версии (десктоп-браузер).':
      'Streaming is only available in the web version (desktop browser).',
  'Онлайн-эфир на YouTube': 'YouTube Live Stream',
  'Ключ трансляции из YouTube Studio — «Трансляции» — «Ключ трансляции». '
          'Релей (server/stream-relay.ts + ffmpeg) должен быть развёрнут на '
          'сервере.':
      'Copy the stream key from YouTube Studio: Go live, then Stream key. '
      'The relay (server/stream-relay.ts + ffmpeg) must be running on the '
      'server.',
  'Ключ трансляции': 'Stream key',
  'Адрес релея (WebSocket)': 'Relay address (WebSocket)',
  'Только клип': 'Clip only',
  'В эфир': 'Go live',
  'Укажите ключ трансляции и адрес релея.':
      'Enter the stream key and the relay address.',
  'Подключение… выберите вкладку с Авто-шоу для захвата.':
      'Connecting… choose the Auto Show tab to capture.',
  'Не удалось подключиться к релею или получить захват.':
      "Couldn't connect to the relay or start the capture.",
  'Запись началась — выберите вкладку с Авто-шоу.':
      'Recording started — choose the Auto Show tab.',
  'Доступ к захвату не получен.': 'Screen capture was not allowed.',
  'В меню': 'Main menu',
};
