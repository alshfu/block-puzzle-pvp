/// setup_screen.dart — настройка матча перед стартом (View).
///
/// За что отвечает файл:
///   `/setup/:mode`. Перед партией даёт выбрать уровень бота (для режимов с
///   ботом), правила (повороты/отражения/размер руки) и блиц-таймер
///   (хардкор/норма/казуал). По кнопке «Начать» уходит в `/game/:mode`, кодируя
///   выбор в query-параметры (как resume/seed). Чистый View: локальное
///   состояние выбора держит сам, игровой логики нет.
///
/// Кодирование/декодирование конфига сосредоточено здесь ([gameRoute],
/// [botLevelFromParams], [ruleConfigFromParams]) — роутер декодирует тем же
/// кодом.
///
/// Соответствие TS: `screens/SetupScreen.tsx`.
library;

import 'package:block_duel/core/core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../l10n/tr.dart';
import '../../settings/settings_controller.dart';
import '../design_tokens.dart';
import '../widgets/screen_scaffold.dart';

/// Пресеты блица: (turnTimeStart, turnTimeMin) в секундах.
const Map<String, (double, double)> _blitzPresets = {
  'hardcore': (8, 2),
  'normal': (12, 3),
  'casual': (20, 6),
};

/// Строит путь `/game/:mode` с закодированным конфигом матча.
String gameRoute({
  required String mode,
  required BotLevel bot,
  required bool rotation,
  required bool flip,
  required int handSize,
  required bool blitz,
  required String blitzPreset,
}) =>
    '/game/$mode?bot=${bot.name}&rot=${rotation ? 1 : 0}'
    '&flip=${flip ? 1 : 0}&hand=$handSize&blitz=${blitz ? 1 : 0}'
    '&bp=$blitzPreset';

/// Уровень бота из query-параметров (дефолт — medium).
BotLevel botLevelFromParams(Map<String, String> q) =>
    BotLevel.values.where((l) => l.name == q['bot']).firstOrNull ??
    BotLevel.medium;

/// Правила из query-параметров поверх [defaultConfig] (null, если их нет —
/// тогда зовущий берёт дефолт).
RuleConfig? ruleConfigFromParams(Map<String, String> q) {
  if (!q.containsKey('rot') && !q.containsKey('blitz')) return null;
  final preset = _blitzPresets[q['bp']] ?? _blitzPresets['normal']!;
  final blitz = q['blitz'] != '0';
  return defaultConfig.copyWith(
    rotationEnabled: q['rot'] != '0',
    flipEnabled: q['flip'] != '0',
    handSize: int.tryParse(q['hand'] ?? '') ?? defaultConfig.handSize,
    turnTimerEnabled: blitz,
    turnTimeStart: preset.$1,
    turnTimeMin: preset.$2,
  );
}

/// Экран настройки матча.
class SetupScreen extends ConsumerStatefulWidget {
  /// Код режима из маршрута (`bot`/`hotseat`/`botvbot`).
  final String modeRaw;

  /// Создаёт экран настройки.
  const SetupScreen({super.key, required this.modeRaw});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  late BotLevel _bot;
  late bool _rotation;
  late bool _flip;
  late int _handSize;
  late bool _blitz;
  late String _blitzPreset;

  @override
  void initState() {
    super.initState();
    // Стартовые значения — из настроек «Матч по умолчанию».
    final s = ref.read(settingsControllerProvider);
    _bot =
        BotLevel.values.where((l) => l.name == s.defaultBotLevel).firstOrNull ??
        BotLevel.medium;
    _rotation = s.defaultRotation;
    _flip = s.defaultFlip;
    _handSize = s.defaultHandSize;
    _blitz = s.defaultBlitz;
    _blitzPreset = s.defaultBlitzPreset;
  }

  bool get _hasBot => widget.modeRaw == 'bot' || widget.modeRaw == 'botvbot';

