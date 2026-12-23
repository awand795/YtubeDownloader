import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User preferences that must survive a restart: theme, network policy and
/// whether subtitle/thumbnail side files are fetched with a video.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const _themeKey = 'theme_mode_v1';
  static const _wifiKey = 'wifi_only_v1';
  static const _subtitlesKey = 'subtitles_v1';
  static const _parallelKey = 'parallel_downloads_v1';

  ThemeMode _themeMode = ThemeMode.dark;
  bool _wifiOnly = false;
  bool _saveSubtitles = false;
  int _parallelDownloads = 1;

  ThemeMode get themeMode => _themeMode;
  bool get wifiOnly => _wifiOnly;
  bool get saveSubtitles => _saveSubtitles;

  /// How many downloads may run at the same time (1–3).
  int get parallelDownloads => _parallelDownloads;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _themeMode = switch (prefs.getString(_themeKey)) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      };
      _wifiOnly = prefs.getBool(_wifiKey) ?? false;
      _saveSubtitles = prefs.getBool(_subtitlesKey) ?? false;
      _parallelDownloads = (prefs.getInt(_parallelKey) ?? 1).clamp(1, 3);
      notifyListeners();
    } catch (_) {
      // Preferences unavailable: keep the defaults.
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) return;
    _themeMode = mode;
    notifyListeners();
    await _put(_themeKey, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
      ThemeMode.dark => 'dark',
    });
  }

  Future<void> setWifiOnly(bool value) async {
    if (value == _wifiOnly) return;
    _wifiOnly = value;
    notifyListeners();
    await _put(_wifiKey, value);
  }

  Future<void> setSaveSubtitles(bool value) async {
    if (value == _saveSubtitles) return;
    _saveSubtitles = value;
    notifyListeners();
    await _put(_subtitlesKey, value);
  }

  Future<void> setParallelDownloads(int value) async {
    final next = value.clamp(1, 3);
    if (next == _parallelDownloads) return;
    _parallelDownloads = next;
    notifyListeners();
    await _put(_parallelKey, next);
  }

  Future<void> _put(String key, Object value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (value is bool) {
        await prefs.setBool(key, value);
      } else if (value is int) {
        await prefs.setInt(key, value);
      } else {
        await prefs.setString(key, value.toString());
      }
    } catch (_) {
      // The choice still applies for this session.
    }
  }
}
