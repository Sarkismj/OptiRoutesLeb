import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Saves every trip the user starts, to learn his habits later
/// (frequent places, home/work, favourite route mode...).
class TripLogService {
  /// Returns true if the trip was saved.
  static Future<bool> log({
    required LatLng start,
    required LatLng destination,
    required String destinationName,
    required String? destinationCategory,
    required String mode,
    required double distanceKm,
    required double durationMin,
    double? fuelLiters,
    double? cost,
  }) async {
    try {
      await Supabase.instance.client.from('trips').insert({
        'start_lat': start.latitude,
        'start_lng': start.longitude,
        'dest_lat': destination.latitude,
        'dest_lng': destination.longitude,
        'dest_name': destinationName,
        'dest_category': destinationCategory,
        'mode': mode,
        'distance_km': distanceKm,
        'duration_min': durationMin,
        'fuel_liters': fuelLiters,
        'cost': cost,
      });

      return true;
    } catch (error) {
      debugPrint('TRIP LOG error: $error');
      return false;
    }
  }
}
