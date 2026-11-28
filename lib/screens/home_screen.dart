import '../services/routing_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'vehicle_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/location_service.dart';
import '../services/route_scoring.dart';
import '../services/query_parser.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final LocationService locationService = LocationService();
  final MapController mapController = MapController();
  final RoutingService routingService = RoutingService();

    // Start point (Tripoli) used when GPS is outside the service area.
    // Had to make a starting point since I'm developing from Africa
  static const LatLng defaultStart = LatLng(34.4367, 35.8497);

  bool isInServiceArea(LatLng p) =>
      p.latitude >= 34.15 &&
      p.latitude <= 34.55 &&
      p.longitude >= 35.55 &&
      p.longitude <= 36.15;


  List<Map<String, dynamic>> locations = [];
  bool isLoading = true;
  //LatLng? userLocation;
  LatLng? userLocation = defaultStart;
  Map<String, dynamic>? selectedDestination;
  List<LatLng> routePoints = [];
  List<Map<String, dynamic>> availableRoutes = [];
  String routeMode = 'Balanced';

  double? routeDistance;
  double? routeDuration;
  double? fuelConsumption;
  double? fuelPrice;

  RouteStats? routeStats;
  RouteScoring get scoring =>
      RouteScoring(fuelConsumption: fuelConsumption, fuelPrice: fuelPrice);

  @override
  void initState() {
    super.initState();
    loadLocations();
    getUserLocation();
    loadVehicle();
  }

  Future<void> loadVehicle() async {
    final user = Supabase.instance.client.auth.currentUser;

    if (user == null) {
      return;
    }

    final vehicle = await Supabase.instance.client
        .from('vehicles')
        .select('fuel_consumption, fuel_price')
        .eq('user_id', user.id)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();

    if (vehicle == null) {
      return;
    }

    print('Vehicle loaded: $vehicle');

    setState(() {
      fuelConsumption =
          (vehicle['fuel_consumption'] as num).toDouble();

      fuelPrice =
          (vehicle['fuel_price'] as num).toDouble();
    });
  }

  Future<void> loadLocations() async {
    try {
      final data = await locationService.getLocations();

      setState(() {
        locations = data;
        isLoading = false;
      });
    } catch (error) {
      print('Error loading locations: $error');

      setState(() {
        isLoading = false;
      });
    }
  }

  Future<void> getUserLocation() async {
    print('LOCATION: Starting...');

    bool serviceEnabled;
    LocationPermission permission;

    serviceEnabled = await Geolocator.isLocationServiceEnabled();

    print('LOCATION: Service enabled = $serviceEnabled');

    if (!serviceEnabled) {
      print('LOCATION: Location service is OFF');
      return;
    }

    permission = await Geolocator.checkPermission();

    print('LOCATION: Permission = $permission');

    if (permission == LocationPermission.denied) {
      print('LOCATION: Requesting permission...');

      permission = await Geolocator.requestPermission();

      print('LOCATION: Permission after request = $permission');

      if (permission == LocationPermission.denied) {
        print('LOCATION: Permission DENIED');
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      print('LOCATION: Permission DENIED FOREVER');
      return;
    }

    print('LOCATION: Getting GPS position...');

    final position = await Geolocator.getCurrentPosition();

    print(
      'LOCATION SUCCESS: ${position.latitude}, ${position.longitude}',
    );

    if (!mounted) return;

    final gps = LatLng(position.latitude, position.longitude);

    if (isInServiceArea(gps)) {
      setState(() {
        userLocation = gps;
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Outside the service area. Using Tripoli as your start point. '
            'Long-press the map to move it.',
          ),
        ),
      );
    }
  }




