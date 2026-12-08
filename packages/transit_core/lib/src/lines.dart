/// The routes of one line on a service day, read from its trips: the distinct stop sequences
/// and their direction, the stops to list, the termini, and the current time between vehicles.
///
/// The Lite app read these from the synthetic networks (paths, `percorsi`) and the service
/// levels; a GTFS line has none of those, only trips, so everything here comes from the trips
/// of the day, whatever their source.
library;

import 'dart:typed_data';

import 'geo.dart';
import 'trip.dart';

/// A distinct stop sequence of a line on a service day.
class LinePattern {
  const LinePattern({required this.stopIds, required this.trips, required this.to});

  final List<String> stopIds;

  /// Trips of the day that follow it.
  final int trips;

  /// Destination shown by its first trip.
  final String to;

  String get first => stopIds.first;
  String get last => stopIds.last;
}

class LineRoutes {
  LineRoutes._(this.lineId, this.patterns, this.outbound, this.inbound, this._passes);

  /// Reads the trips of [lineId] among [trips] (other lines are skipped). [places] tells the two
  /// directions apart. A pattern is major when it carries at least [majorShare] of its
  /// direction's trips: the others (short turns, depot runs) are left out of [stops] and of the
  /// drawing, as the Lite app drew only the planned routes.
  factory LineRoutes.fromTrips(String lineId, Iterable<Trip> trips, PlaceRegistry places, {double majorShare = 0.15}) {
    final groups = <String, List<Trip>>{};
    for (final trip in trips) {
      if (trip.lineId == lineId) (groups[trip.stopIds.join('\u0000')] ??= <Trip>[]).add(trip);
    }
    final patterns = [
      for (final group in groups.values)
        LinePattern(stopIds: group.first.stopIds, trips: group.length, to: group.first.to),
    ]..sort(_byWeight);
    if (patterns.isEmpty) return LineRoutes._(lineId, const [], const [], const [], Int32List(0));

    // Same direction as the busiest pattern when its ends are closer to that pattern's ends
    // than to its reversed ends (a loop, whose ends coincide, is one direction).
    final dominant = patterns.first;
    double gap(String a, String b) {
      final p = places[a];
      final q = places[b];
      return p == null || q == null ? 0 : haversine(p.lat, p.lon, q.lat, q.lon);
    }

    bool sameDirection(LinePattern p) =>
        gap(p.first, dominant.first) + gap(p.last, dominant.last) <=
        gap(p.first, dominant.last) + gap(p.last, dominant.first);

    List<LinePattern> major(Iterable<LinePattern> direction) {
      final list = direction.toList();
      final total = list.fold<int>(0, (sum, p) => sum + p.trips);
      return List.unmodifiable([
        for (final (i, p) in list.indexed)
          if (i == 0 || p.trips >= total * majorShare) p,
      ]);
    }

    final outbound = major(patterns.where(sameDirection));
    final inbound = major(patterns.where((p) => !sameDirection(p)));

    // Passes at a reference stop halfway along the busiest pattern, by trips going the same
    // way: they reach it from that pattern's previous stop or go on to its next one. A trunk
    // shared by branches counts every branch; the other direction through the same station
    // counts none.
    final route = dominant.stopIds;
    final at = (route.length - 1) ~/ 2;
    final reference = route[at];
    final before = at > 0 ? route[at - 1] : null;
    final after = at + 1 < route.length ? route[at + 1] : null;
    final passes = <int>[];
    for (final group in groups.values) {
      final stops = group.first.stopIds;
      final i = stops.indexOf(reference);
      if (i < 0) continue;
      final fromBefore = before != null && stops.take(i).contains(before);
      final toAfter = after != null && stops.indexOf(after, i + 1) >= 0;
      if (!fromBefore && !toAfter) continue;
      for (final trip in group) {
        passes.add(trip.departures[i]);
      }
    }
    passes.sort();
    return LineRoutes._(lineId, List.unmodifiable(patterns), outbound, inbound, Int32List.fromList(passes));
  }

  final String lineId;

  /// Every distinct stop sequence of the day, busiest first.
  final List<LinePattern> patterns;

  /// Major patterns in the direction of the busiest one (busiest first), and in the other.
  final List<LinePattern> outbound;
  final List<LinePattern> inbound;

  /// Departure times at the reference stop, sorted.
  final Int32List _passes;

  /// The line has no trip today.
  bool get isEmpty => patterns.isEmpty;

  /// The patterns to draw: major ones of both directions.
  List<LinePattern> get major => [...outbound, ...inbound];

  /// Stops of the main direction, as the Lite app listed them: the busiest pattern, then the
  /// stops that only its branches serve, in order of first appearance.
  List<String> get stops {
    final seen = <String>{};
    return [
      for (final p in outbound)
        for (final s in p.stopIds)
          if (seen.add(s)) s,
    ];
  }

  /// First and last stop of the busiest pattern.
  (String, String)? get termini => isEmpty ? null : (patterns.first.first, patterns.first.last);

  /// Seconds between vehicles around service time [t] in the main direction: the average gap
  /// between the passes within [window] around [t] when there are at least three, otherwise
  /// the gap around [t]. Null outside the hours of service: before the first pass, after the
  /// last, or in a gap longer than [maxGap] (a night line during the day). The window only
  /// counts the passes of the stretch of service [t] is in, never across such a gap.
  int? headway(num t, {int window = 3600, int maxGap = 7200}) {
    final p = _passes;
    if (p.isEmpty || t < p.first || t > p.last) return null;
    // The gap around t: between the passes either side, or after the pass at t itself.
    final next = _lowerBound(p, t);
    final int around;
    if (p[next] == t) {
      if (p.length == 1) return null;
      around = next + 1 < p.length ? p[next + 1] - p[next] : p[next] - p[next - 1];
    } else {
      around = p[next] - p[next - 1];
    }
    if (around > maxGap) return null;
    // The stretch of service around t, then the passes of it within the window.
    var first = next < p.length && p[next] == t ? next : next - 1;
    var last = first;
    while (first > 0 && p[first] - p[first - 1] <= maxGap && p[first - 1] >= t - window / 2) {
      first--;
    }
    while (last + 1 < p.length && p[last + 1] - p[last] <= maxGap && p[last + 1] < t + window / 2) {
      last++;
    }
    if (p[first] < t - window / 2) first++;
    final count = last - first + 1;
    return count >= 3 ? ((p[last] - p[first]) / (count - 1)).round() : around;
  }
}

int _byWeight(LinePattern a, LinePattern b) {
  final byTrips = b.trips.compareTo(a.trips);
  if (byTrips != 0) return byTrips;
  final byLength = b.stopIds.length.compareTo(a.stopIds.length);
  return byLength != 0 ? byLength : a.stopIds.join(' ').compareTo(b.stopIds.join(' '));
}

/// Index of the first value `>= t` in sorted [values] (or their length).
int _lowerBound(Int32List values, num t) {
  var lo = 0;
  var hi = values.length;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (values[mid] < t) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo;
}
