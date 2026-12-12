import 'package:flutter/material.dart';

import '../services/saved_places_service.dart';

/// Small panel under the search box, shown when the user taps the box.
/// Shows recent searches, or example sentences if there are none yet.
class SearchPanel extends StatelessWidget {
  const SearchPanel({
    super.key,
    required this.recent,
    required this.examples,
    required this.onPick,
    required this.onRemove,
    required this.onClear,
    required this.saved,
    required this.onPickSaved,
    required this.onLongPressSaved,
    required this.onEmptyKind,
  });

  final List<String> recent;
  final List<String> examples;
  final void Function(String text) onPick;
  final void Function(String text) onRemove;
  final VoidCallback onClear;

  /// The user's own saved places (Home, Work, family, favorites...).
  final List<SavedPlace> saved;
  final void Function(SavedPlace place) onPickSaved;
  final void Function(SavedPlace place) onLongPressSaved;

  /// Called when the user taps an empty "Add home" / "Add work" chip.
  final void Function(String kind) onEmptyKind;

  static IconData iconFor(String kind) {
    switch (kind) {
      case 'home':
        return Icons.home;
      case 'work':
        return Icons.work;
      case 'family':
        return Icons.favorite;
      case 'favorite':
        return Icons.star;
      default:
        return Icons.place;
    }
  }

  Widget _chip(Widget chip) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: chip,
    );
  }

  Widget _savedRow() {
    final chips = <Widget>[];

    for (final kind in const ['home', 'work']) {
      final matches = saved.where((s) => s.kind == kind);

      if (matches.isEmpty) {
        chips.add(
          _chip(
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: Text(kind == 'home' ? 'Add home' : 'Add work'),
              onPressed: () => onEmptyKind(kind),
            ),
          ),
        );
      } else {
        final place = matches.first;
        chips.add(_chip(_savedChip(place)));
      }
    }

    for (final place in saved) {
      if (place.kind != 'home' && place.kind != 'work') {
        chips.add(_chip(_savedChip(place)));
      }
    }

    chips.add(
      _chip(
        ActionChip(
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('Add place'),
          onPressed: () => onEmptyKind('other'),
        ),
      ),
    );

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: chips,
      ),
    );
  }

  Widget _savedChip(SavedPlace place) {
    return GestureDetector(
      onLongPress: () => onLongPressSaved(place),
      child: ActionChip(
        avatar: Icon(iconFor(place.kind), size: 18),
        label: Text(place.label),
        onPressed: () => onPickSaved(place),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasRecent = recent.isNotEmpty;

    // The "Try:" prefix is for the placeholder only.
    final tips = examples
        .map((e) => e.replaceFirst('Try: ', ''))
        .take(5)
        .toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Card(
        margin: EdgeInsets.zero,
        elevation: 6,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 8, 4),
                child: Text(
                  'My places  (hold a chip to remove it)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
              _savedRow(),
              const Divider(height: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        hasRecent ? 'Recent searches' : 'Try asking',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (hasRecent)
                      TextButton(
                        onPressed: onClear,
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ),
              if (hasRecent)
                for (final item in recent)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.history),
                    title: Text(item, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: 'Remove',
                      onPressed: () => onRemove(item),
                    ),
                    onTap: () => onPick(item),
                  )
              else
                for (final tip in tips)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.lightbulb_outline),
                    title: Text(tip),
                    onTap: () => onPick(tip),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
