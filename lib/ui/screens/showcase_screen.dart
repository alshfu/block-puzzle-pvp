/// showcase_screen.dart — режим «Авто-шоу» (View): пилот авто-играет vs бот.
///
/// За что отвечает файл:
///   Самоиграющаяся витрина для YouTube Shorts: ИИ против ИИ (botvbot) в
///   вертикальном формате 9:16 с «эфирной» шапкой, авто-перезапуском партий и
///   кнопкой «В эфир». Партию ведёт существующий `GameNotifier` (botvbot сам
///   ходит за обоих); по окончании — пауза и новая партия с новым seed.
///   Кнопка «В эфир» запускает браузерный захват/запись клипа ([Broadcaster]);
///   эфир на YouTube идёт через релей (`npm run stream:relay`).
///
///   Зрительские надстройки (только здесь, правила ядра не меняются):
///   цель партии — отрыв в [_showcaseLeadToWin] очков (досрочная победа,
///   считает ViewModel по `MatchConfig.leadToWin`), ровный темп — один ход в
///   [_showcaseMoveDelay], и ряд «на подходе» ([_UpcomingRow]) с руками обоих
///   ИИ и следующей фигурой из мешка. Там же — маскоты «котики против
///   альпак» ([_Mascot]): после каждого хода их эмоции пересчитывает
///   `reactToMove` (lib/showcase/emotions.dart). В яркие моменты маскот
///   выходит «крупным планом» на всё поле ([_SpotlightOverlay]). [_GoalBar] показывает прогресс отрыва.
///
/// Соответствие ROADMAP: дополнительный showcase-режим (вне § 1–11; промо).
library;

import 'dart:async';

import 'package:block_duel/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../game/game_notifier.dart';
import '../../game/game_state.dart';
import '../../game/match_config.dart';
import '../../l10n/tr.dart';
import '../../online/challenge_notifier.dart';
import '../../online/online_models.dart';
import '../../showcase/broadcast.dart';
import '../../showcase/emotions.dart';
import '../decor/theme_backdrop.dart';
import '../design_tokens.dart';
import '../widgets/board_view.dart';
import '../widgets/mini_piece.dart';
import '../widgets/scoreboard.dart';

/// Экран режима «Авто-шоу».
class ShowcaseScreen extends ConsumerStatefulWidget {
  /// Ключ ведущего эфира (`/showcase?host=<ключ>`, равен `CHALLENGE_HOST_KEY`
  /// сервера). Задан — между партиями ИИ экран принимает зрителей из очереди
  /// `/challenge`: следующий претендент играет против ИИ в обычном
  /// онлайн-матче на автопилоте, затем показ возвращается сюда.
  final String? hostKey;

  /// Отрыв по очкам для досрочной победы (`/showcase?lead=<число>`); `null` —
  /// стандартные [_showcaseLeadToWin].
  final int? leadToWin;

  /// Создаёт экран.
  const ShowcaseScreen({super.key, this.hostKey, this.leadToWin});

  @override
  ConsumerState<ShowcaseScreen> createState() => _ShowcaseScreenState();
}

/// Адрес сервер-релея по умолчанию — локальная машина (`npm run stream:relay`).
/// Можно переопределить при сборке через --dart-define=STREAM_RELAY=... и
/// отредактировать в диалоге эфира (например `wss://host/stream` для удалённого).
/// Браузер из https-страницы к `ws://localhost` подключаться разрешено
/// (localhost — доверенный origin).
const String _defaultRelayUrl = String.fromEnvironment(
  'STREAM_RELAY',
  defaultValue: 'ws://localhost:2000',
);

/// Отрыв по очкам, дающий досрочную победу в Авто-шоу.
const int _showcaseLeadToWin = 500;

/// Подписи игроков в кадре. Кадр Авто-шоу англоязычный: это контент для
/// международной аудитории (эфиры, Shorts); диалоги оператора — на русском.
const List<String> _showcaseNames = ['Cats', 'Alpacas'];