  void _start() {
    context.go(
      gameRoute(
        mode: widget.modeRaw,
        bot: _bot,
        rotation: _rotation,
        flip: _flip,
        handSize: _handSize,
        blitz: _blitz,
        blitzPreset: _blitzPreset,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).extension<BlockDuelTheme>()!;
    return ScreenScaffold(
      title: tr('Настройка матча'),
      theme: t,
      onBack: () => context.go('/'),
      children: [
        if (_hasBot) ...[
          _Label(t, tr('Сложность бота')),
          _Segment<BotLevel>(
            tokens: t,
            value: _bot,
            options: const {
              BotLevel.easy: 'Тупой',
              BotLevel.medium: 'Умный',
              BotLevel.hard: 'Сложный',
            },
            onChanged: (v) => setState(() => _bot = v),
          ),
          const SizedBox(height: 18),
        ],
        _Label(t, tr('Правила')),
        _Card(
          tokens: t,
          children: [
            _Toggle(
              tokens: t,
              label: tr('Повороты'),
              hint: tr('фигуру можно вращать перед постановкой'),
              value: _rotation,
              onChanged: (v) => setState(() => _rotation = v),
            ),
            Divider(height: 1, color: t.line),
            _Toggle(
              tokens: t,
              label: tr('Отражения'),
              hint: tr('зеркальные варианты фигур'),
              value: _flip,
              onChanged: (v) => setState(() => _flip = v),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _Segment<int>(
          tokens: t,
          value: _handSize,
          options: const {1: 'Рука 1', 2: 'Рука 2', 3: 'Рука 3'},
          onChanged: (v) => setState(() => _handSize = v),
        ),
        const SizedBox(height: 18),
        _Label(t, tr('Таймер')),
        _Card(
          tokens: t,
          children: [
            _Toggle(
              tokens: t,
              label: _blitz ? tr('Блиц включён') : tr('Без таймера'),
              hint: tr('время на ход сокращается с каждым раундом'),
              value: _blitz,
              onChanged: (v) => setState(() => _blitz = v),
            ),
          ],
        ),
        if (_blitz) ...[
          const SizedBox(height: 10),
          _Segment<String>(
            tokens: t,
            value: _blitzPreset,
            options: const {
              'hardcore': 'Хардкор',
              'normal': 'Норма',
              'casual': 'Казуал',
            },
            onChanged: (v) => setState(() => _blitzPreset = v),
          ),
        ],
        const SizedBox(height: 28),
        _StartButton(tokens: t, onTap: _start),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Заголовок секции.
class _Label extends StatelessWidget {
  final BlockDuelTheme tokens;
  final String text;
  const _Label(this.tokens, this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: tokens.muted,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
      ),
    ),
  );
}

/// Карточка-контейнер для группы настроек.
class _Card extends StatelessWidget {
  final BlockDuelTheme tokens;
  final List<Widget> children;
  const _Card({required this.tokens, required this.children});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
    decoration: BoxDecoration(
      color: tokens.panel,
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      border: Border.all(color: tokens.line),
    ),
    child: Column(children: children),
  );
}

/// Строка-тумблер с пояснением.
class _Toggle extends StatelessWidget {
  final BlockDuelTheme tokens;
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _Toggle({
    required this.tokens,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    label: label,
    child: InkWell(
      borderRadius: BorderRadius.circular(tokens.btnRadius),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color: tokens.ink,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hint != null)
                    Text(
                      hint!,
                      style: TextStyle(color: tokens.muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            Switch(
              value: value,
              onChanged: onChanged,
              activeTrackColor: tokens.p0,
              activeThumbColor: tokens.kind == Brightness.dark
                  ? tokens.bg
                  : Colors.white,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Сегментированный переключатель из вариантов [options].
class _Segment<T> extends StatelessWidget {
  final BlockDuelTheme tokens;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  const _Segment({
    required this.tokens,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: tokens.panel,
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        border: Border.all(color: tokens.line),
      ),
      child: Row(
        children: [
          for (final entry in options.entries)
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Semantics(
                  button: true,
                  selected: entry.key == value,
                  label: tr(entry.value),
                  child: GestureDetector(
                    onTap: () => onChanged(entry.key),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOut,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: entry.key == value
                            ? tokens.p0
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(
                          tokens.btnRadius - 3,
                        ),
                      ),
                      child: Text(
                        tr(entry.value),
                        style: TextStyle(
                          color: entry.key == value
                              ? (tokens.kind == Brightness.dark
                                    ? tokens.bg
                                    : Colors.white)
                              : tokens.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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

/// Кнопка «Начать».
class _StartButton extends StatelessWidget {
  final BlockDuelTheme tokens;
  final VoidCallback onTap;

  const _StartButton({required this.tokens, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = tokens.kind == Brightness.dark
        ? const Color(0xFF0B0E13)
        : Colors.white;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        boxShadow: [
          BoxShadow(
            color: tokens.p0.withValues(alpha: 0.35),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: tokens.p0,
        borderRadius: BorderRadius.circular(tokens.btnRadius),
        child: InkWell(
          key: const Key('setup-start'),
          borderRadius: BorderRadius.circular(tokens.btnRadius),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 15),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  tr('Начать'),
                  style: TextStyle(
                    color: fg,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.arrow_forward, size: 18, color: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
