import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import '../models/settings.dart';

/// Name, theme and currency, saved in the 'user' box so they survive a restart.
class SettingsNotifier extends StateNotifier<Settings> {
  SettingsNotifier() : super(Settings.defaultSettings()) {
    _loadSavedSettings();
  }

  Future<Box> get _box => Hive.openBox('user');

  Future<void> _loadSavedSettings() async {
    try {
      final box = await _box;
      final name = box.get('name');
      final theme = box.get('theme');
      final currency = box.get('currency');
      state = state.copyWith(
        userName: name is String && name.isNotEmpty ? name : null,
        theme: theme is String ? theme : null,
        currency: currency is String && currency.isNotEmpty ? currency : null,
      );
    } catch (_) {
      // keep the defaults
    }
  }

  Future<void> _save(String key, Object value) async {
    try {
      (await _box).put(key, value);
    } catch (_) {}
  }

  void updateUserName(String name) {
    state = state.copyWith(userName: name);
    _save('name', name);
  }

  /// Kept for older callers: true = dark, false = light.
  void updateDarkMode(bool isDarkMode) => updateTheme(isDarkMode ? 'dark' : 'light');

  void updateTheme(String theme) {
    state = state.copyWith(theme: theme, isDarkMode: theme == 'dark');
    _save('theme', theme);
  }

  void updateCurrency(String currency) {
    state = state.copyWith(currency: currency);
    _save('currency', currency);
  }

  void resetToDefaults() {
    state = Settings.defaultSettings();
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, Settings>(
  (ref) => SettingsNotifier(),
);
