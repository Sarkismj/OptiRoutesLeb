import 'package:flutter/material.dart';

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
    this.isLoading = false,
    this.distanceKm,
    this.durationMin,
    this.fuelLiters,
    this.cost,
  });

  final String destinationName;
  final String fromLabel;
  final String routeMode;
  final void Function(String mode) onModeChanged;
  final VoidCallback onChangeStart;
  final VoidCallback onClose;
  final bool isLoading;
  final double? distanceKm;
  final double? durationMin;
  final double? fuelLiters;
  final double? cost;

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
                      ],
                    ),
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
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final entry in _modeLabels.entries)
                            ChoiceChip(
                              label: Text(entry.value),
                              selected: widget.routeMode == entry.key,
                              onSelected: (_) =>
                                  widget.onModeChanged(entry.key),
                            ),
                        ],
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