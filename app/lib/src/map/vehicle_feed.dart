/// Pushes vehicle positions to the map within the limits measured in F2 (ADR 0005):
/// - viewport culling when there are more than [VehicleFeed.maxPoints] vehicles: only those
///   inside the visible area plus a margin. Below that every vehicle is pushed, so none is
///   missing while the map is dragged (the area is known only when the camera stops);
/// - at most [VehicleFeed.maxPoints] per update, thinned evenly when more are visible;
/// - one update in flight: a frame that finds the previous update still running is skipped;
/// - adaptive cadence: every frame while updates fit the frame budget, 10 Hz when they do not.
library;

import 'dart:async';

import 'package:transit_core/transit_core.dart';

import '../theme/noorda.dart';
import 'geojson.dart';

/// A latitude/longitude box (the visible map area).
class GeoBounds {
  const GeoBounds({required this.south, required this.west, required this.north, required this.east});

  final double south;
  final double west;
  final double north;
  final double east;

  bool contains(double lat, double lon) => lat >= south && lat <= north && lon >= west && lon <= east;

  /// The box grown by [fraction] of its size on every side.
  GeoBounds expanded(double fraction) {
    final dLat = (north - south) * fraction;
    final dLon = (east - west) * fraction;
    return GeoBounds(south: south - dLat, west: west - dLon, north: north + dLat, east: east + dLon);
  }

  @override
  String toString() => 'GeoBounds($south, $west, $north, $east)';
}

typedef PushVehicles = Future<void> Function(Json featureCollection);

class VehicleFeed {
  VehicleFeed(
    this._push, {
    this.margin = 0.2,
    this.maxPoints = 500,
    this.frameBudget = const Duration(microseconds: 16667),
    this.slowInterval = const Duration(milliseconds: 100),
    Stopwatch? stopwatch,
  }) : _watch = stopwatch ?? (Stopwatch()..start());

  final PushVehicles _push;
  final double margin;
  final int maxPoints;
  final Duration frameBudget;
  final Duration slowInterval;
  final Stopwatch _watch;

  /// Visible area; null pushes every vehicle (before the first camera event).
  GeoBounds? bounds;

  bool _inFlight = false;
  Duration? _lastPush;
  double _avgMs = 0;

  /// Minimum time between two updates: zero (every frame) or [slowInterval].
  Duration interval = Duration.zero;

  /// Updates sent, frames skipped because one was in flight, points in the last update,
  /// updates the map rejected.
  int pushed = 0;
  int skippedBusy = 0;
  int lastCount = 0;
  int failed = 0;

  /// Average update time (ms, exponential moving average): what the cadence adapts to.
  double get averageUpdateMs => _avgMs;

  /// Called every frame with the vehicles to show. The [tracked] vehicle is always pushed, even
  /// outside the visible area or beyond [maxPoints].
  void frame(Iterable<VehicleState> vehicles, TransitPalette palette, {String? tracked}) {
    if (_inFlight) {
      skippedBusy++;
      return;
    }
    final now = _watch.elapsed;
    final last = _lastPush;
    if (last != null && now - last < interval) return;

    final all = vehicles.toList();
    final area = all.length <= maxPoints ? null : bounds?.expanded(margin);
    final visible = area == null ? all : [...all.where((v) => area.contains(v.lat, v.lon))];
    var shown = thin(visible, maxPoints);
    if (tracked != null && !shown.any((v) => v.tripId == tracked)) {
      final match = all.where((v) => v.tripId == tracked);
      if (match.isNotEmpty) shown = [...shown, match.first];
    }
    lastCount = shown.length;
    _inFlight = true;
    _lastPush = now;
    pushed++;
    final started = _watch.elapsed;
    unawaited(
      _push(vehiclesGeoJson(shown, palette, tracked: tracked))
          .then<void>((_) {}, onError: (Object _) => failed++)
          .whenComplete(() {
            _inFlight = false;
            _record((_watch.elapsed - started).inMicroseconds / 1000);
          }),
    );
  }

  void _record(double ms) {
    _avgMs = pushed == 1 ? ms : _avgMs * 0.8 + ms * 0.2;
    final budgetMs = frameBudget.inMicroseconds / 1000;
    if (_avgMs > budgetMs) {
      interval = slowInterval;
    } else if (_avgMs < budgetMs * 0.6) {
      interval = Duration.zero;
    }
  }

  /// Keeps at most [max] items, evenly spread over [items] (stable, so vehicles do not flicker
  /// between frames while the set is unchanged).
  static List<T> thin<T>(List<T> items, int max) {
    if (items.length <= max) return items;
    final step = items.length / max;
    return [for (var i = 0; i < max; i++) items[(i * step).floor()]];
  }
}
