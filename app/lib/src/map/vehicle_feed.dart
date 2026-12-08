/// Pushes vehicle positions to the map within the limits measured in F2 (ADR 0005):
/// - viewport culling when there are more than [VehicleFeed.maxPoints] vehicles: only those
///   inside the visible area plus a margin. Below that every vehicle is pushed, so none is
///   missing while the map is dragged (the map reports the area a few times a second while the
///   camera moves, so it lags behind);
/// - at most [VehicleFeed.maxPoints] per update, thinned evenly when more are visible;
/// - one update in flight: a frame that finds the previous update still running is skipped;
/// - adaptive cadence: every frame while updates fit the frame budget, 10 Hz when they do not.
///
/// The other surface vehicles ("nearby") are drawn only when the map shows a small area
/// ([nearbyMaxKm2]). Then every vehicle is culled to that area plus the margin, the tracked one
/// excepted: the vehicles always shown (the metro, the chosen line) first, the nearby ones in
/// the points left.
library;

import 'dart:async';
import 'dart:math' as math;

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

  /// Area in square kilometres (a small box: the longitude scale is taken at its middle).
  double get areaKm2 {
    const kmPerDegree = 111.32;
    final width = (east - west) * kmPerDegree * math.cos((north + south) / 2 * math.pi / 180);
    return (north - south) * kmPerDegree * width;
  }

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

/// Largest visible area (km²) in which every surface vehicle is drawn. On the real feed
/// (release 426, a weekday, peak at 08:10 with 1,222 vehicles running), the busiest view of
/// 20 km² anywhere in Milan, grown by the 20% margin, holds at most 434 vehicles, metro
/// included; 25 km² already reaches 505. Close up the feed culls every vehicle to that area, so
/// this is what it pushes, under [VehicleFeed.maxPoints] with room for the tracked vehicle. (The
/// metro of the whole city, 145 trains at the peak, plus the surface vehicles of the area would
/// reach 510.) On a 412×892 phone 20 km² is about zoom 12.9; on a 1920×1080 screen, about 14.1.
const nearbyMaxKm2 = 20.0;

class VehicleFeed {
  VehicleFeed(
    this._push, {
    this.margin = 0.2,
    this.maxPoints = 500,
    this.nearbyMaxArea = nearbyMaxKm2,
    this.frameBudget = const Duration(microseconds: 16667),
    this.slowInterval = const Duration(milliseconds: 100),
    Stopwatch? stopwatch,
  }) : _watch = stopwatch ?? (Stopwatch()..start());

  final PushVehicles _push;
  final double margin;
  final int maxPoints;

  /// In km² (see [nearbyMaxKm2]).
  final double nearbyMaxArea;
  final Duration frameBudget;
  final Duration slowInterval;
  final Stopwatch _watch;

  /// Visible area; null pushes every vehicle (before the first camera event). The map reports
  /// it while the camera moves too, a few times a second.
  GeoBounds? bounds;

  /// Where nearby vehicles are drawn: the visible area plus [margin] when it is at most
  /// [nearbyMaxArea]; null when the map shows more, or before the first camera event.
  GeoBounds? get nearbyArea {
    final visible = bounds;
    return visible == null || visible.areaKm2 > nearbyMaxArea ? null : visible.expanded(margin);
  }

  /// Lines of the nearby vehicles in the last update, and how many there were.
  Set<String> nearbyLines = const {};
  int nearbyCount = 0;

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
  /// outside the visible area or beyond [maxPoints]. Inside [nearbyArea] (close up) every vehicle
  /// is culled to it, and the [nearby] vehicles (not among [vehicles]) fill the points
  /// [vehicles] leave. With a [highlight] line, the other vehicles are drawn faded.
  void frame(
    Iterable<VehicleState> vehicles,
    TransitPalette palette, {
    String? tracked,
    String? highlight,
    Iterable<VehicleState> nearby = const [],
  }) {
    if (_inFlight) {
      skippedBusy++;
      return;
    }
    final now = _watch.elapsed;
    final last = _lastPush;
    if (last != null && now - last < interval) return;

    final all = vehicles.toList();
    final near = nearbyArea;
    // Close up, every vehicle is culled to the area; farther out, only above maxPoints.
    final area = near ?? (all.length <= maxPoints ? null : bounds?.expanded(margin));
    final visible = area == null ? all : [...all.where((v) => area.contains(v.lat, v.lon))];
    var shown = thin(visible, maxPoints);
    if (near != null && shown.length < maxPoints) {
      final extra = thin([...nearby.where((v) => near.contains(v.lat, v.lon))], maxPoints - shown.length);
      nearbyLines = {for (final v in extra) v.lineId};
      nearbyCount = extra.length;
      shown = [...shown, ...extra];
    } else {
      nearbyLines = const {};
      nearbyCount = 0;
    }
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
      _push(vehiclesGeoJson(shown, palette, tracked: tracked, highlight: highlight))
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
