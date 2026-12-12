import 'package:supabase_flutter/supabase_flutter.dart';

/// A place the user saved for himself (Home, Work, family, favorites...).
class SavedPlace {
  const SavedPlace({
    required this.id,
    required this.kind,
    required this.label,
    required this.latitude,
    required this.longitude,
  });

  final String id;

  /// 'home', 'work', 'family', 'favorite' or 'other'.
  final String kind;
  final String label;
  final double latitude;
  final double longitude;

  factory SavedPlace.fromRow(Map<String, dynamic> row) {
    return SavedPlace(
      id: row['id'].toString(),
      kind: (row['kind'] ?? 'other').toString(),
      label: (row['label'] ?? '').toString(),
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
    );
  }

  /// Same shape as a row of the `locations` table, so the rest of the app
  /// (routing, trip panel) can use it like any other place.
  Map<String, dynamic> toPlaceMap() {
    return {
      'name': label,
      'category': 'Saved place',
      'description': 'One of your saved places.',
      'latitude': latitude,
      'longitude': longitude,
    };
  }
}

class SavedPlacesService {
  static SupabaseClient get _db => Supabase.instance.client;

  static Future<List<SavedPlace>> load() async {
    try {
      final rows =
          await _db.from('saved_places').select().order('created_at');

      return rows
          .map<SavedPlace>((row) => SavedPlace.fromRow(row))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Throws if saving fails, so the screen can tell the user.
  static Future<void> add({
    required String kind,
    required String label,
    required double latitude,
    required double longitude,
  }) async {
    // There is only one Home and one Work: replace the old one.
    if (kind == 'home' || kind == 'work') {
      await _db.from('saved_places').delete().eq('kind', kind);
    }

    await _db.from('saved_places').insert({
      'kind': kind,
      'label': label,
      'latitude': latitude,
      'longitude': longitude,
    });
  }

  static Future<void> remove(String id) async {
    await _db.from('saved_places').delete().eq('id', id);
  }
}