/// Адрес игры в подписи под доской (призыв для зрителя).
const String _showcasePlayUrl = 'alshfu.github.io/block-puzzle-pvp';

/// Профиль ИИ ведущего в матчах против зрителей.
const OnlineProfile _showcaseHostProfile = OnlineProfile(
  id: 'stream-ai-host',
  nick: 'Stream AI',
  avatar: '🤖',
);

/// Пауза между ходами ИИ в Авто-шоу (ровный темп для зрителя).
const Duration _showcaseMoveDelay = Duration(milliseconds: 500);

class _ShowcaseScreenState extends ConsumerState<ShowcaseScreen> {
  final Broadcaster _broadcaster = Broadcaster();
  final TextEditingController _keyCtrl = TextEditingController();
  final TextEditingController _relayCtrl = TextEditingController(
    text: _defaultRelayUrl,
  );
  late int _seed;
  late MatchConfig _config;
  Timer? _restart;
  bool _recording = false;
  bool _streaming = false;

  /// Эмоции маскотов (котик — игрок 0, альпака — игрок 1).
  MascotMoods _moods = MascotMoods.initial;

  /// Сколько зрителей ждут в очереди (режим ведущего; для подписи в кадре).
  int _waiting = 0;

  /// Действующий порог отрыва для победы.
  int get _lead => widget.leadToWin ?? _showcaseLeadToWin;

  /// Маршрут этого же экрана с его параметрами (возврат после матча зрителя).
  String get _selfRoute => Uri(
    path: '/showcase',
    queryParameters: {
      'host': widget.hostKey!,
      if (widget.leadToWin != null) 'lead': '${widget.leadToWin}',
    },
  ).toString();

  /// Включён ли режим ведущего эфира.
  bool get _hosting => (widget.hostKey ?? '').isNotEmpty;

