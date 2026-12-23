/// Simulation engine: vehicle positions and departure boards for one service day.
///
/// Without [StopPaths], same results as js/simulation-engine.js (checked by the parity tests).
/// With them, vehicles follow the streets and tunnels instead of a straight line.
///
/// Indexes keep the cost from growing with the number of trips of the day (F0 review, finding H1):
/// - trips are bucketed by time (default 5 minutes), so a frame only visits candidate trips;
/// - every place has its visits sorted by departure time, for departure boards (binary search);
/// - the position inside a trip is found by binary search.
library;

import 'dart:typed_data';

import 'geo.dart';
import 'paths.dart';
import 'time.dart';
import 'trip.dart';

enum VehicleStatus { stopped, moving }

class VehicleState {
  const VehicleState({
    required this.trip,
    required this.status,
    required this.stopIndex,
    required this.lat,
    required this.lon,
    required this.secondsToNext,
    required this.speed,
    required this.angle,
    required this.progress,
    required this.segmentProgress,
  });

  final Trip trip;
  final VehicleStatus status;

  /// Index in [Trip.stopIds] of the stop where the vehicle is, or that it has just left.
  final int stopIndex;
  final double lat;
  final double lon;

  /// Seconds until the arrival at the next stop (0 at the terminus).
  final num secondsToNext;

  /// Average speed of the current segment, km/h (0 when stopped).
  final int speed;

  /// Heading in degrees, 0 = north.
  final int angle;

  /// Share of the trip done (0..1) and of the current segment (0..1).
  final double progress;
  final double segmentProgress;

  String get tripId => trip.id;
  String get lineId => trip.lineId;
  String get currentStopId => trip.stopIds[stopIndex];
  String? get nextStopId => stopIndex + 1 < trip.length ? trip.stopIds[stopIndex + 1] : null;
  int get terminusArrival => trip.endTime;
}

class Departure {
  const Departure({
    required this.trip,
    required this.arrivalTime,
    required this.departureTime,
    required this.waitSeconds,
    required this.atPlatform,
  });

  final Trip trip;

  /// Service-day seconds of the board's day.
  final int arrivalTime;
  final int departureTime;
  final num waitSeconds;

  /// The vehicle is already at the stop.
  final bool atPlatform;

  String get lineId => trip.lineId;
  String get destination => trip.to;
}

const _fallbackLat = 45.4642;
const _fallbackLon = 9.19;

class TransitEngine {
  /// [trips] are sorted by start time if they are not already (stable).
  TransitEngine(List<Trip> trips, this.places, {this.bucketSeconds = 300, StopPaths? paths})
    : assert(bucketSeconds > 0),
      paths = paths ?? StopPaths.none(),
      trips = List.unmodifiable(sortTripsByStart(trips)) {
    _buildIndexes();
  }

  final List<Trip> trips;
  final PlaceRegistry places;

  /// The way between consecutive stops; a straight line where it is not known.
  final StopPaths paths;
  final int bucketSeconds;

  /// A path whose end is farther than this from its place is not used. Metro stations have one
  /// point for all their lines, up to 239 m from a platform (Loreto).
  static const maxPathOffsetMetres = 300.0;

  /// Paths of the stop lists seen so far. Trips of one pattern share their list, so a frame does
  /// one lookup per vehicle.
  final Map<List<String>, List<StopPath?>> _pathsOfStops = Map.identity();

  final Map<int, List<int>> _buckets = {};

  /// place id -> visits (first visit of each trip), sorted by departure time, then trip index.
  final Map<String, _PlaceVisits> _visits = {};

  void _buildIndexes() {
    final raw = <String, List<(int, int)>>{};
    for (var i = 0; i < trips.length; i++) {
      final trip = trips[i];
      final first = trip.startTime ~/ bucketSeconds;
      final last = trip.endTime ~/ bucketSeconds;
      for (var b = first; b <= last; b++) {
        (_buckets[b] ??= <int>[]).add(i);
      }
      final seen = <String>{};
      for (var s = 0; s < trip.length; s++) {
        if (seen.add(trip.stopIds[s])) (raw[trip.stopIds[s]] ??= <(int, int)>[]).add((i, s));
      }
    }
    raw.forEach((place, visits) => _visits[place] = _PlaceVisits(trips, visits));
  }

