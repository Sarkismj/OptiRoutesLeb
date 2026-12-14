import 'package:flutter/material.dart';

import '../services/route_scoring.dart';

/// Slim trip summary shown at the bottom of the map.
/// Collapsed: destination + distance, time and cost on one line.
/// Tap it to expand the route modes and extra details.
class TripPanel extends StatefulWidget {
  const TripPanel({
    super.key,
    required this.destinationName,
    required this.fromLabel,
    required this.routeMode,
    required this.onModeChanged,
    required this.onChangeStart,
    required this.onClose,
    required this.onStart,
    this.canStart = false,
    this.isLoading = false,
    this.distanceKm,
    this.durationMin,
    this.fuelLiters,
    this.cost,
    this.modeStats,
    this.warning,
  });

  final String destinationName;
  final String fromLabel;
  final String routeMode;
  final void Function(String mode) onModeChanged;
  final VoidCallback onChangeStart;
  final VoidCallback onClose;
  final VoidCallback onStart;

  /// Show the Start button (a route is ready and was not started yet).
  final bool canStart;
  final bool isLoading;
  final double? distanceKm;
  final double? durationMin;
  final double? fuelLiters;
  final double? cost;

  /// Stats of the best route for each mode, to compare them side by side.
  final Map<String, RouteStats>? modeStats;

  /// Road reports on the chosen route, e.g. "2 road reports (+14 min)".
  final String? warning;

  @override
  State<TripPanel> createState() => _TripPanelState();
}

class _TripPanelState extends State<TripPanel> {
  bool expanded = false;

  static const Map<String, String> _modeLabels = {
    'Fastest': '⚡ Fastest',
    'Cheapest': '⛽ Cheapest',
    'Balanced': '⚖️ Balanced',
  };

  String _summary() {
    if (widget.isLoading) {
      return 'Finding the best route...';
    }

    final distance = widget.distanceKm;
    final duration = widget.durationMin;

    if (distance == null || duration == null) {
      return '';
    }

    final parts = <String>[
      '${distance.toStringAsFixed(1)} km',
      '${duration.round()} min',
    ];

    final cost = widget.cost;
    if (cost != null) {
      parts.add('\$${cost.toStringAsFixed(2)}');
    }

    return parts.join(' · ');
  }

  String _statsLine(RouteStats? stats) {
    if (stats == null) {
      return '';
    }

    final parts = <String>[
      '${stats.distanceKm.toStringAsFixed(1)} km',
      '${stats.durationMin.round()} min',
    ];

    final cost = stats.cost;
    if (cost != null) {
      parts.add('\$${cost.toStringAsFixed(2)}');
    }

    return parts.join(' · ');
  }

  Widget _modeRow(String mode, String label) {
    final selected = widget.routeMode == mode;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => widget.onModeChanged(mode),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
            ),
            Text(
              _statsLine(widget.modeStats?[mode]),
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Cheapest saves $0.40 and costs 3 min more than Fastest."
  String? _savingsText() {
    final stats = widget.modeStats;

    if (stats == null) {
      return null;
    }

    final fastest = stats['Fastest'];
    final cheapest = stats['Cheapest'];

    if (fastest == null || cheapest == null) {
      return null;
    }

    final fastCost = fastest.cost;
    final cheapCost = cheapest.cost;
    final extraMin = (cheapest.durationMin - fastest.durationMin).round();

    if (fastCost != null && cheapCost != null) {
      final saved = fastCost - cheapCost;

      if (saved <= 0.005) {
        return 'Fastest is also the cheapest on this trip.';
      }

      return 'Cheapest saves \$${saved.toStringAsFixed(2)} and takes '
          '$extraMin min more than Fastest.';
    }

    final fuelDiff = fastest.fuelIndex - cheapest.fuelIndex;

    if (fuelDiff <= 0.01) {
      return 'Fastest is also the most fuel-efficient on this trip.';
    }

    return 'Cheapest uses less fuel and takes $extraMin min more than Fastest.';
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary();
    final fuel = widget.fuelLiters;

    return Material(
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      color: Theme.of(context).colorScheme.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          setState(() {
            expanded = !expanded;
          });
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (widget.isLoading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    const Icon(Icons.navigation, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.destinationName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (summary.isNotEmpty)
                          Text(
                            summary,
                            style: const TextStyle(fontSize: 13),
                          ),
                        if (widget.warning != null)
                          Text(
                            widget.warning!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.deepOrange,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.canStart)
                    FilledButton(
                      onPressed: widget.onStart,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      child: const Text('Start'),
                    ),
                  Icon(expanded ? Icons.expand_more : Icons.expand_less),
                  IconButton(
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                  ),
                ],
              ),
              if (expanded)
                Padding(
                  padding: const EdgeInsets.only(right: 10, bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 6),
                      Text(
                        'From: ${widget.fromLabel}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      if (fuel != null)
                        Text(
                          '⛽ Estimated fuel: ${fuel.toStringAsFixed(2)} L',
                          style: const TextStyle(fontSize: 13),
                        )
                      else
                        const Text(
                          'Add your vehicle (car icon) to see fuel cost.',
                          style: TextStyle(fontSize: 12),
                        ),
                      const SizedBox(height: 8),
                      for (final entry in _modeLabels.entries)
                        _modeRow(entry.key, entry.value),
                      if (_savingsText() != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _savingsText()!,
                            style: const TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      TextButton.icon(
                        onPressed: widget.onChangeStart,
                        icon: const Icon(Icons.edit_location_alt),
                        label: const Text('Change start'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
