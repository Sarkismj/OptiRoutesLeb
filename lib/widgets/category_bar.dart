import 'package:flutter/material.dart';

/// Icon for a category name (matched by keyword, so new categories
/// added in Supabase still work and just get a default icon).
IconData categoryIcon(String category) {
  final c = category.toLowerCase();

  if (c.contains('restaurant') || c.contains('food')) return Icons.restaurant;
  if (c.contains('cafe') || c.contains('coffee')) return Icons.local_cafe;
  if (c.contains('pub') || c.contains('bar')) return Icons.local_bar;
  if (c.contains('hospital') || c.contains('clinic')) {
    return Icons.local_hospital;
  }
  if (c.contains('bakery')) return Icons.bakery_dining;
  if (c.contains('pharmac')) return Icons.local_pharmacy;
  if (c.contains('school')) return Icons.school;
  if (c.contains('universit') || c.contains('college')) {
    return Icons.account_balance;
  }
  if (c.contains('church')) return Icons.church;
  if (c.contains('mosque')) return Icons.mosque;
  if (c.contains('park') || c.contains('playground')) return Icons.park;
  if (c.contains('hotel')) return Icons.hotel;
  if (c.contains('fuel') || c.contains('gas')) {
    return Icons.local_gas_station;
  }
  if (c.contains('market') || c.contains('shop') || c.contains('store')) {
    return Icons.shopping_cart;
  }
  if (c.contains('bank')) return Icons.account_balance_wallet;
  if (c.contains('landmark') || c.contains('historic')) {
    return Icons.account_balance;
  }

  return Icons.place;
}

/// Horizontal row of category chips, like Google Maps.
/// Tap a chip to select it, tap it again to clear.
class CategoryBar extends StatelessWidget {
  const CategoryBar({
    super.key,
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<String> categories;
  final String? selected;
  final void Function(String? category) onSelected;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) {
      return const SizedBox.shrink();
    }

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final category = categories[index];
          final isSelected = category == selected;

          return ChoiceChip(
            avatar: Icon(categoryIcon(category), size: 18),
            label: Text(category),
            selected: isSelected,
            elevation: 3,
            onSelected: (_) => onSelected(isSelected ? null : category),
          );
        },
      ),
    );
  }
}
