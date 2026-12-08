import 'package:flutter/material.dart';

class NewPlaceData {
  const NewPlaceData(this.name, this.category);

  final String name;
  final String category;
}

/// Asks for a name and a category. Returns null if cancelled.
Future<NewPlaceData?> showAddPlaceDialog(
  BuildContext context,
  List<String> categories,
) {
  return showDialog<NewPlaceData>(
    context: context,
    builder: (dialogContext) => _AddPlaceDialog(categories: categories),
  );
}

class _AddPlaceDialog extends StatefulWidget {
  const _AddPlaceDialog({required this.categories});

  final List<String> categories;

  @override
  State<_AddPlaceDialog> createState() => _AddPlaceDialogState();
}

class _AddPlaceDialogState extends State<_AddPlaceDialog> {
  static const String newCategoryOption = '+ New category';

  final TextEditingController nameController = TextEditingController();
  final TextEditingController newCategoryController = TextEditingController();

  String? selectedCategory;
  String? errorText;

  @override
  void dispose() {
    nameController.dispose();
    newCategoryController.dispose();
    super.dispose();
  }

  void save() {
    final name = nameController.text.trim();

    final category = selectedCategory == newCategoryOption
        ? newCategoryController.text.trim()
        : selectedCategory;

    if (name.isEmpty) {
      setState(() => errorText = 'Please type a name.');
      return;
    }

    if (category == null || category.isEmpty) {
      setState(() => errorText = 'Please choose a category.');
      return;
    }

    Navigator.pop(context, NewPlaceData(name, category));
  }

  @override
  Widget build(BuildContext context) {
    final options = [...widget.categories, newCategoryOption];

    return AlertDialog(
      title: const Text('Save as a place'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: selectedCategory,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final option in options)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) => setState(() => selectedCategory = value),
            ),
            if (selectedCategory == newCategoryOption) ...[
              const SizedBox(height: 12),
              TextField(
                controller: newCategoryController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'New category name',
                ),
              ),
            ],
            if (errorText != null) ...[
              const SizedBox(height: 12),
              Text(
                errorText!,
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
