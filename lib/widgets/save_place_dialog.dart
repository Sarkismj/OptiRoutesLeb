import 'package:flutter/material.dart';

class SaveChoice {
  const SaveChoice(this.kind, this.label);

  final String kind;
  final String label;
}

/// Asks what kind of place this is (Home, Work...) and its name.
Future<SaveChoice?> showSavePlaceDialog(BuildContext context) {
  return showDialog<SaveChoice>(
    context: context,
    builder: (dialogContext) => const _SavePlaceDialog(),
  );
}

class _SavePlaceDialog extends StatefulWidget {
  const _SavePlaceDialog();

  @override
  State<_SavePlaceDialog> createState() => _SavePlaceDialogState();
}

class _SavePlaceDialogState extends State<_SavePlaceDialog> {
  static const Map<String, String> kinds = {
    'home': 'Home',
    'work': 'Work',
    'family': 'Family',
    'favorite': 'Favorite',
    'other': 'Other',
  };

  final TextEditingController nameController = TextEditingController();

  String kind = 'home';
  String? error;

  bool get needsName => kind != 'home' && kind != 'work';

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  void save() {
    final label = needsName ? nameController.text.trim() : kinds[kind]!;

    if (label.isEmpty) {
      setState(() => error = 'Please type a name.');
      return;
    }

    Navigator.pop(context, SaveChoice(kind, label));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save to my places'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final entry in kinds.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: kind == entry.key,
                    onSelected: (_) => setState(() {
                      kind = entry.key;
                      error = null;
                    }),
                  ),
              ],
            ),
            if (needsName) ...[
              const SizedBox(height: 14),
              TextField(
                controller: nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: "Name, e.g. Grandma's house",
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: save, child: const Text('Save')),
      ],
    );
  }
}
