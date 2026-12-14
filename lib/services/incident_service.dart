import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// How each kind of report looks and how many minutes it delays a driver.
/// (Delay is for severity 2; severity 1 = half, severity 3 = one and a half.)
class IncidentType {
  const IncidentType(this.label, this.icon, this.color, this.baseDelayMin);

  final String label;
  final IconData icon;
  final Color color;
  final double baseDelayMin;
}

const Map<String, IncidentType> incidentTypes = {
  'traffic': IncidentType('Heavy traffic', Icons.traffic, Colors.orange, 8),
  'accident': IncidentType('Accident', Icons.car_crash, Colors.red, 12),
  'roadblock': IncidentType('Roadblock', Icons.block, Colors.deepOrange, 20),
  'flood': IncidentType('Flooding', Icons.water_drop, Colors.blue, 15),
  'roadworks':
      IncidentType('Road works', Icons.construction, Colors.brown, 6),
  'hazard': IncidentType('Hazard', Icons.warning_amber, Colors.purple, 4),
};

class RoadIncident {
  RoadIncident({
    required this.id,
    required this.type,
    required this.severity,
    required this.point,
    required this.createdAt,
    required this.expiresAt,
    this.note,
    this.userId,
  });

  final String id;
  final String type;
  final int severity;
  final LatLng point;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? note;
  final String? userId;

  factory RoadIncident.fromMap(Map<String, dynamic> map) {
    return RoadIncident(
      id: map['id'].toString(),
      type: (map['type'] ?? 'hazard').toString(),
      severity: (map['severity'] as num?)?.toInt() ?? 2,
      point: LatLng(
        (map['latitude'] as num).toDouble(),
        (map['longitude'] as num).toDouble(),
      ),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
      expiresAt: DateTime.parse(map['expires_at'].toString()).toLocal(),
      note: map['note']?.toString(),
      userId: map['user_id']?.toString(),
    );
  }

  IncidentType get info =>
      incidentTypes[type] ?? incidentTypes['hazard']!;

  double get delayMinutes => info.baseDelayMin * (severity / 2);

  bool get isMine =>
      userId != null &&
      userId == Supabase.instance.client.auth.currentUser?.id;

  String get severityLabel =>
      severity == 1 ? 'Light' : (severity == 3 ? 'Heavy' : 'Medium');

  String get ageText {
    final minutes = DateTime.now().difference(createdAt).inMinutes;
    if (minutes < 1) return 'just now';
    if (minutes < 60) return '$minutes min ago';
    return '${minutes ~/ 60} h ${minutes % 60} min ago';
  }
}

class IncidentService {
  /// A report this close to the route counts as "on the route".
  static const double routeDistanceMeters = 150;

  /// Reports that are still active (not expired).
  static Future<List<RoadIncident>> loadActive() async {
    final rows = await Supabase.instance.client
        .from('road_incidents')
        .select()
        .gt('expires_at', DateTime.now().toUtc().toIso8601String())
        .order('created_at', ascending: false)
        .limit(200);

    return (rows as List)
        .map((row) => RoadIncident.fromMap(Map<String, dynamic>.from(row)))
        .toList();
  }

  static Future<void> report({
    required String type,
    required int severity,
    required LatLng point,
    String? note,
  }) async {
    final cleanNote = (note ?? '').trim();

    await Supabase.instance.client.from('road_incidents').insert({
      'type': type,
      'severity': severity,
      'latitude': point.latitude,
      'longitude': point.longitude,
      'note': cleanNote.isEmpty ? null : cleanNote,
    });
  }

  /// +1 = "still there", -1 = "it's gone".
  static Future<void> vote(String incidentId, int vote) async {
    await Supabase.instance.client.from('incident_votes').insert({
      'incident_id': incidentId,
      'vote': vote,
    });
  }

  static Future<void> delete(String incidentId) async {
    await Supabase.instance.client
        .from('road_incidents')
        .delete()
        .eq('id', incidentId);
  }

  /// Adds the delay of every report near a route to that route's duration.
  /// A longer duration means a lower average speed, so the fuel estimate
  /// goes up too. The three modes then react without any other change.
  /// Safe to call again with fresh reports: it starts from baseDuration.
  static void applyToRoutes(
    List<Map<String, dynamic>> routes,
    List<RoadIncident> incidents,
  ) {
    for (final route in routes) {
      final base = (route['baseDuration'] as num?)?.toDouble() ??
          (route['duration'] as num).toDouble();

      route['baseDuration'] = base;

      final points = route['points'] as List<LatLng>;
      final hits = <RoadIncident>[];
      var delaySeconds = 0.0;

      for (final incident in incidents) {
        if (_distanceToRoute(incident.point, points) <= routeDistanceMeters) {
          hits.add(incident);
          delaySeconds += incident.delayMinutes * 60;
        }
      }

      // Never add more than 90 minutes in total.
      delaySeconds = math.min(delaySeconds, 90 * 60);

      route['incidents'] = hits;
      route['delaySeconds'] = delaySeconds;
      route['duration'] = base + delaySeconds;
    }
  }

  /// Shortest distance in meters from a point to a route line.
  static double _distanceToRoute(LatLng p, List<LatLng> line) {
    if (line.length < 2) return double.infinity;

    const metersPerDegreeLat = 111320.0;
    final metersPerDegreeLng =
        111320.0 * math.cos(p.latitude * math.pi / 180);

    var best = double.infinity;

    for (var i = 0; i < line.length - 1; i++) {
      final ax = (line[i].longitude - p.longitude) * metersPerDegreeLng;
      final ay = (line[i].latitude - p.latitude) * metersPerDegreeLat;
      final bx = (line[i + 1].longitude - p.longitude) * metersPerDegreeLng;
      final by = (line[i + 1].latitude - p.latitude) * metersPerDegreeLat;

      final dx = bx - ax;
      final dy = by - ay;
      final lengthSquared = dx * dx + dy * dy;

      var t = lengthSquared == 0 ? 0.0 : (-ax * dx - ay * dy) / lengthSquared;
      t = t.clamp(0.0, 1.0).toDouble();

      final cx = ax + t * dx;
      final cy = ay + t * dy;
      final distance = math.sqrt(cx * cx + cy * cy);

      if (distance < best) best = distance;
    }

    return best;
  }
}
