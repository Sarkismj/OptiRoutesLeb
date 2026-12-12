import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Remembers the last searches of the logged-in user, on this phone.
class SearchHistory {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const int maxItems = 15;

  // One list per user, so a shared phone doesn't mix histories.
  static String get _key {
    final id = Supabase.instance.client.auth.currentUser?.id ?? 'guest';
    return 'search_history_$id';
  }

  static Future<List<String>> load() async {
    try {
      final raw = await _storage.read(key: _key);

      if (raw == null || raw.isEmpty) {
        return [];
      }

      final decoded = jsonDecode(raw);

      if (decoded is List) {
        return decoded.whereType<String>().toList();
      }
    } catch (_) {
      // Unreadable or no storage: start with an empty history.
    }

    return [];
  }

  static Future<void> _save(List<String> items) async {
    try {
      await _storage.write(key: _key, value: jsonEncode(items));
    } catch (_) {
      // Not saved; the app still works.
    }
  }

  /// Puts [text] at the top (removing an older copy of it).
  static Future<void> add(String text) async {
    final clean = text.trim();

    if (clean.isEmpty) {
      return;
    }

    final items = await load();

    items.removeWhere((e) => e.toLowerCase() == clean.toLowerCase());
    items.insert(0, clean);

    await _save(items.take(maxItems).toList());
  }

  static Future<void> remove(String text) async {
    final items = await load();

    items.removeWhere((e) => e == text);

    await _save(items);
  }

  static Future<void> clear() async {
    await _save([]);
  }
}