  @override
  void initState() {
    super.initState();
    _seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
    _config = _makeConfig(_seed);
    if (_hosting) {
      // После первого кадра: нотифайер нельзя менять во время построения.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref
            .read(challengeProvider.notifier)
            .host(_showcaseHostProfile, widget.hostKey!);
      });
    }
    _broadcaster.onStatus = (status) {
      if (!mounted) return;
      if (status.contains('"type":"error"') || status.contains('error')) {
        setState(() => _streaming = false);
        _snack(tr('Релей: ошибка эфира. Проверьте ключ и сервер.'));
      } else if (status.contains('live')) {
        _snack(tr('Вы в эфире на YouTube!'));
      } else if (status.contains('ended')) {
        setState(() => _streaming = false);
      }
    };
  }

  MatchConfig _makeConfig(int seed) => MatchConfig(
    mode: MatchMode.botvbot,
    seed: seed,
    botLevel: BotLevel.hard,
    leadToWin: _lead,
    botThinkDelay: _showcaseMoveDelay,
  );

  @override
  void dispose() {
    _restart?.cancel();
    _broadcaster.dispose();
    _keyCtrl.dispose();
    _relayCtrl.dispose();
    super.dispose();
  }

  /// Планирует новую партию (новый seed) после паузы на показ результата.
  void _scheduleRestart() {
    if (_restart != null) return;
    // Режим ведущего: партия кончилась — зовём следующего зрителя. Если он
    // есть, придёт `matched` и [_onChallenge] уведёт показ в его матч раньше,
    // чем сработает перезапуск.
    if (_hosting) ref.read(challengeProvider.notifier).next();
    _restart = Timer(const Duration(seconds: 4), () {
      final old = _config;
      setState(() {
        _seed = DateTime.now().millisecondsSinceEpoch & 0x7fffffff;
        _config = _makeConfig(_seed);
        _restart = null;
        _moods = MascotMoods.initial;
      });
      ref.invalidate(gameProvider(old));
    });
  }

  /// Пересчитывает эмоции маскотов после хода (или конца партии без хода —
  /// тупик). Логика выбора — в [reactToMove]; здесь только сбор события.
  void _updateMoods(GameState? prev, GameState next) {
    if (prev == null) return;
    final moved = next.moveSeq > prev.moveSeq;
    final justOver = next.gameOver && !prev.gameOver;
    if (!moved && !justOver) return;
    final mover = prev.current;
    setState(() {
      _moods = reactToMove(
        _moods,
        MoveEvent(
          mover: mover,
          clears: moved ? next.lastClearCount : 0,
          perfect: moved && next.lastPerfect,
          combo: next.players[mover].combo,
          scores: [next.players[0].score, next.players[1].score],
          leadToWin: _lead,
          gameOver: next.gameOver,
          winner: next.winner,
        ),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Прогреваем кадры эмоций, чтобы первая смена не мигала пустотой.
    for (final player in [0, 1]) {
      for (final emotion in Emotion.values) {
        precacheImage(AssetImage(emotionAsset(player, emotion)), context);
      }
    }
  }

  /// Реакция на очередь зрителей (режим ведущего): счётчик ожидающих и уход
  /// в матч против претендента.
  void _onChallenge(ChallengeState? prev, ChallengeState next) {
    if (!_hosting || !mounted) return;
    switch (next) {
      case ChallengeHosting(:final waiting):
        setState(() => _waiting = waiting);
      case ChallengeNone():
        setState(() => _waiting = 0);
      case ChallengeMatched(
        :final roomId,
        :final opponent,
        :final token,
        :final me,
      ):
        _restart?.cancel();
        context.go(
          '/online/game/$roomId',
          extra: OnlineGameArgs(
            opponent: opponent,
            me: me ?? _showcaseHostProfile,
            token: token,
            autoPilot: true,
            returnTo: _selfRoute,
          ),
        );
      case ChallengeIdle() || ChallengeQueued() || ChallengeError():
        break;
    }
  }

  /// Кнопка «В эфир»: останавливает активный эфир/запись или открывает диалог.
  Future<void> _toggleBroadcast() async {
    if (_streaming || _recording) {
      _broadcaster.stop();
      setState(() {
        _streaming = false;
        _recording = false;
      });
      _snack(tr('Эфир завершён.'));
      return;
    }
    if (!_broadcaster.supported) {
      _snack(tr('Трансляция доступна только в веб-версии (десктоп-браузер).'));
      return;
    }
    _showLiveDialog();
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
  }

  /// Диалог выхода в эфир: ключ трансляции + адрес релея + варианты.
  void _showLiveDialog() {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: tokens.panel,
        title: Text(
          tr('Онлайн-эфир на YouTube'),
          style: TextStyle(color: tokens.ink),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'Ключ трансляции из YouTube Studio — «Трансляции» — «Ключ '
                  'трансляции». Релей (server/stream-relay.ts + ffmpeg) должен '
                  'быть развёрнут на сервере.',
                ),
                style: TextStyle(
                  color: tokens.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _keyCtrl,
                style: TextStyle(color: tokens.ink),
                decoration: InputDecoration(
                  labelText: tr('Ключ трансляции'),
                  labelStyle: TextStyle(color: tokens.muted),
                  hintText: 'xxxx-xxxx-xxxx-xxxx',
                  hintStyle: TextStyle(color: tokens.muted),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _relayCtrl,
                style: TextStyle(color: tokens.ink),
                decoration: InputDecoration(
                  labelText: tr('Адрес релея (WebSocket)'),
                  labelStyle: TextStyle(color: tokens.muted),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              context.pop();
              _startRecording();
            },
            child: Text(
              tr('Только клип'),
              style: TextStyle(color: tokens.muted),
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: tokens.p0),
            onPressed: () {
              context.pop();
              _startStreaming();
            },
            child: Text(tr('В эфир')),
          ),
        ],
      ),
    );
  }

  /// Запускает онлайн-эфир через релей.
  Future<void> _startStreaming() async {
    final key = _keyCtrl.text.trim();
    final relay = _relayCtrl.text.trim();
    if (key.isEmpty || relay.isEmpty) {
      _snack(tr('Укажите ключ трансляции и адрес релея.'));
      return;
    }
    final ok = await _broadcaster.startStreaming(relay, key);
    if (!mounted) return;
    setState(() => _streaming = ok);
    _snack(
      ok
          ? tr('Подключение… выберите вкладку с Авто-шоу для захвата.')
          : tr('Не удалось подключиться к релею или получить захват.'),
    );
  }

  /// Запускает локальную запись клипа.
  Future<void> _startRecording() async {
    final ok = await _broadcaster.startRecording();
    if (!mounted) return;
    setState(() => _recording = ok);
    _snack(
      ok
          ? tr('Запись началась — выберите вкладку с Авто-шоу.')
          : tr('Доступ к захвату не получен.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<BlockDuelTheme>()!;
    final state = ref.watch(gameProvider(_config));
    // На низких окнах (кадр 9:16 получается крошечным) оставляем только табло
    // и доску: цель и ряд «на подходе» туда не помещаются.
    final roomy = MediaQuery.sizeOf(context).height >= 560;

    if (_hosting) ref.listen(challengeProvider, _onChallenge);

    // Авто-перезапуск партии по окончании.
    ref.listen(gameProvider(_config), (prev, next) {
      _updateMoods(prev, next);
      if (next.gameOver && (prev == null || !prev.gameOver)) {
        _scheduleRestart();
      }
    });

    return Scaffold(
      backgroundColor: tokens.bg,
      body: Stack(
        children: [
          const ThemeBackdrop(),
          SafeArea(
            child: Center(
              // Вертикальный кадр 9:16 (формат Shorts).
              child: AspectRatio(
                aspectRatio: 9 / 16,
                child: Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        tokens.panel,
                        Color.lerp(tokens.panel, tokens.bg, 0.6)!,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(tokens.cardRadius),
                    border: Border.all(color: tokens.line),
                  ),
                  child: Column(
                    children: [
                      _LiveHeader(
                        tokens: tokens,
                        streaming: _streaming,
                        recording: _recording,
                      ),
                      const SizedBox(height: 10),
                      Scoreboard(
                        state: state,
                        theme: tokens,
                        solo: false,
                        names: _showcaseNames,
                        turnLabel: 'turn',
                      ),
                      if (roomy) ...[
                        const SizedBox(height: 8),
                        _GoalBar(state: state, tokens: tokens, lead: _lead),
                        const SizedBox(height: 8),
                        _UpcomingRow(
                          state: state,
                          tokens: tokens,
                          moods: _moods,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Expanded(
                        child: Center(
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              BoardView(
                                state: state,
                                theme: tokens,
                                onPlace: (_, _) {},
                                showGhost: false,
                              ),
                              // Крупный план маскота поверх доски.
                              if (_moods.spotlight case final spot?)
                                Positioned.fill(
                                  child: _SpotlightOverlay(
                                    key: ValueKey(spot.id),
                                    spotlight: spot,
                                    color: tokens.playerColor(spot.player),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        state.gameOver
                            ? (state.winner == null
                                  ? 'Draw — next game…'
                                  : '${_showcaseNames[state.winner!]} wins — next game…')
                            : (_hosting
                                  ? 'Play the AI live — link in description'
                                        ' · $_waiting in queue'
                                  : 'Play free: $_showcasePlayUrl'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: tokens.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      // Место под кнопку «В эфир», чтобы подпись не пряталась.
                      if (roomy) const SizedBox(height: 52),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Верхняя панель: назад.
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                onPressed: () => context.go('/'),
                tooltip: tr('В меню'),
                icon: Icon(Icons.arrow_back, color: tokens.ink),
              ),
            ),
          ),
          // Кнопка «В эфир».
          SafeArea(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: FilledButton.icon(
                  onPressed: _toggleBroadcast,
                  style: FilledButton.styleFrom(
                    backgroundColor: (_streaming || _recording)
                        ? tokens.bad
                        : tokens.p0,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 22,
                      vertical: 13,
                    ),
                  ),
                  icon: Icon(
                    (_streaming || _recording)
                        ? Icons.stop_rounded
                        : Icons.videocam_rounded,
                  ),
                  label: Text(
                    _streaming
                        ? 'Stop · end stream'
                        : (_recording ? 'Stop · save' : 'Go live'),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Эфирная» шапка: пульсирующий индикатор LIVE/REC + название.
class _LiveHeader extends StatefulWidget {
  final BlockDuelTheme tokens;

  /// Идёт прямой эфир (подпись «LIVE»).
  final bool streaming;

  /// Идёт запись клипа (подпись «REC»).
  final bool recording;

  const _LiveHeader({
    required this.tokens,
    required this.streaming,
    required this.recording,
  });

  @override
  State<_LiveHeader> createState() => _LiveHeaderState();
}

class _LiveHeaderState extends State<_LiveHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    // «LIVE» — только при реальном эфире, «REC» — при записи клипа; в покое
    // слоган шоу приглушённым цветом без пульсации.
    final active = widget.streaming || widget.recording;
    final label = widget.streaming
        ? 'LIVE'
        : (widget.recording ? 'REC' : 'CUTENESS vs MAYHEM');
    final color = active ? t.bad : t.muted;
    // Кадр 9:16 на низком окне бывает уже шапки — ужимаем, а не переполняем.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FadeTransition(
            opacity: active ? _pulse : const AlwaysStoppedAnimation(1),
            child: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [
                  if (active)
                    BoxShadow(
                      color: t.bad.withValues(alpha: 0.7),
                      blurRadius: 8,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(width: 10),
          Icon(Icons.square_rounded, size: 16, color: t.p0),
          const SizedBox(width: 5),
          Text(
            'BlockDuel',
            style: TextStyle(
              color: t.ink,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              fontFamily: t.fontDisplay,
            ),
          ),
        ],
      ),
    );
  }
}

/// Цель партии: полоса прогресса отрыва лидера до [_showcaseLeadToWin] очков.
class _GoalBar extends StatelessWidget {
  final GameState state;
  final BlockDuelTheme tokens;

  /// Порог отрыва для победы.
  final int lead;

  const _GoalBar({
    required this.state,
    required this.tokens,
    required this.lead,
  });

  @override
  Widget build(BuildContext context) {
    final diff = state.players[0].score - state.players[1].score;
    final gap = diff.abs();
    final leaderColor = diff == 0
        ? tokens.muted
        : tokens.playerColor(diff > 0 ? 0 : 1);
    final status = diff == 0 ? 'tied' : 'lead $gap';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.track_changes, size: 15, color: tokens.ink),
              const SizedBox(width: 5),
              Text(
                'Goal: lead by $lead pts to win · $status',
                maxLines: 1,
                style: TextStyle(
                  color: tokens.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (gap / lead).clamp(0.0, 1.0),
            minHeight: 6,
            backgroundColor: tokens.line,
            valueColor: AlwaysStoppedAnimation(leaderColor),
          ),
        ),
      ],
    );
  }
}

/// Ряд «на подходе»: рука каждого ИИ и следующая фигура из его мешка.
class _UpcomingRow extends StatelessWidget {
  final GameState state;
  final BlockDuelTheme tokens;

  /// Эмоции маскотов (кадр рядом с рукой каждого игрока).
  final MascotMoods moods;

  const _UpcomingRow({
    required this.state,
    required this.tokens,
    required this.moods,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (int player = 0; player < 2; player++) ...[
          if (player == 1) const SizedBox(width: 8),
          Expanded(child: _panel(player)),
        ],
      ],
    );
  }

  /// Панель одного игрока: рука, стрелка, приглушённая следующая фигура.
  Widget _panel(int player) {
    final hand = state.players[player].hand;
    final next = state.nextPieces.length > player
        ? state.nextPieces[player]
        : null;
    final active = !state.gameOver && state.current == player;
    final pieces = Expanded(child: _pieces(player, hand, next));
    final mascot = _Mascot(
      asset: emotionAsset(player, moods.emotions[player]),
      borderColor: active ? tokens.playerColor(player) : tokens.line,
    );
    return Container(
      height: _mascotSize + 12,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: tokens.bg.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? tokens.playerColor(player) : tokens.line,
        ),
      ),
      // Маскоты смотрят друг на друга через центр кадра: котик слева,
      // альпака справа, руки фигур — между ними.
      child: Row(children: player == 0 ? [mascot, pieces] : [pieces, mascot]),
    );
  }

  /// Рука игрока и приглушённая следующая фигура (ужимаются под ширину).
  Widget _pieces(int player, List<PieceInstance> hand, PieceType? next) {
    // Две строки вместо одной: рядом с маскотом мало ширины, а фигуры
    // должны читаться в эфире. FittedBox ужимает блок целиком на узких окнах.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final piece in hand)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: MiniPiece(
                      cells: piece.cells,
                      owner: player,
                      cellSize: 10,
                    ),
                  ),
              ],
            ),
            if (next != null) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'next ',
                    style: TextStyle(
                      color: tokens.muted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Opacity(
                    opacity: 0.55,
                    child: MiniPiece(
                      cells: baseShapes[next]!,
                      owner: player,
                      cellSize: 7,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Сторона кадра маскота в ряду «на подходе».
const double _mascotSize = 78;

/// Кадр эмоции маскота: скруглённая «наклейка» с плавной сменой кадра.
class _Mascot extends StatelessWidget {
  /// Путь к кадру эмоции.
  final String asset;

  /// Цвет рамки (цвет игрока на его ходу).
  final Color borderColor;

  const _Mascot({required this.asset, required this.borderColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _mascotSize,
      height: _mascotSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        transitionBuilder: (child, animation) => ScaleTransition(
          scale: Tween<double>(begin: 0.8, end: 1).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
        child: Image.asset(
          asset,
          key: ValueKey(asset),
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      ),
    );
  }
}

/// Сколько длится крупный план (появление → показ → затухание).
const Duration _spotlightDuration = Duration(milliseconds: 1500);

/// Крупный план маскота на всё поле: «наклейка» выпрыгивает поверх доски,
/// держится мгновение и гаснет (финальный — остаётся до новой партии).
/// Доска под ним слегка затемняется. Новый показ — новый `key` (id плана).
class _SpotlightOverlay extends StatefulWidget {
  /// Что показывать.
  final MascotSpotlight spotlight;

  /// Цвет рамки (цвет игрока маскота).
  final Color color;

  const _SpotlightOverlay({
    super.key,
    required this.spotlight,
    required this.color,
  });

  @override
  State<_SpotlightOverlay> createState() => _SpotlightOverlayState();
}

class _SpotlightOverlayState extends State<_SpotlightOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: _spotlightDuration,
  );

  /// Выпрыгивание: первые 25% времени, с лёгким перелётом.
  late final Animation<double> _scale = CurvedAnimation(
    parent: _c,
    curve: const Interval(0, 0.25, curve: Curves.easeOutBack),
  );

  /// Затухание: последние 25% времени (у финального плана не используется).
  late final Animation<double> _fadeOut = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.75, 1, curve: Curves.easeIn),
  );

  @override
  void initState() {
    super.initState();
    // Финальный план останавливается на пике и не гаснет.
    if (widget.spotlight.sticky) {
      _c.animateTo(0.25);
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spot = widget.spotlight;
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final visible = 1 - _fadeOut.value;
          if (visible <= 0) return const SizedBox.shrink();
          return Opacity(
            opacity: visible.clamp(0.0, 1.0),
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.45),
              child: Center(
                child: Transform.scale(
                  scale: 0.5 + 0.5 * _scale.value,
                  child: child,
                ),
              ),
            ),
          );
        },
        child: FractionallySizedBox(
          widthFactor: 0.92,
          heightFactor: 0.92,
          child: FittedBox(
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(36),
                border: Border.all(color: widget.color, width: 6),
                boxShadow: [
                  BoxShadow(
                    color: widget.color.withValues(alpha: 0.6),
                    blurRadius: 40,
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                emotionAsset(spot.player, spot.emotion),
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
