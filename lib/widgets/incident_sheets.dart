import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../services/incident_service.dart';

/// Opens the "report a road problem" sheet. True if a report was sent.
Future<bool> showReportSheet(
  BuildContext context, {
  required LatLng myPoint,
  LatLng? pinPoint,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _ReportSheet(myPoint: myPoint, pinPoint: pinPoint),
  );

  return sent == true;
}

/// Opens the details of one report. True if something changed.
Future<bool> showIncidentSheet(
  BuildContext context,
  RoadIncident incident,
) async {
  final changed = await showModalBottomSheet<bool>(
    context: context,
    builder: (_) => _IncidentSheet(incident: incident),
  );

  return changed == true;
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.myPoint, this.pinPoint});

  final LatLng myPoint;
  final LatLng? pinPoint;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final TextEditingController noteController = TextEditingController();

  String type = 'traffic';
  int severity = 2;
  bool usePin = false;
  bool sending = false;

  @override
  void dispose() {
    noteController.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    setState(() {
      sending = true;
    });

    try {
      await IncidentService.report(
        type: type,
        severity: severity,
        point: (usePin && widget.pinPoint != null)
            ? widget.pinPoint!
            : widget.myPoint,
        note: noteController.text,
      );

      messenger.showSnackBar(
        const SnackBar(content: Text('Thanks! Your report is on the map.')),
      );
      navigator.pop(true);
    } catch (error) {
      if (!mounted) return;

      setState(() {
        sending = false;
      });

      messenger.showSnackBar(
        SnackBar(content: Text("Couldn't send the report: $error")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Report a road problem',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final entry in incidentTypes.entries)
                    ChoiceChip(
                      avatar: Icon(entry.value.icon, size: 18),
                      label: Text(entry.value.label),
                      selected: type == entry.key,
                      onSelected: (_) {
                        setState(() {
                          type = entry.key;
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Light')),
                  ButtonSegment(value: 2, label: Text('Medium')),
                  ButtonSegment(value: 3, label: Text('Heavy')),
                ],
                selected: {severity},
                onSelectionChanged: (selection) {
                  setState(() {
                    severity = selection.first;
                  });
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: noteController,
                maxLength: 140,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.pinPoint != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Report at my dropped pin'),
                  subtitle: const Text('Otherwise it is placed at your location.'),
                  value: usePin,
                  onChanged: (value) {
                    setState(() {
                      usePin = value;
                    });
                  },
                )
              else
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Placed at your location. To report somewhere else, '
                    'long-press the map first to drop a pin.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: sending ? null : send,
                  icon: sending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                  label: const Text('Send report'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IncidentSheet extends StatelessWidget {
  const _IncidentSheet({required this.incident});

  final RoadIncident incident;

  Future<void> _vote(BuildContext context, int vote) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      await IncidentService.vote(incident.id, vote);

      messenger.showSnackBar(
        const SnackBar(content: Text('Thanks for helping other drivers!')),
      );
      navigator.pop(true);
    } catch (error) {
      final text = error.toString();
      final already = text.contains('23505') || text.contains('duplicate');

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            already ? 'You already voted on this report.' : 'Error: $error',
          ),
        ),
      );
    }
  }

  Future<void> _delete(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    try {
      await IncidentService.delete(incident.id);
      navigator.pop(true);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('Error: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = incident.info;
    final note = incident.note;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: info.color,
                  child: Icon(info.icon, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.label,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        '${incident.severityLabel} - reported ${incident.ageText}',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (note != null && note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(note),
            ],
            const SizedBox(height: 6),
            Text(
              'Adds about ${incident.delayMinutes.round()} min to a route '
              'that passes here.',
              style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _vote(context, 1),
                    icon: const Icon(Icons.thumb_up),
                    label: const Text('Still there'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _vote(context, -1),
                    icon: const Icon(Icons.check_circle_outline),
                    label: const Text("It's gone"),
                  ),
                ),
              ],
            ),
            if (incident.isMine)
              TextButton.icon(
                onPressed: () => _delete(context),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Delete my report'),
              ),
          ],
        ),
      ),
    );
  }
}
