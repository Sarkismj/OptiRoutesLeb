import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'query_parser.dart';

/// What the AI understood from the user's sentence.
class SearchIntent {
  const SearchIntent({
    this.place,
    this.category,
    this.nearest = false,
    this.mode,
    this.reply,
  });

  final String? place;
  final String? category;
  final bool nearest;
  final String? mode;
  final String? reply;
}

/// What the app should do with the search.
class SearchOutcome {
  const SearchOutcome({this.place, this.category, this.mode, this.message});

  /// A place to navigate to.
  final Map<String, dynamic>? place;

  /// A category to show as pins on the map.
  final String? category;

  final String? mode;

  /// Short sentence to show the user.
  final String? message;
}

class SearchService {
  // Words that mean "a kind of place" (English, Arabic, French).
  static const Map<String, List<String>> _categoryWords = {
    'Restaurant': [
      'restaurant', 'restaurants', 'eat', 'food', 'lunch', 'dinner',
      'مطعم', 'مطاعم', 'اكل', 'restaurants',
    ],
    'Cafe': ['cafe', 'cafes', 'coffee', 'café', 'قهوة', 'كافيه', 'مقهى'],
    'Pub & Bar': ['bar', 'bars', 'pub', 'pubs', 'drink', 'drinks', 'بار'],
    'Hospital': [
      'hospital', 'hospitals', 'emergency', 'er', 'مستشفى', 'مستشفيات',
      'hopital', 'hôpital',
    ],
    'Pharmacy': [
      'pharmacy', 'pharmacies', 'drugstore', 'medicine', 'صيدلية',
      'صيدليات', 'pharmacie',
    ],
    'School': ['school', 'schools', 'مدرسة', 'مدارس', 'ecole', 'école'],
    'University': [
      'university', 'universities', 'college', 'uni', 'جامعة', 'جامعات',
      'universite', 'université',
    ],
    'Church': ['church', 'churches', 'كنيسة', 'كنائس', 'eglise', 'église'],
    'Mosque': ['mosque', 'mosques', 'مسجد', 'جامع', 'مساجد', 'mosquee'],
    'Park': ['park', 'parks', 'playground', 'garden', 'حديقة', 'ملعب', 'parc'],
    'Hotel': ['hotel', 'hotels', 'stay', 'فندق', 'فنادق'],
    'Fuel': [
      'fuel', 'gas', 'petrol', 'gasoline', 'diesel', 'benzine', 'بنزين',
      'محطة', 'station', 'essence',
    ],
    'Supermarket': [
      'supermarket', 'supermarkets', 'grocery', 'groceries', 'market',
      'سوبرماركت', 'سوبر',
    ],
    'Bakery': ['bakery', 'bakeries', 'bread', 'فرن', 'مخبز', 'boulangerie'],
    'Bank': ['bank', 'banks', 'atm', 'بنك', 'مصرف', 'banque'],
    'Clinic': [
      'clinic', 'clinics', 'doctor', 'dentist', 'عيادة', 'طبيب', 'clinique',
    ],
  };

  static const Set<String> _nearestWords = {
    'nearest', 'closest', 'near', 'nearby', 'around', 'اقرب', 'أقرب',
    'plus', 'proche',
  };

  static const Set<String> _fillerWords = {
    'the', 'a', 'an', 'of', 'to', 'in', 'at', 'and', 'de', 'el', 'al', 'go',
    'take', 'me', 'my', 'way', 'route', 'path', 'directions', 'navigate',
    'drive', 'show', 'find', 'want', 'need', 'please', 'i', 'is', 'where',
    'from', 'for', 'with', 'by', 'on', 'cheapest', 'fastest', 'cheap',
    'fast', 'quick', 'quickest', 'balanced', 'save', 'saving', 'budget',
    'nearest', 'closest', 'near', 'nearby', 'around', 'here', 'there',
  };

  // ---------------------------------------------------------------------
  // Text helpers (work for Latin and Arabic)
  // ---------------------------------------------------------------------