  List<int> _candidates(num t) {
    final a = _buckets[t.floor() ~/ bucketSeconds];
    final b = _buckets[(t + secondsPerDay).floor() ~/ bucketSeconds];
    if (b == null) return a ?? const <int>[];
    if (a == null) return b;
    // Both lists are sorted and duplicate-free: merge them.
    final out = <int>[];
    var i = 0;
    var j = 0;
    while (i < a.length || j < b.length) {
      if (j == b.length || (i < a.length && a[i] < b[j])) {
        out.add(a[i++]);
      } else if (i == a.length || b[j] < a[i]) {
        out.add(b[j++]);
      } else {
        out.add(a[i++]);
        j++;
      }
    }
    return out;
  }

  /// Every vehicle running at service time [t], in trip order.
  List<VehicleState> activeVehicles(num t) => _active(t, null);

  /// Vehicles of one line running at [t].
  int countActive(String lineId, num t) => _active(t, lineId).length;

  /// Vehicles running at [t], line by line (lines with none are absent): one pass for a list
  /// of every line.
  Map<String, int> activeCountsByLine(num t) {
    final out = <String, int>{};
    for (final v in _active(t, null)) {
      out[v.lineId] = (out[v.lineId] ?? 0) + 1;
    }
    return out;
  }

  List<VehicleState> _active(num t, String? lineId) {
    final out = <VehicleState>[];
    for (final i in _candidates(t)) {
      final trip = trips[i];
      if (lineId != null && trip.lineId != lineId) continue;
      num? effective;
      if (t >= trip.startTime && t <= trip.endTime) {
        effective = t;
      } else if (t + secondsPerDay >= trip.startTime && t + secondsPerDay <= trip.endTime) {
        effective = t + secondsPerDay;
      }
      if (effective == null) continue;
      final state = vehicleState(trip, effective);
      if (state != null) out.add(state);
    }
    return out;
  }

  /// The path from each stop of [stopIds] to the next (null: a straight line).
  List<StopPath?> pathsAlong(List<String> stopIds) =>
      _pathsOfStops[stopIds] ??= [for (var i = 0; i + 1 < stopIds.length; i++) _path(stopIds[i], stopIds[i + 1])];

  StopPath? _path(String from, String to) {
    final path = paths.between(from, to);
    if (path == null) return null;
    bool near((double, double) point, String id) {
      final place = places[id];
      return place != null && haversine(point.$1, point.$2, place.lat, place.lon) <= maxPathOffsetMetres;
    }

    return near(path.start, from) && near(path.end, to) ? path : null;
  }

  /// Position and status of [trip] at service time [t]; null when it is not running.
  ///
  /// Same rule as the linear scan of the JS engine: the first stop whose dwell contains [t]
  /// (stopped), otherwise the segment that contains it (moving). Departures never decrease
  /// along a trip, so the first stop with `departure >= t` is found by binary search.
  VehicleState? vehicleState(Trip trip, num t) {
    final n = trip.length;
    var lo = 0;
    var hi = n;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (trip.departures[mid] < t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo == n) return null; // after the arrival at the terminus
    final stoppedHere = trip.arrivals[lo] <= t;
    if (!stoppedHere && lo == 0) return null; // before the start
    // Stopped at `lo`, or moving between `lo - 1` and `lo`.
    final i = stoppedHere ? lo : lo - 1;
    final here = places[trip.stopIds[i]];
    final hasNext = i + 1 < n;
    final next = hasNext ? places[trip.stopIds[i + 1]] : null;

    final along = pathsAlong(trip.stopIds);
    final ahead = hasNext ? along[i] : null;

    if (stoppedHere) {
      // On the street or the track, where the way ahead starts, rather than at the stop's post.
      final at = ahead?.start ?? (i > 0 ? along[i - 1]?.end : null);
      return VehicleState(
        trip: trip,
        status: VehicleStatus.stopped,
        stopIndex: i,
        lat: at?.$1 ?? here?.lat ?? _fallbackLat,
        lon: at?.$2 ?? here?.lon ?? _fallbackLon,
        secondsToNext: hasNext ? trip.arrivals[i + 1] - t : 0,
        speed: 0,
        angle:
            ahead != null
                ? ahead.at(0).$3
                : here != null && next != null
                ? bearing(here.lat, here.lon, next.lat, next.lon)
                : 0,
        progress: n > 1 ? i / (n - 1) : 1.0,
        segmentProgress: 0,
      );
    }
    // Moving between `i` and `i + 1`: hidden when a place is unknown.
    if (here == null || next == null) return null;
    final departure = trip.departures[i];
    final duration = trip.arrivals[i + 1] - departure;
    final f = (t - departure) / duration;
    final distance = ahead?.length ?? haversine(here.lat, here.lon, next.lat, next.lon);
    final (lat, lon, angle) =
        ahead?.at(f.toDouble()) ??
        (
          here.lat + (next.lat - here.lat) * f,
          here.lon + (next.lon - here.lon) * f,
          bearing(here.lat, here.lon, next.lat, next.lon),
        );
    return VehicleState(
      trip: trip,
      status: VehicleStatus.moving,
      stopIndex: i,
      lat: lat,
      lon: lon,
      secondsToNext: trip.arrivals[i + 1] - t,
      speed: jsRound((distance / duration) * 3.6),
      angle: angle,
      progress: (i + f) / (n - 1),
      segmentProgress: f.toDouble(),
    );
  }

