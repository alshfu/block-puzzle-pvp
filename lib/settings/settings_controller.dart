/// settings_controller.dart — ViewModel настроек (MVVM, слой ViewModel).
///
/// За что отвечает файл:
///   Загружает настройки из хранилища, отдаёт их View и сохраняет изменения.
///   Чистый Riverpod `Notifier` без UI.
///
/// Соответствие TS: логика чтения/записи настроек из `storage/settings.ts`.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/prefs.dart';
import '../util/log.dart';
import 'settings.dart';

/// ViewModel пользовательских настроек.
class SettingsController extends Notifier<Settings> {
  @override
  Settings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final raw = prefs.getString(PrefKeys.settings);
    if (raw == null) return Settings.initial;
    try {
      return Settings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (e, st) {
      logSwallowed('settings.load', e, st);
      return Settings.initial;
    }
  }

  /// Сохраняет текущие настройки.
  void _persist() {
    ref
        .read(sharedPreferencesProvider)
        .setString(PrefKeys.settings, jsonEncode(state.toJson()));
  }

  /// Полностью заменяет настройки (например, из облака) и сохраняет.
  void replace(Settings settings) {
    state = settings;
    _persist();
  }

  /// Переключает звуковые эффекты.
  void toggleSound() {
    state = state.copyWith(soundOn: !state.soundOn);
    _persist();
  }

  /// Переключает фоновую музыку.
  void toggleMusic() {
    state = state.copyWith(musicOn: !state.musicOn);
    _persist();
  }

  /// Переключает уменьшение анимаций.
  void toggleReduceMotion() {
    state = state.copyWith(reduceMotion: !state.reduceMotion);
    _persist();
  }

  /// Переключает подсветку-призрак цели постановки.
  void toggleGhost() {
    state = state.copyWith(ghostEnabled: !state.ghostEnabled);
    _persist();
  }

  /// Переключает бонусный зеркальный набор фигур (ROADMAP § 8.5).
  void toggleMirrorPieces() {
    state = state.copyWith(mirrorPiecesEnabled: !state.mirrorPiecesEnabled);
    _persist();
  }
}

/// Провайдер ViewModel настроек.
final settingsControllerProvider =
    NotifierProvider<SettingsController, Settings>(SettingsController.new);