  static String normalize(String input) {
    var s = input.toLowerCase();

    // Arabic: remove marks and unify similar letters.
    s = s.replaceAll(RegExp('[ً-ٰٟـ]'), '');
    s = s.replaceAll(RegExp('[آأإ]'), 'ا');
    s = s.replaceAll('ى', 'ي');
    s = s.replaceAll('ة', 'ه');

    // French accents.
    const accents = {
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'à': 'a', 'â': 'a', 'î': 'i',
      'ï': 'i', 'ô': 'o', 'ù': 'u', 'û': 'u', 'ç': 'c',
    };
    accents.forEach((from, to) => s = s.replaceAll(from, to));

    return s
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<String> tokens(String s) => normalize(s)
      .split(' ')
      .where((t) => t.length > 1 && !_fillerWords.contains(t))
      .toList();

  static final Set<String> _genericTokens = {
    for (final words in _categoryWords.values)
      for (final w in words) normalize(w),
  };

  static bool _tokenMatches(String a, String b) {
    if (a == b) return true;

    if (a.length >= 4 && b.length >= 4) {
      return a.startsWith(b) || b.startsWith(a);
    }

    return false;
  }

  // ---------------------------------------------------------------------
  // Finding things
  // ---------------------------------------------------------------------

  static bool wantsNearest(String text) {
    final padded = ' ${normalize(text)} ';
    return _nearestWords.any((w) => padded.contains(' ${normalize(w)} '));
  }

  /// A category named in the text, only if it exists in [categories].
  static String? categoryFromText(String text, List<String> categories) {
    final padded = ' ${normalize(text)} ';

    for (final entry in _categoryWords.entries) {
      final exists = categories.any(
        (c) => c.toLowerCase() == entry.key.toLowerCase(),
      );

      if (!exists) continue;

      if (entry.value.any((w) => padded.contains(' ${normalize(w)} '))) {
        return categories.firstWhere(
          (c) => c.toLowerCase() == entry.key.toLowerCase(),
        );
      }
    }

    return null;
  }

  /// Best matching place for the text. If several places match equally well
  /// (same name), the one closest to [near] wins.
  static Map<String, dynamic>? findPlace(
    String text,
    List<Map<String, dynamic>> locations, {
    LatLng? near,
    double minScore = 0.5,
  }) {
    final queryTokens = tokens(text);

    if (queryTokens.isEmpty) {
      return null;
    }

    Map<String, dynamic>? best;
    double bestScore = 0;
    double bestDistance = double.infinity;

    for (final location in locations) {
      final name = location['name'];
      if (name is! String) continue;

      final nameTokens = tokens(name);
      if (nameTokens.isEmpty) continue;

      // Names like just "Pharmacy" are categories, not places.
      if (nameTokens.every(_genericTokens.contains)) continue;

      final matched = nameTokens
          .where((n) => queryTokens.any((q) => _tokenMatches(n, q)))
          .length;

      if (matched == 0) continue;

      // The matched words must not be only generic ones ("hospital").
      final specificMatched = nameTokens.where(
        (n) =>
            !_genericTokens.contains(n) &&
            queryTokens.any((q) => _tokenMatches(n, q)),
      );

      if (specificMatched.isEmpty) continue;

      final score = matched / nameTokens.length;

      if (score < minScore) continue;

      final distance = near == null ? 0.0 : _distance(near, location);

      if (score > bestScore ||
          (score == bestScore && distance < bestDistance)) {
        best = location;
        bestScore = score;
        bestDistance = distance;
      }
    }

    return best;
  }

  static double _distance(LatLng from, Map<String, dynamic> place) {
    final point = LatLng(
      (place['latitude'] as num).toDouble(),
      (place['longitude'] as num).toDouble(),
    );

    return const Distance().as(LengthUnit.Meter, from, point);
  }

  static Map<String, dynamic>? nearestOf(
    String category,
    List<Map<String, dynamic>> locations,
    LatLng from,
  ) {
    Map<String, dynamic>? best;
    double bestDistance = double.infinity;

    for (final location in locations) {
      if ((location['category'] ?? '').toString() != category) continue;

      final distance = _distance(from, location);

      if (distance < bestDistance) {
        best = location;
        bestDistance = distance;
      }
    }

    return best;
  }

  // ---------------------------------------------------------------------
  // AI + decision
  // ---------------------------------------------------------------------

  /// Asks the Supabase Edge Function. Null if the AI is unavailable.
  static Future<SearchIntent?> ask(
    String text,
    List<String> categories,
  ) async {
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'route-assistant',
        body: {'text': text, 'categories': categories},
      );

      final data = response.data;

      // The old version of the function has no "intent" key.
      if (data is! Map || !data.containsKey('intent')) {
        return null;
      }

      String? str(dynamic v) => v is String && v.trim().isNotEmpty ? v : null;

      return SearchIntent(
        place: str(data['place']),
        category: str(data['category']),
        nearest: data['nearest'] == true,
        mode: str(data['mode']),
        reply: str(data['reply']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Turns the AI answer (or just the text, if the AI failed) into an action.
  static SearchOutcome resolve({
    required String text,
    required SearchIntent? intent,
    required List<Map<String, dynamic>> locations,
    required List<String> categories,
    required LatLng start,
  }) {
    final mode = intent?.mode ?? QueryParser.parse(text, const []).mode;
    final nearest = intent?.nearest ?? wantsNearest(text);

    var category = intent?.category;

    if (category != null && !categories.contains(category)) {
      category = null;
    }

    category ??= categoryFromText(text, categories);

    // 1) A specific place.
    Map<String, dynamic>? place;

    final aiPlace = intent?.place;
    if (aiPlace != null) {
      place = findPlace(aiPlace, locations, near: start);
    }

    if (place == null) {
      // If the AI already decided "this is a kind of place", don't let a
      // stray word (like "Tripoli") turn it into a specific place.
      final aiWantsCategory =
          intent != null && intent.category != null && intent.place == null;

      if (!aiWantsCategory) {
        place = findPlace(
          text,
          locations,
          near: start,
          minScore: category != null ? 0.8 : 0.5,
        );
      }
    }

    if (place != null) {
      return SearchOutcome(
        place: place,
        mode: mode,
        message: intent?.reply,
      );
    }

    // 2) A kind of place.
    if (category != null) {
      if (nearest) {
        final closest = nearestOf(category, locations, start);

        if (closest != null) {
          return SearchOutcome(
            place: closest,
            mode: mode,
            message: 'Nearest $category: ${closest['name']}.',
          );
        }
      }

      final count =
          locations.where((l) => l['category'] == category).length;

      return SearchOutcome(
        category: category,
        message: 'Showing $count places: $category. Tap a pin to go there.',
      );
    }

    return const SearchOutcome();
  }
}
