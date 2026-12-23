/// Paths along the streets and tunnels between consecutive stops (scripts/stop_paths.py).
///
/// Without a path a vehicle goes in a straight line from stop to stop, as in the JS engine.
library;

import 'dart:typed_data';

import 'geo.dart';
import 'gtfs.dart' show decodePolyline;

/// The way from one stop to the next: at least two (lat, lon) points.
class StopPath {
  factory StopPath(List<(double, double)> points) {
    if (points.length < 2) throw ArgumentError.value(points.length, 'points', 'a path needs two points');
    final along = Float64List(points.length);
    for (var i = 1; i < points.length; i++) {
      final (lat, lon) = points[i];
      final (fromLat, fromLon) = points[i - 1];
      along[i] = along[i - 1] + haversine(fromLat, fromLon, lat, lon);
    }
    return StopPath._(List.unmodifiable(points), along);
  }

  StopPath._(this.points, this._along);

  final List<(double, double)> points;

  /// Metres from the start to each point.
  final Float64List _along;

  /// Metres.
  double get length => _along.last;

  (double, double) get start => points.first;
  (double, double) get end => points.last;

  /// Where a vehicle is after [fraction] (0..1) of the way, and its heading in degrees.
  (double lat, double lon, int angle) at(double fraction) {
    final position = fraction * length;
    var i = 1;
    while (i < points.length - 1 && (_along[i] <= position || _along[i] == _along[i - 1])) {
      i++;
    }
    final (fromLat, fromLon) = points[i - 1];
    final (toLat, toLon) = points[i];
    final piece = _along[i] - _along[i - 1];
    final f = piece == 0 ? 0.0 : ((position - _along[i - 1]) / piece).clamp(0.0, 1.0);
    return (fromLat + (toLat - fromLat) * f, fromLon + (toLon - fromLon) * f, bearing(fromLat, fromLon, toLat, toLon));
  }
}

/// Paths by pair of consecutive places, decoded when first asked for.
class StopPaths {
  StopPaths._(this._encoded, this._precision, this._fallback);

  /// No path: straight lines everywhere.
  StopPaths.none() : this._(const {}, 5, null);

  /// Reads `paths` and `precision` of a dataset's shapes.json, or of the copy the app carries
  /// (stop_paths.json); empty without `paths` (datasets built before they were added).
  factory StopPaths.fromJson(Map<String, dynamic>? json) => StopPaths._(
    (json?['paths'] as Map<String, dynamic>? ?? const <String, dynamic>{}).cast<String, String>(),
    (json?['precision'] as num?)?.toInt() ?? 5,
    null,
  );

  final Map<String, String> _encoded;
  final int _precision;
  final StopPaths? _fallback;
  final Map<String, StopPath?> _decoded = {};

  /// These paths, and [other]'s for the pairs missing here.
  StopPaths orElse(StopPaths other) =>
      StopPaths._(_encoded, _precision, _fallback == null ? other : _fallback.orElse(other));

  /// The path from the place [from] to the place [to] (ids of the trips' stops), if known.
  StopPath? between(String from, String to) {
    final pair = '$from>$to';
    return _decoded.putIfAbsent(pair, () {
      final encoded = _encoded[pair];
      if (encoded == null) return _fallback?.between(from, to);
      final points = decodePolyline(encoded, precision: _precision);
      return points.length < 2 ? null : StopPath(points);
    });
  }
}