void applyRouteMode() {
  if (availableRoutes.isEmpty) {
    return;
  }

  final bestRoute = scoring.chooseBest(availableRoutes, routeMode);

  setState(() {
    routePoints = List<LatLng>.from(bestRoute['points']);
    routeDistance = (bestRoute['distance'] as num).toDouble();
    routeDuration = (bestRoute['duration'] as num).toDouble();
    routeStats = scoring.statsFor(bestRoute);
  });

  debugPrint(
    'ROUTE points=${routePoints.length} '
    'first=${routePoints.isEmpty ? '-' : routePoints.first} '
    'last=${routePoints.isEmpty ? '-' : routePoints.last} '
    'start=$userLocation',
  );  
}


  @override
  Future<void> navigateTo(Map<String, dynamic> location) async {
    final messenger = ScaffoldMessenger.of(context);

    setState(() {
      selectedDestination = location;
      availableRoutes = [];
      routePoints = [];
      routeDistance = null;
      routeDuration = null;
      routeStats = null;
    });

    if (userLocation == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Still finding your location. Make sure GPS is on and try again.',
          ),
        ),
      );
      return;
    }

    final destination = LatLng(
      (location['latitude'] as num).toDouble(),
      (location['longitude'] as num).toDouble(),
    );

    try {
      final routes = await routingService.getRoutes(
        start: userLocation!,
        destination: destination,
      );

      if (!mounted) return;

      setState(() {
        availableRoutes = routes;
      });

      applyRouteMode();
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Route error: $error')),
      );
    }
  }

  Future<void> handleSearch(String text) async {
    final messenger = ScaffoldMessenger.of(context);

    if (text.trim().isEmpty) {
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

    messenger.showSnackBar(
      const SnackBar(
        content: Text('Asking the assistant...'),
        duration: Duration(seconds: 10),
      ),
    );

    Map<String, dynamic>? location;
    String? mode;
    String? reply;

    // 1) Ask the AI (Supabase Edge Function -> Gemini).
    try {
      final names =
          locations.map((l) => l['name']).whereType<String>().toList();

      final response = await Supabase.instance.client.functions.invoke(
        'route-assistant',
        body: {'text': text, 'places': names},
      );

      final data = response.data;

      if (data is Map) {
        final destination = data['destination'];
        if (destination is String) {
          for (final l in locations) {
            if (l['name'] == destination) {
              location = l;
              break;
            }
          }
        }

        final aiMode = data['mode'];
        const validModes = ['Fastest', 'Cheapest', 'Balanced'];
        if (aiMode is String && validModes.contains(aiMode)) {
          mode = aiMode;
        }

        final aiReply = data['reply'];
        if (aiReply is String && aiReply.isNotEmpty) {
          reply = aiReply;
        }
      }
    } catch (_) {
      // AI unavailable (offline, free limit reached...): use the rules below.
    }

    // 2) Fallback: the rule-based parser from Step A.
    if (location == null) {
      final result = QueryParser.parse(text, locations);
      location = result.location;
      mode ??= result.mode;
      reply = null;
    }

    if (!mounted) return;

    messenger.hideCurrentSnackBar();

    final target = location;

    if (target == null) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            "I couldn't find that place. Try its name, for example: cheapest way to the Citadel.",
          ),
        ),
      );
      return;
    }

    final chosenMode = mode;
    if (chosenMode != null) {
      setState(() {
        routeMode = chosenMode;
      });
    }

    navigateTo(target);

    if (reply != null) {
      messenger.showSnackBar(SnackBar(content: Text(reply)));
    }
  }

  void handleMapLongPress(TapPosition tapPosition, LatLng point) {
    setState(() {
      userLocation = point;
    });

    if (selectedDestination != null) {
      navigateTo(selectedDestination!);
    }
  }  

  Widget build(BuildContext context) {
    final double? estimatedFuel = routeStats?.fuelLiters;
    final double? estimatedFuelCost = routeStats?.cost;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OptiRoutesNorth'),

        actions: [
          IconButton(
            onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const VehicleScreen()),
            );
            loadVehicle();
          },
            icon: const Icon(Icons.directions_car),
            tooltip: 'My Vehicle',
          ),

          IconButton(
            onPressed: () async {
              await Supabase.instance.client.auth.signOut();
              if (!mounted) return;
              Navigator.pushReplacementNamed(context, '/login');
            },
            icon: const Icon(Icons.logout),
            tooltip: 'Log out',
          ),
        ],
      ),

      body: isLoading
          ? const Center(
              child: CircularProgressIndicator(),
            )
          : Stack(
              children: [
                FlutterMap(
                  mapController: mapController,

                  options: MapOptions(
                    initialCenter: const LatLng(34.4367, 35.8497),
                    initialZoom: 11,

                    crs: const Epsg3857NoRepeat(),

                    minZoom: 10,
                    maxZoom: 18,

                    onLongPress: handleMapLongPress,                    


                    cameraConstraint: CameraConstraint.contain(
                      bounds: LatLngBounds(
                        const LatLng(34.15, 35.55), // Southwest
                        const LatLng(34.55, 36.15), // Northeast
                      ),
                    ),
                  ),

                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName:
                          'com.example.opti_routes_leb',
                    ),

                    if (routePoints.isNotEmpty)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: routePoints,
                            strokeWidth: 6,
                          ),
                        ],
                      ),
                    // Supabase locations
                    MarkerLayer(
                      markers: locations.map((location) {
                        final latitude =
                            (location['latitude'] as num).toDouble();

                        final longitude =
                            (location['longitude'] as num).toDouble();

                        return Marker(
                          point: LatLng(
                            latitude,
                            longitude,
                          ),
                          width: 60,
                          height: 60,

                          child: GestureDetector(
                            onTap: () {
                              showModalBottomSheet(
                                context: context,
                                builder: (context) {
                                  return Padding(
                                    padding:
                                        const EdgeInsets.all(20),

                                    child: Column(
                                      mainAxisSize:
                                          MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,

                                      children: [
                                        Text(
                                          location['name'] ??
                                              'Unknown location',
                                          style:
                                              const TextStyle(
                                            fontSize: 22,
                                            fontWeight:
                                                FontWeight.bold,
                                          ),
                                        ),

                                        const SizedBox(height: 8),

                                        Text(
                                          'Category: '
                                          '${location['category'] ?? 'Unknown'}',
                                        ),

                                        const SizedBox(height: 8),

                                        Text(
                                          location['description'] ??
                                              'No description available',
                                        ),

                                        const SizedBox(height: 8),

                                        Text(
                                          'Address: '
                                          '${location['address'] ?? 'Not available'}',
                                        ),
                                        
                                        const SizedBox(height: 20),

                                          SizedBox(
                                            width: double.infinity,
                                            child: ElevatedButton.icon(
                                              onPressed: () {
                                                Navigator.pop(context);
                                                navigateTo(location);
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

                            child: const Icon(
                              Icons.location_pin,
                              size: 50,
                              color: Colors.red,
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    // User's current location
                                        // User's start point
                    if (userLocation != null)
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: userLocation!,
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
                if (selectedDestination != null)
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: 100,
                    child: Card(
                      elevation: 6,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.location_on,
                              size: 32,
                            ),

                            const SizedBox(width: 12),

                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Destination',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),

                                  const SizedBox(height: 4),

                                  Text(
                                    selectedDestination!['name'] ??
                                        'Unknown location',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),

                                  Text(
                                    selectedDestination!['category'] ??
                                        'Unknown category',
                                  ),
                                  if (routeDistance != null && routeDuration != null) ...[
                                    const SizedBox(height: 12),

                                    const SizedBox(height: 12),
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          ChoiceChip(
                                            label: const Text('⚡ Fastest'),
                                            selected: routeMode == 'Fastest',
                                            onSelected: (_) {
                                              setState(() {
                                                routeMode = 'Fastest';
                                              });

                                              applyRouteMode();
                                            },
                                          ),

                                          const SizedBox(width: 8),

                                          ChoiceChip(
                                            label: const Text('⛽ Cheapest'),
                                            selected: routeMode == 'Cheapest',
                                            onSelected: (_) {
                                              setState(() {
                                                routeMode = 'Cheapest';
                                              });

                                              applyRouteMode();
                                            },
                                          ),

                                          const SizedBox(width: 8),

                                          ChoiceChip(
                                            label: const Text('⚖️ Balanced'),
                                            selected: routeMode == 'Balanced',
                                            onSelected: (_) {
                                              setState(() {
                                                routeMode = 'Balanced';
                                              });

                                              applyRouteMode();
                                            },
                                          ),
                                        ],
                                      ),
                                    ),

                                    Text(
                                      '${(routeDistance! / 1000).toStringAsFixed(1)} km',
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),

                                    Text(
                                      '~${(routeDuration! / 60).round()} min',
                                      style: const TextStyle(
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                  if (estimatedFuel != null && estimatedFuelCost != null) ...[
                                    const SizedBox(height: 8),

                                     Text(
                                      '⛽ Estimated fuel: '
                                      '${estimatedFuel.toStringAsFixed(2)} L',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '💰 Estimated fuel cost: '
                                      '\$${estimatedFuelCost.toStringAsFixed(2)}',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),

                            IconButton(
                              onPressed: () {
                                setState(() {
                                  selectedDestination = null;
                                  availableRoutes = [];
                                  routePoints = [];
                                  routeDistance = null;
                                  routeDuration = null;
                                  routeStats = null;
                                });
                              },
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Card(
                    elevation: 4,
                    child: TextField(
                      textInputAction: TextInputAction.search,
                      onSubmitted: handleSearch,
                      decoration: const InputDecoration(
                        hintText: 'Where to? e.g. cheapest way to the Citadel',
                        prefixIcon: Icon(Icons.search),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ),                

                // Locate Me button
                Positioned(
                  right: 20,
                  bottom: 20,
                  child: FloatingActionButton(
                    onPressed: () {
                      if (userLocation != null) {
                        mapController.move(
                          userLocation!,
                          14,
                        );
                      }
                    },
                    child: const Icon(
                      Icons.my_location,
                    ),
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