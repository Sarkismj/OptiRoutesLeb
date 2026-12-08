import 'package:flutter/material.dart';

enum StartChoiceType { keepCurrent, myLocation, pickOnMap, typed }

class StartChoice {
  const StartChoice(this.type, [this.text]);

  final StartChoiceType type;
  final String? text;
}

/// Asks "Where are you starting from?" and returns what the user picked,
/// or null if they dismissed the sheet.
Future<StartChoice?> showStartChooser(
  BuildContext context, {
  String? currentLabel,
}) {
  return showModalBottomSheet<StartChoice>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _StartChooserSheet(currentLabel: currentLabel),
  );
}

class _StartChooserSheet extends StatefulWidget {
  const _StartChooserSheet({this.currentLabel});

  final String? currentLabel;

  @override
  State<_StartChooserSheet> createState() => _StartChooserSheetState();
}

class _StartChooserSheetState extends State<_StartChooserSheet> {
  final TextEditingController controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submitTyped() {
    final text = controller.text.trim();

    if (text.isEmpty) {
      return;
    }

    Navigator.pop(context, StartChoice(StartChoiceType.typed, text));
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + keyboard),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Where are you starting from?',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (widget.currentLabel != null)
              ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: Text('Keep: ${widget.currentLabel}'),
                onTap: () => Navigator.pop(
                  context,
                  const StartChoice(StartChoiceType.keepCurrent),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.my_location),
              title: const Text('My location'),
              subtitle: const Text(
                'Uses GPS (Tripoli if you are outside the service area)',
              ),
              onTap: () => Navigator.pop(
                context,
                const StartChoice(StartChoiceType.myLocation),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.touch_app),
              title: const Text('Choose on the map'),
              onTap: () => Navigator.pop(
                context,
                const StartChoice(StartChoiceType.pickOnMap),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => submitTyped(),
              decoration: InputDecoration(
                labelText: 'Or type a place',
                helperText: 'Places from the map, e.g. Tripoli Citadel',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  onPressed: submitTyped,
                  icon: const Icon(Icons.arrow_forward),
                ),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}