import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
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
    this.area,
    this.match,
  });

  /// Exact name of a place from our own table that the AI picked.
  final String? match;
  final String? area;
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
  /// Why the AI could not be used on the last search (null = it worked).
  static String? lastError;

  /// What the AI answered on the last search (for troubleshooting).
  static String? lastAnswer;

  // Words that mean "a kind of place" (English, Arabic, French).
  static const Map<String, List<String>> _categoryWords = {
    'Restaurant': [
      'restaurant', 'restaurants', 'eat', 'food', 'lunch', 'dinner',
      'مطعم', 'مطاعم', 'اكل', 'اكله', 'ماكل', 'اغدي', 'غدا', 'عشا', 'restaurants',
    ],
    'Cafe': [
      'cafe', 'cafes', 'coffee', 'café', 'قهوة', 'كافيه', 'مقهى', 'كافي',
      'كوفي', 'كافيهات', 'مقاهي',
    ],
    'Pub & Bar': ['bar', 'bars', 'pub', 'pubs', 'drink', 'drinks', 'بار'],
    'Hospital': [
      'hospital', 'hospitals', 'emergency', 'er', 'مستشفى', 'مستشفيات',
      'hopital', 'hôpital',
      'مشفى', 'اسعاف', 'طوارئ',
    ],
    'Pharmacy': [
      'pharmacy', 'pharmacies', 'drugstore', 'medicine', 'صيدلية',
      'صيدليات', 'pharmacie', 'دوا', 'دواء', 'ادويه',
    ],
    'School': ['school', 'schools', 'مدرسة', 'مدارس', 'ecole', 'école'],
    'University': [
      'university', 'universities', 'college', 'uni', 'جامعة', 'جامعات',
      'universite', 'université',
    ],
    'Church': ['church', 'churches', 'كنيسة', 'كنائس', 'eglise', 'église', 'دير'],
    'Mosque': ['mosque', 'mosques', 'مسجد', 'جامع', 'مساجد', 'mosquee'],
    'Park': [
      'park', 'parks', 'playground', 'garden', 'حديقة', 'ملعب', 'parc',
      'منتزه', 'حدائق',
    ],
    'Hotel': [
      'hotel', 'hotels', 'stay', 'فندق', 'فنادق', 'اوتيل', 'نزل', 'hôtel',
      'hôtels', 'ننام', 'نوم',
    ],
    'Fuel': [
      'fuel', 'gas', 'petrol', 'gasoline', 'diesel', 'benzine', 'بنزين',
      'محطة', 'station', 'essence', 'بنزينه', 'وقود', 'محروقات',
    ],
    'Supermarket': [
      'supermarket', 'supermarkets', 'grocery', 'groceries', 'market',
      'سوبرماركت', 'سوبر', 'ماركت', 'بقاله', 'دكان', 'supermarche',
    ],
    'Bakery': [
      'bakery', 'bakeries', 'bread', 'فرن', 'مخبز', 'boulangerie', 'خبز',
      'معجنات', 'منقوشه', 'كعك',
    ],
    'Bank': ['bank', 'banks', 'atm', 'بنك', 'مصرف', 'banque', 'صراف'],
    'Clinic': [
      'clinic', 'clinics', 'doctor', 'dentist', 'عيادة', 'طبيب', 'clinique',
    ],
  };

  static const Set<String> _nearestWords = {
    'nearest', 'closest', 'near', 'nearby', 'around', 'اقرب', 'أقرب',
    'plus', 'proche', 'حولي', 'جنبي', 'قريبه', 'قدامي', 'ici', 'الاقرب', 'قريب',
  };

  static const Set<String> _fillerWords = {
    'the', 'a', 'an', 'of', 'to', 'in', 'at', 'and', 'de', 'el', 'al', 'go',
    'take', 'me', 'my', 'way', 'route', 'path', 'directions', 'navigate',
    'drive', 'show', 'find', 'want', 'need', 'please', 'i', 'is', 'where',
    'from', 'for', 'with', 'by', 'on', 'cheapest', 'fastest', 'cheap',
    'fast', 'quick', 'quickest', 'balanced', 'save', 'saving', 'budget',
    'nearest', 'closest', 'near', 'nearby', 'around', 'here', 'there',
    // Arabic
    'خذني', 'خدني', 'اذهب', 'اوصلني', 'وصلني', 'الى', 'الي', 'من', 'في',
    'اريد', 'بدي', 'وين', 'اين', 'لو', 'سمحت', 'رجاء', 'عن', 'ابحث',
    'ارني', 'اعرض', 'ابغى', 'طريق', 'اقرب', 'الاقرب', 'قريب', 'ارخص',
    'اسرع', 'اوفر', 'الاسرع', 'الارخص', 'لي', 'هل', 'ما', 'هو',
    // French
    'emmene', 'emmenez', 'moi', 'vers', 'au', 'aux', 'le', 'la', 'les',
    'du', 'des', 'un', 'une', 'je', 'veux', 'vais', 'aller', 'chemin',
    'trajet', 'rapide', 'pas', 'cher', 'merci',
  };

  // Arabic town names (already normalised) -> the English name used in the
  // places table.
  static const Map<String, String> _arabicPlaces = {
    'طرابلس': 'tripoli',
    'الميناء': 'mina', 'ميناء': 'mina', 'المينا': 'mina',
    'الكوره': 'koura', 'كوره': 'koura',
    'زغرتا': 'zgharta',
    'البترون': 'batroun', 'بترون': 'batroun',
    'بشري': 'bcharre',
    'المنيه': 'minieh', 'منيه': 'minieh',
    'اهدن': 'ehden',
    'القلمون': 'qalamoun', 'قلمون': 'qalamoun',
    'الضنيه': 'dennieh', 'ضنيه': 'dennieh',
    'عكار': 'akkar',
    'حلبا': 'halba',
    'شكا': 'chekka',
    'انفه': 'anfeh',
    'امیون': 'amioun', 'اميون': 'amioun',
    'القبه': 'qobbeh', 'القبة': 'qobbeh',
    'البداوي': 'beddawi', 'بداوي': 'beddawi',
    'قلعه': 'citadel', 'القلعه': 'citadel',
    'جامعه': 'university', 'الجامعه': 'university',
  };

  // Town centres (approximate) and the radius that counts as "in" the town.
  static const Map<String, List<double>> _areas = {
    'Tripoli': [34.4367, 35.8497, 7000],
    'El Mina': [34.4528, 35.8135, 3000],
    'Beddawi': [34.4511, 35.8683, 3000],
    'Koura': [34.3003, 35.8097, 9000],
    'Zgharta': [34.3969, 35.8944, 5000],
    'Ehden': [34.3000, 35.9667, 4000],
    'Batroun': [34.2553, 35.6581, 5000],
    'Bcharre': [34.2506, 36.0128, 5000],
    'Minieh': [34.4592, 35.9381, 5000],
    'Dennieh': [34.3833, 36.0000, 6000],
    'Qalamoun': [34.3797, 35.8110, 3500],
    'Chekka': [34.3167, 35.7333, 4000],
    'Anfeh': [34.3500, 35.7333, 3500],
    'Halba': [34.5444, 36.0792, 6000],
    'Amioun': [34.3003, 35.8097, 4000],
  };

  // Other spellings people say or type -> the name used in _areas.
  static const Map<String, String> _areaAliases = {
    'tripoli': 'Tripoli', 'طرابلس': 'Tripoli', 'tarablous': 'Tripoli',
    'trablos': 'Tripoli', 'tripolis': 'Tripoli',
    'mina': 'El Mina', 'الميناء': 'El Mina', 'ميناء': 'El Mina',
    'beddawi': 'Beddawi', 'البداوي': 'Beddawi', 'بداوي': 'Beddawi',
    'koura': 'Koura', 'الكورة': 'Koura', 'كورة': 'Koura',
    'zgharta': 'Zgharta', 'زغرتا': 'Zgharta',
    'ehden': 'Ehden', 'اهدن': 'Ehden', 'إهدن': 'Ehden',
    'batroun': 'Batroun', 'البترون': 'Batroun', 'بترون': 'Batroun',
    'bcharre': 'Bcharre', 'bsharri': 'Bcharre', 'بشري': 'Bcharre',
    'minieh': 'Minieh', 'المنية': 'Minieh', 'منية': 'Minieh',
    'dennieh': 'Dennieh', 'denniyeh': 'Dennieh', 'الضنية': 'Dennieh',
    'qalamoun': 'Qalamoun', 'القلمون': 'Qalamoun',
    'chekka': 'Chekka', 'شكا': 'Chekka',
    'anfeh': 'Anfeh', 'انفه': 'Anfeh', 'أنفة': 'Anfeh',
    'halba': 'Halba', 'حلبا': 'Halba',
    'amioun': 'Amioun', 'أميون': 'Amioun', 'اميون': 'Amioun',
  };

  static final Map<String, String> _areaLookup = {
    for (final e in _areaAliases.entries) normalize(e.key): e.value,
    for (final k in _areas.keys) normalize(k): k,
  };

  /// A known town named by the AI (or spelled in the text), else null.
  static String? areaFrom(String? aiArea, String text) {
    if (aiArea != null) {
      final hit = _areaLookup[normalize(aiArea)];
      if (hit != null) return hit;
    }

    // Longest names first so "el mina" wins over "mina".
    final padded = ' ${normalize(text)} ';
    final keys = _areaLookup.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));

    for (final key in keys) {
      if (padded.contains(' $key ')) return _areaLookup[key];
    }

    return null;
  }

  static List<Map<String, dynamic>> inArea(
    String area,
    List<Map<String, dynamic>> locations,
  ) {
    final a = _areas[area];
    if (a == null) return locations;

    final centre = LatLng(a[0], a[1]);

    return locations.where((l) {
      if (l['latitude'] is! num || l['longitude'] is! num) return false;
      return _distance(centre, l) <= a[2];
    }).toList();
  }

  static LatLng? areaCentre(String area) {
    final a = _areas[area];
    return a == null ? null : LatLng(a[0], a[1]);
  }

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

  static final Set<String> _fillers = {
    for (final w in _fillerWords) normalize(w),
  };

  static final Map<String, String> _places = {
    for (final e in _arabicPlaces.entries) normalize(e.key): e.value,
  };

  static List<String> tokens(String s) => normalize(s)
      .split(' ')
      .where((t) => t.length > 1 && !_fillers.contains(t))
      .map((t) => _places[t] ?? t)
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
    // Also try each word without the Arabic "ال" (the): المطاعم -> مطاعم.
    final words = normalize(text).split(' ');
    final stripped = words
        .map((w) => w.startsWith('ال') && w.length > 4 ? w.substring(2) : w)
        .join(' ');
    final padded = ' ${normalize(text)} $stripped ';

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

  /// Looks a place up on OpenStreetMap (free) when it is not in our table,
  /// for example a village or a town. Null if nothing is found.
  static Future<Map<String, dynamic>?> geocode(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;

    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': q,
        'format': 'jsonv2',
        'limit': '1',
        'countrycodes': 'lb',
        'accept-language': 'en',
        // Prefer Northern Lebanon.
        'viewbox': '35.5,34.75,36.65,34.12',
      });

      final response = await http.get(
        uri,
        headers: {'User-Agent': 'OptiRoutesNorth/1.0 (student project)'},
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) return null;

      final list = jsonDecode(response.body);
      if (list is! List || list.isEmpty) return null;

      final hit = list.first as Map;
      final lat = double.tryParse('${hit['lat']}');
      final lon = double.tryParse('${hit['lon']}');
      if (lat == null || lon == null) return null;

      final display = (hit['display_name'] ?? q).toString();
      final name = (hit['name'] ?? '').toString().trim().isNotEmpty
          ? hit['name'].toString()
          : display.split(',').first;

      return {
        'name': name,
        'category': 'Place on the map',
        'description': 'Found on OpenStreetMap.',
        'address': display,
        'latitude': lat,
        'longitude': lon,
      };
    } catch (e) {
      debugPrint('Geocode failed: $e');
      return null;
    }
  }

  /// Asks the Supabase Edge Function. Null if the AI is unavailable.
  static Future<SearchIntent?> ask(
    String text,
    List<String> categories, {
    List<String> places = const [],
  }) async {
    lastError = null;
    lastAnswer = null;

    try {
      final response = await Supabase.instance.client.functions.invoke(
        'route-assistant',
        body: {'text': text, 'categories': categories, 'places': places},
      );

      final data = response.data;
      debugPrint('AI search answer: $data');
      lastAnswer = data.toString();

      // The old version of the function has no "intent" key.
      if (data is! Map || !data.containsKey('intent')) {
        lastError = 'unexpected answer: ${data.toString()}';
        return null;
      }

      String? str(dynamic v) => v is String && v.trim().isNotEmpty ? v : null;

      return SearchIntent(
        place: str(data['place']),
        category: str(data['category']),
        nearest: data['nearest'] == true,
        mode: str(data['mode']),
        reply: str(data['reply']),
        area: str(data['area']),
        match: str(data['match']),
      );
    } catch (e) {
      debugPrint('AI search failed: $e');

      if (e is FunctionException) {
        lastError = 'HTTP ${e.status}: ${e.details}';
      } else {
        lastError = e.toString();
      }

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

    final area = areaFrom(intent?.area, text);

    // A kind of place in a town ("hotel in Batroun"): the one closest to the
    // middle of that town.
    if (area != null && category != null && intent?.place == null) {
      final inside = inArea(
        area,
        locations.where((l) => l['category'] == category).toList(),
      );
      final centre = areaCentre(area);

      if (inside.isNotEmpty && centre != null) {
        Map<String, dynamic> best = inside.first;
        var bestDistance = _distance(centre, best);

        for (final l in inside) {
          final d = _distance(centre, l);
          if (d < bestDistance) {
            best = l;
            bestDistance = d;
          }
        }

        return SearchOutcome(
          place: best,
          mode: mode,
          message: '${inside.length} x $category in $area. '
              'Going to ${best['name']}.',
        );
      }
    }

    // 1) A specific place.
    Map<String, dynamic>? place;

    // The AI picked an exact place from our own table: best case.
    final aiMatch = intent?.match;
    if (aiMatch != null) {
      Map<String, dynamic>? exact;
      var exactDistance = double.infinity;

      for (final l in locations) {
        if ((l['name'] ?? '').toString() != aiMatch) continue;

        final d = _distance(start, l);
        if (d < exactDistance) {
          exact = l;
          exactDistance = d;
        }
      }

      if (exact != null) {
        return SearchOutcome(place: exact, mode: mode, message: intent?.reply);
      }
    }

    final aiPlace = intent?.place;
    if (aiPlace != null) {
      // Prefer a match inside the town the user named, then anywhere.
      if (area != null) {
        place = findPlace(aiPlace, inArea(area, locations), near: start);
      }
      place ??= findPlace(aiPlace, locations, near: start);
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
