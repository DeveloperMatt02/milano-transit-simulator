/// The map behind an interface (ADR 0005: a later library switch costs one adapter; widget
/// tests use a fake because the platform view does not render there).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'geojson.dart';
import 'maplibre_transit_map.dart';
import 'vehicle_feed.dart';

/// What the app asks of the map once it is ready.
abstract interface class TransitMapController {
  /// Replaces the static network (metro lines and stations).
  Future<void> showNetwork({required Json lines, required Json stations});

  /// Replaces the vehicle positions (the hot path: see [VehicleFeed]).
  Future<void> setVehicles(Json vehicles);
}

/// Builds the map widget. [onReady] is called once sources and layers can be changed;
/// [onBounds] whenever the camera stops, with the visible area.
typedef TransitMapBuilder = Widget Function({
  required void Function(TransitMapController controller) onReady,
  required void Function(GeoBounds bounds) onBounds,
});

/// Milan, as in the Lite app.
const milanLat = 45.4642;
const milanLon = 9.19;

final transitMapBuilderProvider = Provider<TransitMapBuilder>(
  (ref) =>
      ({required onReady, required onBounds}) => MapLibreTransitMap(onReady: onReady, onBounds: onBounds),
);
