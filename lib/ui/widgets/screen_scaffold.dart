/// screen_scaffold.dart — каркас вторичного экрана (View).
///
/// За что отвечает файл:
///   Общая обёртка для экранов профиля/настроек/и т.п.: фон темы, безопасная
///   зона, ограничение ширины (460 на телефоне, шире на окнах ≥ 1280 —
///   `contentMaxWidth`), шапка с кнопкой «назад» и заголовком, прокрутка
///   содержимого. Убирает дублирование вёрстки между экранами.
library;

import 'package:flutter/material.dart';

import '../../l10n/tr.dart';
import '../decor/theme_backdrop.dart';
import '../design_tokens.dart';
import '../responsive.dart';
import 'scaled_box.dart';

/// Каркас вторичного экрана с шапкой и прокручиваемым телом.
class ScreenScaffold extends StatelessWidget {
  /// Заголовок в шапке.
  final String title;

  /// Токены темы.
  final BlockDuelTheme theme;

  /// Обработчик кнопки «назад».
  final VoidCallback onBack;

  /// Содержимое (прокручиваемая колонка).
  final List<Widget> children;

  /// Создаёт каркас экрана.
  const ScreenScaffold({
    super.key,
    required this.title,
    required this.theme,
    required this.onBack,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: theme.bg,
      body: Stack(
        children: [
          const ThemeBackdrop(),
          SafeArea(
            // Десктоп: экран собирается на макетном холсте и увеличивается
            // целиком (desktopScale); на телефоне холст равен окну.
            child: DesktopCanvas(
              child: Builder(
                builder: (context) => Center(
                  child: ConstrainedBox(
                    // Широкое окно (≥ 1280) — колонка шире; телефон — прежние 460.
                    constraints: BoxConstraints(
                      maxWidth: contentMaxWidth(
                        MediaQuery.sizeOf(context).width,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 16, 6),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: onBack,
                                tooltip: tr('Назад'),
                                icon: Icon(Icons.arrow_back, color: theme.ink),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    title,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: theme.ink,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800,
                                      fontFamily: theme.fontDisplay,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                            children: children,
                          ),
                        ),
                      ],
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