  /// Next departures from a place, grouped by line and destination; trips ending there are
  /// excluded (a train arriving at its terminus does not depart).
  ///
  /// Same result as checking every trip that serves the place (JS engine), but the visits are
  /// sorted by departure time: a binary search finds the first one still to come and the scan
  /// stops after the horizon.
  List<Departure> departures(String placeId, num t, {int perGroup = 3, int horizon = 7200}) {
    final visits = _visits[placeId];
    if (visits == null) return const <Departure>[];
    final results = <(int, Departure)>[];
    final today = <int>{};
    for (final offset in const [0, secondsPerDay]) {
      final now = t + offset;
      final last = now + horizon + visits.maxDwell;
      for (var k = visits.firstDepartingAtOrAfter(now); k < visits.length; k++) {
        final departure = visits.departures[k];
        if (departure > last) break;
        final tripIndex = visits.tripIndexes[k];
        final trip = trips[tripIndex];
        final arrival = trip.arrivals[visits.stopIndexes[k]];
        if (arrival > now + horizon) continue;
        // A trip counts once, with the first offset that matches (as in the JS engine).
        if (offset == 0) {
          today.add(tripIndex);
        } else if (today.contains(tripIndex)) {
          continue;
        }
        final wait = arrival - now;
        results.add((
          tripIndex,
          Departure(
            trip: trip,
            arrivalTime: arrival - offset,
            departureTime: departure - offset,
            waitSeconds: wait < 0 ? 0 : wait,
            atPlatform: wait <= 0,
          ),
        ));
      }
    }
    results.sort((a, b) {
      final byArrival = a.$2.arrivalTime.compareTo(b.$2.arrivalTime);
      return byArrival != 0 ? byArrival : a.$1.compareTo(b.$1);
    });
    final perKey = <String, int>{};
    final out = <Departure>[];
    for (final (_, d) in results) {
      final key = '${d.lineId}|${d.destination}';
      final seen = perKey[key] ?? 0;
      perKey[key] = seen + 1;
      if (seen < perGroup) out.add(d);
    }
    return out;
  }
}

/// The visits of one place (first visit of each trip, terminus visits left out), as parallel
/// arrays sorted by departure time and then trip index.
class _PlaceVisits {
  factory _PlaceVisits(List<Trip> trips, List<(int, int)> visits) {
    final kept = [
      for (final v in visits)
        if (v.$2 != trips[v.$1].length - 1) v,
    ]..sort((a, b) {
      final byDeparture = trips[a.$1].departures[a.$2].compareTo(trips[b.$1].departures[b.$2]);
      return byDeparture != 0 ? byDeparture : a.$1.compareTo(b.$1);
    });
    final tripIndexes = Int32List(kept.length);
    final stopIndexes = Int32List(kept.length);
    final departures = Int32List(kept.length);
    var maxDwell = 0;
    for (var k = 0; k < kept.length; k++) {
      final (tripIndex, stopIndex) = kept[k];
      final trip = trips[tripIndex];
      tripIndexes[k] = tripIndex;
      stopIndexes[k] = stopIndex;
      departures[k] = trip.departures[stopIndex];
      final dwell = trip.departures[stopIndex] - trip.arrivals[stopIndex];
      if (dwell > maxDwell) maxDwell = dwell;
    }
    return _PlaceVisits._(tripIndexes, stopIndexes, departures, maxDwell);
  }

  _PlaceVisits._(this.tripIndexes, this.stopIndexes, this.departures, this.maxDwell);

  final Int32List tripIndexes;
  final Int32List stopIndexes;
  final Int32List departures;

  /// Longest dwell at this place: a visit departing after `t + horizon + maxDwell` cannot
  /// arrive within the horizon.
  final int maxDwell;

  int get length => departures.length;

  /// Index of the first visit with `departure >= t` (or [length]).
  int firstDepartingAtOrAfter(num t) {
    var lo = 0;
    var hi = departures.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (departures[mid] < t) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}
