/// The map behind an interface (ADR 0005: a later library switch costs one adapter; widget
/// tests use a fake because the platform view does not render there).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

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

/// What a tap on the map hit: metro stations near the finger, or nothing.
sealed class MapHit {
  const MapHit();
}

/// The stations drawn within the tap target, and where the finger was: the app picks the
/// closest with the engine's coordinates (the map's feature geometry differs by platform).
class StationHit extends MapHit {
  const StationHit(this.placeIds, {this.lat, this.lon});

  final List<String> placeIds;
  final double? lat;
  final double? lon;
}

class NothingHit extends MapHit {
  const NothingHit();
}

/// Builds the map widget. [onReady] is called once sources and layers can be changed;
/// [onBounds] whenever the camera stops, with the visible area; [onTap] for every tap.
typedef TransitMapBuilder = Widget Function({
  required void Function(TransitMapController controller) onReady,
  required void Function(GeoBounds bounds) onBounds,
  required void Function(MapHit hit) onTap,
});

/// Milan, as in the Lite app.
const milanLat = 45.4642;
const milanLon = 9.19;

final transitMapBuilderProvider = Provider<TransitMapBuilder>(
  (ref) =>
      ({required onReady, required onBounds, required onTap}) =>
          MapLibreTransitMap(onReady: onReady, onBounds: onBounds, onTap: onTap),
);

/// The id among [ids] whose place is closest to ([lat], [lon]); the first known one when the
/// position is missing; null when none is known.
String? nearestPlaceId(List<String> ids, Place? Function(String id) placeOf, double? lat, double? lon) {
  String? best;
  var bestDistance = double.infinity;
  for (final id in ids) {
    final place = placeOf(id);
    if (place == null) continue;
    if (lat == null || lon == null) return id;
    final distance = haversine(lat, lon, place.lat, place.lon);
    if (distance < bestDistance) {
      bestDistance = distance;
      best = id;
    }
  }
  return best;
}
