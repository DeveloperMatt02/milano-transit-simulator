/// The map behind an interface (ADR 0005: a later library switch costs one adapter; widget
/// tests use a fake because the platform view does not render there).
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

import 'geojson.dart';
import 'maplibre_transit_map.dart';
import 'vehicle_feed.dart';
import 'webgl_stub.dart' if (dart.library.js_interop) 'webgl_web.dart';

/// What the app asks of the map once it is ready.
abstract interface class TransitMapController {
  /// Replaces the static network (metro lines and stations).
  Future<void> showNetwork({required Json lines, required Json stations});

  /// Replaces the vehicle positions (the hot path: see [VehicleFeed]).
  Future<void> setVehicles(Json vehicles);

  /// Moves the camera so that ([lat], [lon]) shows at [offset] pixels from the centre of the
  /// view (the centre of the area the panels leave free), at the current zoom or, if it is
  /// lower, at [zoom] (the camera never zooms out to focus). It flies there, or jumps when
  /// [animate] is false (the system asks for reduced motion).
  Future<void> focus(double lat, double lon, {double? zoom, Offset offset = Offset.zero, bool animate = true});

  /// Rings the selected station or stop (surface stops are not drawn otherwise), at each of its
  /// positions; none clears it.
  Future<void> markPlace(List<(double lat, double lon)> positions);

  /// Replaces the line shown on the map: its routes and its stops (empty collections clear it).
  Future<void> showLine({required Json routes, required Json stops});

  /// Moves the camera so that [bounds] fit the view less [padding] (the panels, in logical
  /// pixels); a jump instead of a flight when [animate] is false.
  Future<void> fitBounds(GeoBounds bounds, {EdgeInsets padding = EdgeInsets.zero, bool animate = true});
}

/// What a tap on the map hit: stations and vehicles near the finger, or nothing.
sealed class MapHit {
  const MapHit();
}

/// The stations and vehicles drawn within the tap target, and where the finger was: the app
/// picks the closest with the engine's coordinates (the map's feature geometry differs by
/// platform, and vehicles move between the tap and the answer).
class FeatureHit extends MapHit {
  const FeatureHit({this.placeIds = const [], this.tripIds = const [], this.lat, this.lon});

  final List<String> placeIds;
  final List<String> tripIds;
  final double? lat;
  final double? lon;
}

class NothingHit extends MapHit {
  const NothingHit();
}

/// Builds the map widget. [onReady] is called once sources and layers can be changed;
/// [onBounds] with the visible area whenever the camera stops, and a few times a second while
/// it moves (`moving` true: not where it will rest); [onTap] for every tap.
typedef TransitMapBuilder = Widget Function({
  required void Function(TransitMapController controller) onReady,
  required void Function(GeoBounds bounds, {bool moving}) onBounds,
  required void Function(MapHit hit) onTap,
});

/// Whether the map can be drawn: on the web it needs WebGL (checked once, at start).
final mapAvailableProvider = Provider<bool>((ref) => webGlAvailable());

/// Milan, as in the Lite app.
const milanLat = 45.4642;
const milanLon = 9.19;

final transitMapBuilderProvider = Provider<TransitMapBuilder>(
  (ref) =>
      ({required onReady, required onBounds, required onTap}) =>
          MapLibreTransitMap(onReady: onReady, onBounds: onBounds, onTap: onTap),
);

/// A candidate of a tap: a station or a vehicle, where the engine puts it now.
typedef TapCandidate = ({String id, bool vehicle, double lat, double lon});

/// The candidate closest to ([lat], [lon]); vehicles win ties (they are drawn on top). Without a
/// position, the first vehicle, else the first station.
TapCandidate? nearestCandidate(List<TapCandidate> candidates, double? lat, double? lon) {
  if (candidates.isEmpty) return null;
  if (lat == null || lon == null) {
    return candidates.firstWhere((c) => c.vehicle, orElse: () => candidates.first);
  }
  TapCandidate? best;
  var bestDistance = double.infinity;
  for (final c in candidates) {
    final distance = haversine(lat, lon, c.lat, c.lon);
    if (distance < bestDistance || (distance == bestDistance && c.vehicle && !(best?.vehicle ?? false))) {
      bestDistance = distance;
      best = c;
    }
  }
  return best;
}
