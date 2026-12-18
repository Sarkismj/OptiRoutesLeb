import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/incident_service.dart';
import '../services/location_service.dart';
import '../services/query_parser.dart';
import '../services/route_scoring.dart';
import '../services/routing_service.dart';
import '../services/saved_places_service.dart';
import '../services/search_history.dart';
import '../services/trip_log_service.dart';
import '../services/voice_service.dart';
import '../services/search_service.dart';
import '../widgets/add_place_dialog.dart';
import '../widgets/category_bar.dart';
import '../widgets/map_tiles.dart';
import '../widgets/save_place_dialog.dart';
import '../widgets/search_panel.dart';
import '../widgets/start_chooser.dart';
import '../widgets/theme_toggle_button.dart';
import '../widgets/incident_sheets.dart';
import '../widgets/trip_panel.dart';
import 'vehicle_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const LatLng defaultStart = LatLng(34.4367, 35.8497);
  static const String defaultStartLabel = 'Tripoli (default)';

  final LocationService locationService = LocationService();
  final MapController mapController = MapController();
  final RoutingService routingService = RoutingService();
  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocus = FocusNode();

  // Example sentences that rotate in the search box.
  static const List<String> hintExamples = [
    'Try: nearest pharmacy',
    'Try: cheapest way to Zgharta',
    'Try: show restaurants',
    'Try: fastest way to a hospital',
    'Try: nearest gas station',
    'Try: supermarket near me',
    'Try: take me to Tripoli Citadel',
    'Try: cafes in Tripoli',
    'Try: nearest bank',
    'Try: balanced route to a hotel',
  ];

  int hintIndex = 0;
  Timer? hintTimer;
  List<String> recentSearches = [];
  List<SavedPlace> savedPlaces = [];

  // True once the user pressed Start for the route on screen.
  bool tripLogged = false;

  // Voice search.
  final VoiceService voice = VoiceService();
  bool listening = false;
  Timer? voiceTimer; // submits the search 1 s after the user stops talking
  String voiceLanguage = 'system'; // 'system', 'en', 'ar' or 'fr'

  List<Map<String, dynamic>> locations = [];
  bool isLoading = true;

  // Where the trip starts (green pin).
  LatLng startPoint = defaultStart;
  String startLabel = defaultStartLabel;
  bool startFollowsGps = true;
  LatLng gpsPoint = defaultStart;
  String gpsLabel = defaultStartLabel;

  // "Choose on the map" mode: the next tap sets the start.
  bool pickingStart = false;
  Map<String, dynamic>? pendingDestination;

  // Category chosen in the chip bar (null = no pins shown).
  String? activeCategory;

  // Where the trip goes.
  Map<String, dynamic>? selectedDestination;

  // The pin the user dropped with a long-press (orange pin).
  Map<String, dynamic>? droppedPin;

  // Routes.
  bool isRouting = false;
  List<LatLng> routePoints = [];
  List<Map<String, dynamic>> availableRoutes = [];
  RouteStats? routeStats;
  String routeMode = 'Balanced';

  // Live road reports (accidents, roadblocks, traffic...).
  List<RoadIncident> incidents = [];
  List<RoadIncident> routeIncidents = [];
  double routeDelayMin = 0;
  Timer? incidentTimer;

  // Vehicle.
  double? fuelConsumption;
  double? fuelPrice;

  // Created once, so the map doesn't see "new options" on every rebuild.
  late final MapOptions mapOptions = MapOptions(
    initialCenter: const LatLng(34.4367, 35.8497),
    initialZoom: 11,
    crs: const Epsg3857NoRepeat(),
    minZoom: 10,
    maxZoom: 18,
    onTap: handleMapTap,
    onLongPress: handleMapLongPress,
    cameraConstraint: CameraConstraint.contain(
      bounds: LatLngBounds(
        const LatLng(34.12, 35.50), // Southwest: south of Batroun district
        const LatLng(34.75, 36.65), // Northeast: Akkar, up to the Syrian border
      ),
    ),
  );

  /// Best route of each mode, so the panel can compare them.
  Map<String, RouteStats> get modeStats {
    final result = <String, RouteStats>{};

    if (availableRoutes.isEmpty) {
      return result;
    }

    for (final mode in const ['Fastest', 'Cheapest', 'Balanced']) {
      result[mode] = scoring.statsFor(scoring.chooseBest(availableRoutes, mode));
    }

    return result;
  }

  RouteScoring get scoring =>
      RouteScoring(fuelConsumption: fuelConsumption, fuelPrice: fuelPrice);

  /// Distinct categories found in the table, most common first.
  List<String> get categories {
    final counts = <String, int>{};

    for (final l in locations) {
      final c = (l['category'] ?? '').toString().trim();
      // Towns are searchable, but they don't get a chip on the map.
      if (c.isNotEmpty && c != 'Town') {
        counts[c] = (counts[c] ?? 0) + 1;
      }
    }

    final names = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));

    return names;
  }

  /// Places whose pins are on the map right now.
  List<Map<String, dynamic>> get visiblePlaces {
    final category = activeCategory;
    final result = <Map<String, dynamic>>[];

    if (category != null) {
      result.addAll(
        locations.where((l) => (l['category'] ?? '').toString() == category),
      );
    }

    // The destination of a trip always keeps its pin.
    final destination = selectedDestination;
    if (destination != null &&
        !identical(destination, droppedPin) &&
        !result.contains(destination)) {
      result.add(destination);
    }

    return result;
  }

  void selectCategory(String? category) {
    setState(() {
      activeCategory = category;
    });

    // Zoom out/in so the new pins are all visible (not during a trip).
    if (category == null || selectedDestination != null) {
      return;
    }

    final points = locations
        .where((l) => (l['category'] ?? '').toString() == category)
        .map(pointOf)
        .toList();

    if (points.isEmpty) {
      return;
    }

    try {
      mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: const EdgeInsets.fromLTRB(50, 170, 50, 80),
          maxZoom: 15,
        ),
      );
    } catch (error) {
      debugPrint('CATEGORY fit error: $error');
    }
  }

  @override
  void initState() {
    super.initState();
    loadLocations();
    getUserLocation();
    loadVehicle();
    loadRecentSearches();
    loadSavedPlaces();
    loadIncidents();
    loadVoiceLanguage();

    // Refresh the road reports every 2 minutes.
    incidentTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      loadIncidents();
    });

    searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
    searchController.addListener(() {
      if (mounted) setState(() {});
    });

    // Change the example in the search box every 3 seconds.
    hintTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && !searchFocus.hasFocus) {
        setState(() {
          hintIndex = (hintIndex + 1) % hintExamples.length;
        });
      }
    });
  }

  @override
  void dispose() {
    hintTimer?.cancel();
    incidentTimer?.cancel();
    voiceTimer?.cancel();
    voice.cancel();
    searchFocus.dispose();
    searchController.dispose();
    super.dispose();
  }

  Future<void> loadIncidents() async {
    try {
      final items = await IncidentService.loadActive();

      if (!mounted) return;

      setState(() {
        incidents = items;
      });

      // Re-score the route on screen with the fresh reports.
      if (availableRoutes.isNotEmpty) {
        IncidentService.applyToRoutes(availableRoutes, incidents);
        applyRouteMode();
      }
    } catch (error) {
      debugPrint('INCIDENTS error: $error');
    }
  }

  String? get incidentWarning {
    if (routeIncidents.isEmpty) return null;

    final count = routeIncidents.length;

    return '⚠ $count road report${count == 1 ? '' : 's'} on this route '
        '(+${routeDelayMin.round()} min)';
  }

  Future<void> loadRecentSearches() async {
    final items = await SearchHistory.load();

    if (!mounted) return;

    setState(() {
      recentSearches = items;
    });
  }

  Future<void> loadSavedPlaces() async {
    final items = await SavedPlacesService.load();

    if (!mounted) return;

    setState(() {
      savedPlaces = items;
    });
  }

  void pickSaved(SavedPlace place) {
    searchFocus.unfocus();
    beginTrip(place.toPlaceMap());
  }

  void explainEmptyKind(String kind) {
    final what = kind == 'home'
        ? 'your home is'
        : kind == 'work'
            ? 'your work is'
            : 'the place is';

    searchFocus.unfocus();

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Long-press the map where $what, tap the orange pin, '
            'then "Save to my places".',
          ),
          duration: const Duration(seconds: 6),
        ),
      );
  }

  Future<void> confirmRemoveSaved(SavedPlace place) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove "${place.label}"?'),
        content: const Text('It will be removed from your saved places.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (sure != true) return;

    try {
      await SavedPlacesService.remove(place.id);
    } catch (error) {
      debugPrint('REMOVE SAVED error: $error');
    }

    loadSavedPlaces();
  }

  /// Saves the dropped pin to the user's own places (Home, Work, family...).
  Future<void> saveToMyPlaces(Map<String, dynamic> pin) async {
    final messenger = ScaffoldMessenger.of(context);

    final choice = await showSavePlaceDialog(context);

    if (choice == null || !mounted) {
      return;
    }

    try {
      await SavedPlacesService.add(
        kind: choice.kind,
        label: choice.label,
        latitude: (pin['latitude'] as num).toDouble(),
        longitude: (pin['longitude'] as num).toDouble(),
      );

      await loadSavedPlaces();

      if (!mounted) return;

      setState(() {
        droppedPin = null;
      });

      messenger.showSnackBar(
        SnackBar(content: Text('Saved "${choice.label}" to your places.')),
      );
    } catch (error) {
      debugPrint('SAVE TO MY PLACES error: $error');

      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save. Check the saved_places table rule.'),
        ),
      );
    }
  }

  /// The favorite (star) saved at the same spot as [place], if any.
  SavedPlace? favoriteFor(Map<String, dynamic> place) {
    final lat = (place['latitude'] as num).toDouble();
    final lng = (place['longitude'] as num).toDouble();

    for (final saved in savedPlaces) {
      if (saved.kind == 'favorite' &&
          (saved.latitude - lat).abs() < 0.00001 &&
          (saved.longitude - lng).abs() < 0.00001) {
        return saved;
      }
    }

    return null;
  }

  Future<void> toggleFavorite(Map<String, dynamic> place) async {
    try {
      final existing = favoriteFor(place);

      if (existing != null) {
        await SavedPlacesService.remove(existing.id);
      } else {
        await SavedPlacesService.add(
          kind: 'favorite',
          label: (place['name'] ?? 'Favorite').toString(),
          latitude: (place['latitude'] as num).toDouble(),
          longitude: (place['longitude'] as num).toDouble(),
        );
      }

      await loadSavedPlaces();
    } catch (error) {
      debugPrint('FAVORITE error: $error');

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not update your favorites.'),
        ),
      );
    }
  }

  Future<void> toggleVoice() async {
    final messenger = ScaffoldMessenger.of(context);

    if (listening) {
      voiceTimer?.cancel();
      await voice.stop();

      if (mounted) {
        setState(() {
          listening = false;
        });
      }
      return;
    }

    voice.onStatus = (status) {
      if (mounted && (status == 'done' || status == 'notListening')) {
        setState(() {
          listening = false;
        });
      }
    };

    voice.onError = (error) {
      if (!mounted) return;

      setState(() {
        listening = false;
      });

      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text("I couldn't hear you ($error). Try again.")),
      );
    };

    final ready = await voice.init();

    if (!mounted) return;

    if (!ready) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Voice search is not available. Allow the microphone, and check '
            'that Google speech services are installed.',
          ),
        ),
      );
      return;
    }

    searchFocus.unfocus();
    searchController.clear();

    setState(() {
      listening = true;
    });

    try {
      await voice.listen(
        language: voiceLanguage,
        onText: (text, isFinal) {
          if (!mounted || !listening) return;

          // Show the words in the search box while the user talks.
          searchController.text = text;

          voiceTimer?.cancel();

          if (text.trim().isEmpty) return;

          if (isFinal) {
            submitVoice(text);
            return;
          }

          // Every new word restarts the timer. When no new words arrive for
          // 1 second, the user has finished talking: run the search.
          voiceTimer = Timer(
            const Duration(seconds: 1),
            () => submitVoice(text),
          );
        },
      );
    } catch (error) {
      debugPrint('VOICE error: $error');

      if (mounted) {
        setState(() {
          listening = false;
        });
      }
    }
  }

  void submitVoice(String text) {
    if (!listening) return; // already submitted

    voiceTimer?.cancel();
    voice.stop();

    setState(() {
      listening = false;
    });

    handleSearch(text);
  }

  Future<void> loadVoiceLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('voice_language');

      if (saved != null && mounted) {
        setState(() {
          voiceLanguage = saved;
        });
      }
    } catch (_) {}
  }

  String get voiceLanguageLabel {
    switch (voiceLanguage) {
      case 'en':
        return 'EN';
      case 'ar':
        return 'AR';
      case 'fr':
        return 'FR';
      default:
        return 'AUTO';
    }
  }

  Future<void> chooseVoiceLanguage() async {
    const options = {
      'system': 'Phone language',
      'en': 'English',
      'ar': 'العربية (Arabic)',
      'fr': 'Français',
    };

    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Voice search language',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            for (final entry in options.entries)
              ListTile(
                leading: Icon(
                  voiceLanguage == entry.key
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(entry.value),
                onTap: () => Navigator.pop(sheetContext, entry.key),
              ),
          ],
        ),
      ),
    );

    if (chosen == null || !mounted) return;

    setState(() {
      voiceLanguage = chosen;
    });

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('voice_language', chosen);
    } catch (_) {}

    // Tell the user what the phone will really listen for.
    await voice.init();

    if (!mounted) return;

    final locale = voice.localeFor(chosen);
    final text = chosen == 'system'
        ? 'Voice language: your phone language.'
        : voice.isInstalled(chosen)
            ? 'Voice language set ($locale).'
            : 'This phone does not list that language ($locale). In the '
                'Google app: Settings > Voice > Languages, add it, then try again.';

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void pickSearch(String text) {
    searchFocus.unfocus();
    handleSearch(text);
  }

  // ---------------------------------------------------------------------
  // Data loading
  // ---------------------------------------------------------------------

  Future<void> loadVehicle() async {
    final user = Supabase.instance.client.auth.currentUser;

    if (user == null) {
      return;
    }

    try {
      final vehicle = await Supabase.instance.client
          .from('vehicles')
          .select('fuel_consumption, fuel_price')
          .eq('user_id', user.id)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      if (vehicle == null || !mounted) {
        return;
      }

      setState(() {
        fuelConsumption = (vehicle['fuel_consumption'] as num).toDouble();
        fuelPrice = (vehicle['fuel_price'] as num).toDouble();
      });

      // Refresh fuel numbers if a route is already on screen.
      applyRouteMode();
    } catch (error) {
      debugPrint('Error loading vehicle: $error');
    }
  }

  Future<void> loadLocations() async {
    try {
      final data = await locationService.getLocations();

      if (!mounted) return;

      setState(() {
        locations = data;
        isLoading = false;
      });
    } catch (error) {
      debugPrint('Error loading locations: $error');

      if (!mounted) return;

      setState(() {
        isLoading = false;
      });
    }
  }

  bool isInServiceArea(LatLng p) =>
      p.latitude >= 34.15 &&
      p.latitude <= 34.55 &&
      p.longitude >= 35.55 &&
      p.longitude <= 36.15;

  Future<void> getUserLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      final position = await Geolocator.getCurrentPosition();

      if (!mounted) return;

      final gps = LatLng(position.latitude, position.longitude);

      if (isInServiceArea(gps)) {
        setState(() {
          gpsPoint = gps;
          gpsLabel = 'My location';

          if (startFollowsGps) {
            startPoint = gps;
            startLabel = gpsLabel;
          }
        });
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'You are outside the service area, so Tripoli is your default '
              'start. You can pick another start when you navigate.',
            ),
          ),
        );
      }
    } catch (error) {
      debugPrint('LOCATION error: $error');
    }
  }

  // ---------------------------------------------------------------------
  // Routing
  // ---------------------------------------------------------------------

  LatLng pointOf(Map<String, dynamic> place) => LatLng(
        (place['latitude'] as num).toDouble(),
        (place['longitude'] as num).toDouble(),
      );

  void applyRouteMode() {
    if (availableRoutes.isEmpty) {
      return;
    }

    final bestRoute = scoring.chooseBest(availableRoutes, routeMode);

    setState(() {
      routePoints = List<LatLng>.from(bestRoute['points']);
      routeStats = scoring.statsFor(bestRoute);
      routeIncidents =
          List<RoadIncident>.from(bestRoute['incidents'] ?? <RoadIncident>[]);
      routeDelayMin = ((bestRoute['delaySeconds'] as num?) ?? 0) / 60;
    });
  }

  void fitRoute() {
    if (routePoints.length < 2) {
      return;
    }

    try {
      mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(routePoints),
          padding: const EdgeInsets.fromLTRB(40, 170, 40, 120),
          maxZoom: 16,
        ),
      );
    } catch (error) {
      debugPrint('FIT error: $error');
    }
  }

  Future<void> navigateTo(Map<String, dynamic> place) async {
    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      selectedDestination = place;
      availableRoutes = [];
      routePoints = [];
      routeStats = null;
      isRouting = true;
      tripLogged = false;
    });

    try {
      final routes = await routingService.getRoutes(
        start: startPoint,
        destination: pointOf(place),
      );

      if (!mounted) return;

      // Take the newest road reports into account before scoring.
      try {
        incidents = await IncidentService.loadActive();
      } catch (error) {
        debugPrint('INCIDENTS (route) error: $error');
      }

      IncidentService.applyToRoutes(routes, incidents);

      if (!mounted) return;

      setState(() {
        availableRoutes = routes;
        isRouting = false;
      });

      applyRouteMode();
      fitRoute();
    } catch (error) {
      debugPrint('ROUTE error: $error');

      if (!mounted) return;

      setState(() {
        isRouting = false;
        selectedDestination = null;
      });

      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Could not get a route. Check your connection and try again.',
          ),
        ),
      );
    }
  }

  /// The user pressed Start: remember the trip.
  Future<void> startTrip() async {
    final destination = selectedDestination;
    final stats = routeStats;

    if (destination == null || stats == null) {
      return;
    }

    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      tripLogged = true;
    });

    final saved = await TripLogService.log(
      start: startPoint,
      destination: pointOf(destination),
      destinationName: (destination['name'] ?? 'Destination').toString(),
      destinationCategory: destination['category']?.toString(),
      mode: routeMode,
      distanceKm: stats.distanceKm,
      durationMin: stats.durationMin,
      fuelLiters: stats.fuelLiters,
      cost: stats.cost,
    );

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          saved
              ? 'Trip started. Drive safe! It is saved in your trip history.'
              : 'Trip started (it could not be saved to your history).',
        ),
      ),
    );
  }

  void closeTrip() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    setState(() {
      selectedDestination = null;
      availableRoutes = [];
      routePoints = [];
      routeStats = null;
      isRouting = false;
    });
  }

  /// Asks where the trip should start, then routes to [place].
  Future<void> beginTrip(Map<String, dynamic> place) async {
    final messenger = ScaffoldMessenger.of(context);

    final choice = await showStartChooser(
      context,
      currentLabel: startFollowsGps ? null : startLabel,
    );

    if (!mounted || choice == null) {
      return;
    }

    switch (choice.type) {
      case StartChoiceType.keepCurrent:
        await navigateTo(place);
        return;

      case StartChoiceType.myLocation:
        setState(() {
          startPoint = gpsPoint;
          startLabel = gpsLabel;
          startFollowsGps = true;
        });
        await navigateTo(place);
        return;

      case StartChoiceType.pickOnMap:
        setState(() {
          pickingStart = true;
          pendingDestination = place;
        });
        return;

      case StartChoiceType.typed:
        final found = SearchService.findPlace(
          choice.text ?? '',
          locations,
          near: startPoint,
        );

        if (found == null) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text("I couldn't find that place. Try another name."),
            ),
          );
          await beginTrip(place);
          return;
        }

        setState(() {
          startPoint = pointOf(found);
          startLabel = (found['name'] ?? 'Chosen place').toString();
          startFollowsGps = false;
        });
        await navigateTo(place);
        return;
    }
  }

  // ---------------------------------------------------------------------
  // Map gestures
  // ---------------------------------------------------------------------

  void handleMapTap(TapPosition tapPosition, LatLng point) {
    // Close the keyboard and the search panel.
    searchFocus.unfocus();

    if (!pickingStart) {
      // Tapping empty map clears the category pins.
      if (activeCategory != null) {
        setState(() {
          activeCategory = null;
        });
      }
      return;
    }

    final destination = pendingDestination;

    setState(() {
      startPoint = point;
      startLabel = 'Point on map';
      startFollowsGps = false;
      pickingStart = false;
      pendingDestination = null;
    });

    if (destination != null) {
      navigateTo(destination);
    }
  }

  void handleMapLongPress(TapPosition tapPosition, LatLng point) {
    final messenger = ScaffoldMessenger.of(context);

    final Map<String, dynamic> pin = {
      'name': 'Dropped pin',
      'category': 'Custom point',
      'description': 'A point you chose on the map.',
      'address':
          '${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)}',
      'latitude': point.latitude,
      'longitude': point.longitude,
    };

    setState(() {
      droppedPin = pin;
    });

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Pin dropped. Want to go there?'),
        duration: const Duration(seconds: 8),
        action: SnackBarAction(
          label: 'GO THERE',
          onPressed: () {
            // Ignore it if the pin was removed in the meantime.
            if (identical(droppedPin, pin)) {
              beginTrip(pin);
            }
          },
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Sheets
  // ---------------------------------------------------------------------

  void showPlaceSheet(Map<String, dynamic> place) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final isFavorite = favoriteFor(place) != null;

            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          place['name'] ?? 'Unknown location',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      if (place['category'] != 'Saved place')
                      IconButton(
                        tooltip:
                            isFavorite ? 'Remove bookmark' : 'Bookmark this place',
                        onPressed: () async {
                          await toggleFavorite(place);
                          setSheetState(() {});
                        },
                        icon: Icon(
                          isFavorite ? Icons.star : Icons.star_border,
                          color: isFavorite ? Colors.amber : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text('Category: ${place['category'] ?? 'Unknown'}'),
                  const SizedBox(height: 8),
                  Text(place['description'] ?? 'No description available'),
                  const SizedBox(height: 8),
                  Text('Address: ${place['address'] ?? 'Not available'}'),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        beginTrip(place);
                      },
                      icon: const Icon(Icons.navigation),
                      label: const Text('Navigate Here'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Saves the dropped pin as a real place in the Supabase table.
  Future<void> savePin(Map<String, dynamic> pin) async {
    final messenger = ScaffoldMessenger.of(context);

    final result = await showAddPlaceDialog(context, categories);

    if (result == null || !mounted) {
      return;
    }

    try {
      await Supabase.instance.client.from('locations').insert({
        'name': result.name,
        'category': result.category,
        'description': 'Added from the app',
        'latitude': pin['latitude'],
        'longitude': pin['longitude'],
      });

      await loadLocations();

      if (!mounted) return;

      setState(() {
        droppedPin = null;
        activeCategory = result.category;
      });

      messenger.showSnackBar(
        SnackBar(content: Text('Saved "${result.name}".')),
      );
    } catch (error) {
      debugPrint('SAVE PLACE error: $error');

      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not save this place. Check the Supabase rule.'),
        ),
      );
    }
  }

  void showDroppedPinSheet(Map<String, dynamic> pin) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Dropped pin',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text('Location: ${pin['address']}'),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    beginTrip(pin);
                  },
                  icon: const Icon(Icons.navigation),
                  label: const Text('Go there'),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  saveToMyPlaces(pin);
                },
                icon: const Icon(Icons.bookmark_add_outlined),
                label: const Text('Save to my places'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  savePin(pin);
                },
                icon: const Icon(Icons.add_location_alt),
                label: const Text('Add to the map (for everyone)'),
              ),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  setState(() {
                    droppedPin = null;
                  });
                },
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remove pin'),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------
  // Search box (AI first, rules as a fallback)
  // ---------------------------------------------------------------------

  Future<void> handleSearch(String text) async {
    final messenger = ScaffoldMessenger.of(context);
    final query = text.trim();

    if (query.isEmpty) {
      return;
    }

    if (locations.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Places are still loading. Try again in a moment.'),
        ),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    searchController.clear();

    // 0) "take me home", "cheapest way to work", "grandma"...
    final savedMatch = SearchService.findPlace(
      query,
      savedPlaces.map((s) => s.toPlaceMap()).toList(),
      near: startPoint,
    );

    if (savedMatch != null) {
      final savedMode = QueryParser.parse(query, const []).mode;

      if (savedMode != null) {
        setState(() {
          routeMode = savedMode;
        });
      }

      SearchHistory.add(query).then((_) => loadRecentSearches());
      await navigateTo(savedMatch);
      return;
    }

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Asking the assistant...'),
        duration: Duration(seconds: 10),
      ),
    );

    // 1) Ask the AI what the user means (null if it is unavailable).
    final intent = await SearchService.ask(
      query,
      categories,
      places: locations
          .map((l) => (l['name'] ?? '').toString())
          .where((n) => n.trim().isNotEmpty)
          .toList(),
    );

    // 2) Decide: a place to go to, or a category to show.
    final outcome = SearchService.resolve(
      text: query,
      intent: intent,
      locations: locations,
      categories: categories,
      start: startPoint,
    );

    if (!mounted) return;

    messenger.hideCurrentSnackBar();

    final mode = outcome.mode;

    if (mode != null) {
      setState(() {
        routeMode = mode;
      });
    }

    final place = outcome.place;
    final category = outcome.category;

    // Remember searches that worked.
    if (place != null || category != null) {
      SearchHistory.add(query).then((_) => loadRecentSearches());
    }

    if (place != null) {
      await navigateTo(place);

      if (!mounted) return;

      if (routeStats != null && outcome.message != null) {
        messenger.showSnackBar(SnackBar(content: Text(outcome.message!)));
      }
      return;
    }

    if (category != null) {
      closeTrip();
      selectCategory(category);

      if (outcome.message != null) {
        messenger.showSnackBar(SnackBar(content: Text(outcome.message!)));
      }
      return;
    }

    // Not in our table: try OpenStreetMap (towns, villages, streets...).
    final lookup = (intent?.place ?? query).trim();
    final online = await SearchService.geocode(lookup);

    if (!mounted) return;

    if (online != null) {
      messenger.hideCurrentSnackBar();
      SearchHistory.add(query).then((_) => loadRecentSearches());
      await navigateTo(online);

      if (!mounted) return;

      messenger.showSnackBar(
        SnackBar(content: Text('Found on the map: ${online['name']}.')),
      );
      return;
    }

    final why = SearchService.lastError;

    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          "I couldn't understand that. Try a place name (Tripoli Citadel) "
          'or a kind of place (nearest pharmacy, cheapest way to a hospital).' +
              (kDebugMode
                  ? '\n\n${why != null ? 'AI problem: $why' : 'AI said: ${SearchService.lastAnswer ?? 'nothing'}'}'
                  : ''),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------

  Future<void> confirmLogout() async {
    final navigator = Navigator.of(context);

    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('Are you sure you want to log out?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );

    if (sure != true) {
      return;
    }

    await Supabase.instance.client.auth.signOut();

    if (!mounted) return;

    navigator.pushReplacementNamed('/login');
  }

  @override
  Widget build(BuildContext context) {
    final destination = selectedDestination;
    final pin = droppedPin;
    final stats = routeStats;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OptiRoutesNorth'),
        actions: [
          const ThemeToggleButton(),
          IconButton(
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const VehicleScreen(),
                ),
              );
              loadVehicle();
            },
            icon: const Icon(Icons.directions_car),
            tooltip: 'My Vehicle',
          ),
          IconButton(
            onPressed: confirmLogout,
            icon: const Icon(Icons.logout),
            tooltip: 'Log out',
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : Stack(
              children: [
                FlutterMap(
                  mapController: mapController,
                  options: mapOptions,
                  children: [
                    buildMapTiles(context),

                    if (routePoints.isNotEmpty)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: routePoints,
                            strokeWidth: 6,
                          ),
                        ],
                      ),

                    // The user's own saved places (Home, Work, family, stars)
                    if (savedPlaces.isNotEmpty)
                      MarkerLayer(
                        // Keep them upright when the map is rotated.
                        rotate: true,
                        markers: savedPlaces.map((saved) {
                          return Marker(
                            point: LatLng(saved.latitude, saved.longitude),
                            width: 36,
                            height: 36,
                            child: GestureDetector(
                              onTap: () => showPlaceSheet(saved.toPlaceMap()),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.deepPurple,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  SearchPanel.iconFor(saved.kind),
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                    // Places of the chosen category + trip destination (red pins)
                    MarkerLayer(
                      // Keep pins upright when the map is rotated.
                      rotate: true,
                      markers: visiblePlaces.map((location) {
                        return Marker(
                          point: pointOf(location),
                          width: 60,
                          height: 60,
                          alignment: Alignment.topCenter,
                          child: GestureDetector(
                            onTap: () => showPlaceSheet(location),
                            child: const Icon(
                              Icons.location_pin,
                              size: 50,
                              color: Colors.red,
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    // Dropped pin (orange)
                    if (pin != null)
                      MarkerLayer(
                        // Keep pins upright when the map is rotated.
                        rotate: true,
                        markers: [
                          Marker(
                            point: pointOf(pin),
                            width: 50,
                            height: 50,
                            alignment: Alignment.topCenter,
                            child: GestureDetector(
                              onTap: () => showDroppedPinSheet(pin),
                              child: const Icon(
                                Icons.location_on,
                                size: 45,
                                color: Colors.orange,
                              ),
                            ),
                          ),
                        ],
                      ),

                    // Road reports from other drivers
                    if (incidents.isNotEmpty)
                      MarkerLayer(
                        rotate: true,
                        markers: incidents.map((incident) {
                          return Marker(
                            point: incident.point,
                            width: 36,
                            height: 36,
                            child: GestureDetector(
                              onTap: () async {
                                final changed =
                                    await showIncidentSheet(context, incident);
                                if (changed) loadIncidents();
                              },
                              child: Container(
                                decoration: BoxDecoration(
                                  color: incident.info.color,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  incident.info.icon,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),

                    // Trip start (green)
                    MarkerLayer(
                      // Keep pins upright when the map is rotated.
                      rotate: true,
                      markers: [
                        Marker(
                          point: startPoint,
                          width: 50,
                          height: 50,
                          alignment: Alignment.topCenter,
                          child: const Icon(
                            Icons.location_on,
                            size: 45,
                            color: Colors.green,
                          ),
                        ),
                      ],
                    ),

                    buildMapAttribution(),
                  ],
                ),

                // Search box, category chips and the "pick your start" banner,
                // stacked in one column so they can never overlap.
                Positioned(
                  top: 8,
                  left: 0,
                  right: 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Card(
                          margin: EdgeInsets.zero,
                          elevation: 4,
                          child: TextField(
                            controller: searchController,
                            focusNode: searchFocus,
                            textInputAction: TextInputAction.search,
                            onSubmitted: handleSearch,
                            decoration: InputDecoration(
                              hint: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 400),
                                child: Text(
                                  listening
                                      ? 'Listening...'
                                      : hintExamples[hintIndex],
                                  key: ValueKey(listening ? -1 : hintIndex),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Tap to choose the voice language.
                                  InkWell(
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: chooseVoiceLanguage,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(12),
                                        border: Border.all(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                      child: Text(
                                        voiceLanguageLabel,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  InkResponse(
                                    onTap: toggleVoice,
                                    onLongPress: chooseVoiceLanguage,
                                    radius: 26,
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: Icon(
                                        listening
                                            ? Icons.mic
                                            : Icons.mic_none,
                                        color: listening ? Colors.red : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              border: InputBorder.none,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (searchFocus.hasFocus &&
                          searchController.text.isEmpty &&
                          !pickingStart)
                        SearchPanel(
                          recent: recentSearches,
                          examples: hintExamples,
                          onPick: pickSearch,
                          onRemove: (text) async {
                            await SearchHistory.remove(text);
                            loadRecentSearches();
                          },
                          onClear: () async {
                            await SearchHistory.clear();
                            loadRecentSearches();
                          },
                          saved: savedPlaces,
                          onPickSaved: pickSaved,
                          onLongPressSaved: confirmRemoveSaved,
                          onEmptyKind: explainEmptyKind,
                        )
                      else
                        CategoryBar(
                          categories: categories,
                          selected: activeCategory,
                          onSelected: selectCategory,
                        ),
                      if (pickingStart)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                          child: Card(
                            margin: EdgeInsets.zero,
                            color: Colors.green.shade50,
                            child: ListTile(
                              dense: true,
                              leading: const Icon(Icons.touch_app),
                              title: const Text('Tap the map to set your start'),
                              trailing: TextButton(
                                onPressed: () {
                                  setState(() {
                                    pickingStart = false;
                                    pendingDestination = null;
                                  });
                                },
                                child: const Text('Cancel'),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // Slim trip panel (tap it to expand)
                if (destination != null)
                  Positioned(
                    left: 12,
                    right: 84,
                    bottom: 12,
                    child: TripPanel(
                      destinationName:
                          (destination['name'] ?? 'Destination').toString(),
                      fromLabel: startLabel,
                      routeMode: routeMode,
                      isLoading: isRouting,
                      distanceKm: stats?.distanceKm,
                      durationMin: stats?.durationMin,
                      fuelLiters: stats?.fuelLiters,
                      cost: stats?.cost,
                      warning: incidentWarning,
                      modeStats: modeStats.isEmpty ? null : modeStats,
                      canStart: stats != null && !isRouting && !tripLogged,
                      onStart: startTrip,
                      onModeChanged: (mode) {
                        setState(() {
                          routeMode = mode;
                          tripLogged = false;
                        });
                        applyRouteMode();
                      },
                      onChangeStart: () => beginTrip(destination),
                      onClose: closeTrip,
                    ),
                  ),

                // Side buttons
                Positioned(
                  right: 12,
                  bottom: 12,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (pin != null) ...[
                        FloatingActionButton.small(
                          heroTag: 'dropped-pin',
                          tooltip: 'Go to my dropped pin',
                          backgroundColor: Colors.orange,
                          onPressed: () => beginTrip(pin),
                          child: const Icon(Icons.flag),
                        ),
                        const SizedBox(height: 12),
                      ],
                      FloatingActionButton.small(
                        heroTag: 'report',
                        tooltip: 'Report a road problem',
                        backgroundColor: Colors.red.shade400,
                        foregroundColor: Colors.white,
                        onPressed: () async {
                          final sent = await showReportSheet(
                            context,
                            myPoint: gpsPoint,
                            pinPoint: pin == null ? null : pointOf(pin),
                          );
                          if (sent) loadIncidents();
                        },
                        child: const Icon(Icons.add_alert),
                      ),
                      const SizedBox(height: 12),
                      FloatingActionButton(
                        heroTag: 'locate',
                        tooltip: 'Show my start point',
                        onPressed: () {
                          mapController.move(startPoint, 14);
                        },
                        child: const Icon(Icons.my_location),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// Map projection that doesn't repeat the world sideways.
/// The app only shows northern Lebanon, so repeating is not needed.
class Epsg3857NoRepeat extends Epsg3857 {
  const Epsg3857NoRepeat();

  @override
  bool get replicatesWorldLongitude => false;
}
