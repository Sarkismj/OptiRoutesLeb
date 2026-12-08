import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// Map tiles from OpenStreetMap (free, no key needed).
/// On high-density phone screens the map loads sharper tiles (RetinaMode),
/// and in dark mode the colours are inverted.
Widget buildMapTiles(BuildContext context) {
  final tiles = TileLayer(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    retinaMode: RetinaMode.isHighDensity(context),
    maxNativeZoom: 19,
    userAgentPackageName: 'com.example.opti_routes_leb',
  );

  final dark = Theme.of(context).brightness == Brightness.dark;

  return dark ? darkModeTilesContainerBuilder(context, tiles) : tiles;
}

/// Small "i" button (bottom left) with the credits the map data requires.
Widget buildMapAttribution() {
  return const RichAttributionWidget(
    alignment: AttributionAlignment.bottomLeft,
    showFlutterMapAttribution: false,
    attributions: [
      TextSourceAttribution('OpenStreetMap contributors'),
    ],
  );
}
