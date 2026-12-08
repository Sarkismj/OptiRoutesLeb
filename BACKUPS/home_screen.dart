import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/location_service.dart';
import '../services/route_scoring.dart';
import '../services/routing_service.dart';
import '../services/search_service.dart';
import '../widgets/add_place_dialog.dart';
import '../widgets/category_bar.dart';
import '../widgets/start_chooser.dart';
import '../widgets/theme_toggle_button.dart';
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
        const LatLng(34.15, 35.55), // Southwest
        const LatLng(34.55, 36.15), // Northeast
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
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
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
    });

    try {
      final routes = await routingService.getRoutes(
        start: startPoint,
        destination: pointOf(place),
      );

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
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                place['name'] ?? 'Unknown location',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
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
                  savePin(pin);
                },
                icon: const Icon(Icons.add_location_alt),
                label: const Text('Save as a place'),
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

    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Asking the assistant...'),
        duration: Duration(seconds: 10),
      ),
    );

    // 1) Ask the AI what the user means (null if it is unavailable).
    final intent = await SearchService.ask(query, categories);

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

    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          "I couldn't understand that. Try a place name (Tripoli Citadel) "
          'or a kind of place (nearest pharmacy, cheapest way to a hospital).',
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

  /// Map tiles, inverted in dark mode.
  Widget buildTiles(BuildContext context) {
    final tiles = TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'com.example.opti_routes_leb',
    );

    return Theme.of(context).brightness == Brightness.dark
        ? darkModeTilesContainerBuilder(context, tiles)
        : tiles;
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
                    buildTiles(context),

                    if (routePoints.isNotEmpty)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: routePoints,
                            strokeWidth: 6,
                          ),
                        ],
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
                            textInputAction: TextInputAction.search,
                            onSubmitted: handleSearch,
                            decoration: const InputDecoration(
                              hintText:
                                  'Where to? e.g. cheapest way to the Citadel',
                              prefixIcon: Icon(Icons.search),
                              border: InputBorder.none,
                              contentPadding:
                                  EdgeInsets.symmetric(vertical: 14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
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
                      modeStats: modeStats.isEmpty ? null : modeStats,
                      onModeChanged: (mode) {
                        setState(() {
                          routeMode = mode;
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
