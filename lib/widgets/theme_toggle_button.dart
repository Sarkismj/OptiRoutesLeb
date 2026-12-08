import 'package:flutter/material.dart';

import '../theme_controller.dart';

/// Sun / moon button that switches between light and dark mode.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    return IconButton(
      onPressed: () => ThemeController.toggle(brightness),
      icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
      tooltip: isDark ? 'Light mode' : 'Dark mode',
    );
  }
}
