import 'dart:math' as math;

/// Numbers for one route option.
class RouteStats {
  const RouteStats({
    required this.distanceKm,
    required this.durationMin,
    required this.avgSpeedKmh,
    required this.fuelIndex,
    this.fuelLiters,
    this.cost,
  });

  final double distanceKm;
  final double durationMin;
  final double avgSpeedKmh;

  /// Distance weighted by how fuel-efficient the average speed is.
  /// Used to compare routes, so it works even without vehicle data.
  final double fuelIndex;

  /// Real estimates, available once a vehicle is saved.
  final double? fuelLiters;
  final double? cost;
}

/// Simplified U-shaped fuel curve: stop-and-go and very high speeds burn more
/// fuel per km than steady mid-speed driving.
/// Each entry is [average speed in km/h, consumption multiplier].
const List<List<double>> _speedCurve = [
  [10.0, 1.8],
  [20.0, 1.4],
  [30.0, 1.2],
  [50.0, 1.0],
  [70.0, 0.92],
  [90.0, 0.95],
  [110.0, 1.12],
  [130.0, 1.35],
];

double speedFactor(double kmh) {
  if (kmh <= _speedCurve.first[0]) return _speedCurve.first[1];
  if (kmh >= _speedCurve.last[0]) return _speedCurve.last[1];

  for (var i = 0; i < _speedCurve.length - 1; i++) {
    final a = _speedCurve[i];
    final b = _speedCurve[i + 1];
    if (kmh <= b[0]) {
      final t = (kmh - a[0]) / (b[0] - a[0]);
      return a[1] + t * (b[1] - a[1]);
    }
  }
  return _speedCurve.last[1];
}

double _norm(double v, double min, double max) =>
    max == min ? 0.0 : (v - min) / (max - min);

class RouteScoring {
  const RouteScoring({this.fuelConsumption, this.fuelPrice});

  /// Liters per 100 km, as entered on the vehicle screen.
  final double? fuelConsumption;
  final double? fuelPrice;

  RouteStats statsFor(Map<String, dynamic> route) {
    final distanceKm = (route['distance'] as num).toDouble() / 1000;
    final durationMin = (route['duration'] as num).toDouble() / 60;
    final avgSpeedKmh =
        durationMin > 0 ? distanceKm / (durationMin / 60) : 0.0;

    final fuelIndex = distanceKm * speedFactor(avgSpeedKmh);

    double? fuelLiters;
    double? cost;
    if (fuelConsumption != null && fuelPrice != null) {
      fuelLiters = fuelIndex * fuelConsumption! / 100;
      cost = fuelLiters * fuelPrice!;
    }

    return RouteStats(
      distanceKm: distanceKm,
      durationMin: durationMin,
      avgSpeedKmh: avgSpeedKmh,
      fuelIndex: fuelIndex,
      fuelLiters: fuelLiters,
      cost: cost,
    );
  }

  Map<String, dynamic> chooseBest(
    List<Map<String, dynamic>> routes,
    String mode,
  ) {
    if (routes.isEmpty) {
      throw Exception('No routes available.');
    }

    final stats = routes.map(statsFor).toList();

    final minTime = stats.map((s) => s.durationMin).reduce(math.min);
    final maxTime = stats.map((s) => s.durationMin).reduce(math.max);
    final minFuel = stats.map((s) => s.fuelIndex).reduce(math.min);
    final maxFuel = stats.map((s) => s.fuelIndex).reduce(math.max);

    double scoreOf(RouteStats s) {
      switch (mode) {
        case 'Fastest':
          return s.durationMin;
        case 'Cheapest':
          return s.fuelIndex;
        default: // Balanced: equal weight to time and fuel cost
          return 0.5 * _norm(s.durationMin, minTime, maxTime) +
              0.5 * _norm(s.fuelIndex, minFuel, maxFuel);
      }
    }

    var best = 0;
    for (var i = 1; i < routes.length; i++) {
      if (scoreOf(stats[i]) < scoreOf(stats[best])) {
        best = i;
      }
    }
    return routes[best];
  }
}