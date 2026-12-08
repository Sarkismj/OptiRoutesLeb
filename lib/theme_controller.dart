import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps the light/dark choice (and remembers it on the phone).
class ThemeController {
  static const String _key = 'theme_mode';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  /// ThemeMode.system until the user picks one with the toggle button.
  static final ValueNotifier<ThemeMode> mode =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  static Future<void> load() async {
    try {
      final saved = await _storage.read(key: _key);

      if (saved == 'dark') {
        mode.value = ThemeMode.dark;
      } else if (saved == 'light') {
        mode.value = ThemeMode.light;
      }
    } catch (_) {
      // Storage not available: stay on the system setting.
    }
  }

  static Future<void> toggle(Brightness current) async {
    final next =
        current == Brightness.dark ? ThemeMode.light : ThemeMode.dark;

    mode.value = next;

    try {
      await _storage.write(
        key: _key,
        value: next == ThemeMode.dark ? 'dark' : 'light',
      );
    } catch (_) {
      // Not saved, but the switch still works for this session.
    }
  }
}
