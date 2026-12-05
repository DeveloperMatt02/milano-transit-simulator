// Unit tests of TransitEngine: positions, indexes and departure boards.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:transit_core/transit_core.dart';

import 'support/data.dart';

Trip _trip(String id, List<String> stops, List<int> arrivals, List<int> departures,
        {String lineId = 'X1', String to = 'C'}) =>
    Trip(
      id: id,
      lineId: lineId,
      mode: TransitMode.bus,
      from: 'A',
      to: to,
      stopIds: stops,
      arrivals: Int32List.fromList(arrivals),
      departures: Int32List.fromList(departures),
    );

PlaceRegistry _places() => PlaceRegistry()
  ..addAll(const [
    Place(id: 'a', name: 'A', lat: 45.46, lon: 9.18),
    Place(id: 'b', name: 'B', lat: 45.47, lon: 9.18),
    Place(id: 'c', name: 'C', lat: 45.47, lon: 9.20),
  ]);

/// What js/simulation-engine.js does: every trip of the day is checked.
List<String> _bruteForce(List<Trip> trips, num t) => [
      for (final trip in sortTripsByStart(trips))
        if (isActiveAt(trip.startTime, trip.endTime, t)) trip.id,
    ];

/// Departure board computed like js/simulation-engine.js: every trip serving the place is
/// checked (first visit only, terminus excluded), today first, then with +24 h.
List<String> _bruteForceBoard(List<Trip> trips, String placeId, num t, {int perGroup = 3, int horizon = 7200}) {
  final sorted = sortTripsByStart(trips);
  final results = <(int, int, Trip, num)>[]; // (arrival on the board's day, trip index, trip, wait)
  for (var i = 0; i < sorted.length; i++) {
    final trip = sorted[i];
    final s = trip.stopIds.indexOf(placeId);
    if (s < 0 || s == trip.length - 1) continue;
    for (final offset in const [0, secondsPerDay]) {
      final now = t + offset;
      if (trip.departures[s] >= now && trip.arrivals[s] <= now + horizon) {
        results.add((trip.arrivals[s] - offset, i, trip, trip.arrivals[s] - now));
        break;
      }
    }
  }
  results.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
  final perKey = <String, int>{};
  return [
    for (final (arrival, _, trip, wait) in results)
      if ((perKey['${trip.lineId}|${trip.to}'] = (perKey['${trip.lineId}|${trip.to}'] ?? 0) + 1) <= perGroup)
        '${trip.id}@$arrival/${wait < 0 ? 0 : wait}',
  ];
}

List<String> _board(TransitEngine engine, String placeId, num t, {int perGroup = 3, int horizon = 7200}) => [
      for (final d in engine.departures(placeId, t, perGroup: perGroup, horizon: horizon))
        '${d.trip.id}@${d.arrivalTime}/${d.waitSeconds}',
    ];

void main() {
  group('vehicleState', () {
    final trip = _trip('t1', ['a', 'b', 'c'], [36000, 36300, 36600], [36000, 36330, 36600]);
    final engine = TransitEngine([trip], _places());

    test('null before the start and after the terminus', () {
      expect(engine.vehicleState(trip, 35999), isNull);
      expect(engine.vehicleState(trip, 36601), isNull);
    });

    test('stopped at the first stop at the start time', () {
      final s = engine.vehicleState(trip, 36000)!;
      expect(s.status, VehicleStatus.stopped);
      expect(s.stopIndex, 0);
      expect(s.currentStopId, 'a');
      expect(s.nextStopId, 'b');
      expect(s.secondsToNext, 300);
      expect(s.speed, 0);
      expect(s.angle, 0); // a -> b is due north
      expect(s.progress, 0.0);
    });

    test('moving halfway through a segment', () {
      final s = engine.vehicleState(trip, 36150)!;
      expect(s.status, VehicleStatus.moving);
      expect(s.stopIndex, 0);
      expect(s.lat, closeTo(45.465, 1e-9));
      expect(s.lon, closeTo(9.18, 1e-9));
      expect(s.segmentProgress, closeTo(0.5, 1e-12));
      expect(s.progress, closeTo(0.25, 1e-12));
      expect(s.secondsToNext, 150);
      // ~1112 m in 300 s ≈ 13.3 km/h
      expect(s.speed, 13);
    });

    test('stopped during the dwell, then moving towards the next stop', () {
      final dwell = engine.vehicleState(trip, 36320)!;
      expect(dwell.status, VehicleStatus.stopped);
      expect(dwell.currentStopId, 'b');
      expect(dwell.angle, 90); // b -> c is due east
      final leaving = engine.vehicleState(trip, 36331)!;
      expect(leaving.status, VehicleStatus.moving);
      expect(leaving.stopIndex, 1);
    });

    test('stopped at the terminus with nothing ahead', () {
      final s = engine.vehicleState(trip, 36600)!;
      expect(s.status, VehicleStatus.stopped);
      expect(s.stopIndex, 2);
      expect(s.nextStopId, isNull);
      expect(s.secondsToNext, 0);
      expect(s.progress, 1.0);
      expect(s.terminusArrival, 36600);
    });

    test('a moving vehicle between unknown places is not shown; a stopped one falls back', () {
      final ghost = _trip('g', ['a', 'zz'], [36000, 36300], [36000, 36300]);
      final e = TransitEngine([ghost], _places());
      expect(e.vehicleState(ghost, 36100), isNull);
      final atUnknown = e.vehicleState(ghost, 36300)!;
      expect(atUnknown.lat, 45.4642);
      expect(atUnknown.lon, 9.19);
    });

    test('zero running time between two stops: still at the first one, like the JS engine', () {
      // GTFS can give two consecutive stops the same minute: departure(b) == arrival(c).
      final quick = _trip('q', ['a', 'b', 'c'], [36000, 36300, 36300], [36000, 36300, 36400]);
      final e = TransitEngine([quick], _places());
      expect(e.vehicleState(quick, 36300)!.currentStopId, 'b');
      expect(e.vehicleState(quick, 36350)!.currentStopId, 'c');
    });

    test('single-stop trip', () {
      final one = _trip('one', ['a'], [36000], [36060]);
      final s = TransitEngine([one], _places()).vehicleState(one, 36030)!;
      expect(s.status, VehicleStatus.stopped);
      expect(s.progress, 1.0);
    });
  });

  group('activeVehicles', () {
    test('trips running past 27:00 show up early in the service day', () {
      final late = _trip('late', ['a', 'b'], [96000, 98000], [96000, 98000]);
      final engine = TransitEngine([late], _places());
      expect(engine.activeVehicles(96500).map((v) => v.tripId), ['late']);
      // 03:10 = 11,400 s; + 24 h = 97,800 s, still before the arrival at 98,000.
      final early = engine.activeVehicles(11400);
      expect(early.map((v) => v.tripId), ['late']);
      expect(early.single.secondsToNext, 200);
      expect(engine.activeVehicles(11700), isEmpty);
    });

    test('same vehicles as checking every trip (synthetic weekday metro)', () {
      final trips = newScheduler().generateMetroSchedule(DayType.weekday);
      final places = metroPlaces();
      final engines = [
        TransitEngine(trips, places),
        TransitEngine(trips, places, bucketSeconds: 37),
        TransitEngine(trips, places, bucketSeconds: 3600),
      ];
      for (var t = serviceDayStart; t < serviceDayEnd; t += 97) {
        final expected = _bruteForce(trips, t);
        for (final engine in engines) {
          expect(engine.activeVehicles(t).map((v) => v.tripId).toList(), expected, reason: 't=$t');
        }
      }
    });

    test('same vehicles as checking every trip (surface line 90, fractional times)', () {
      final trips = newScheduler().generateSurfaceSchedule('90', DayType.weekday);
      final engine = TransitEngine(trips, surfacePlaces());
      for (var t = serviceDayStart + 0.5; t < serviceDayEnd; t += 131.25) {
        expect(engine.activeVehicles(t).map((v) => v.tripId).toList(), _bruteForce(trips, t), reason: 't=$t');
      }
    });

    test('countActive filters by line', () {
      final trips = [
        _trip('x', ['a', 'b'], [36000, 36600], [36000, 36600], lineId: 'L1'),
        _trip('y', ['b', 'c'], [36000, 36600], [36000, 36600], lineId: 'L2'),
        _trip('z', ['a', 'c'], [36100, 36700], [36100, 36700], lineId: 'L1'),
      ];
      final engine = TransitEngine(trips, _places());
      expect(engine.countActive('L1', 36200), 2);
      expect(engine.countActive('L2', 36200), 1);
      expect(engine.countActive('L3', 36200), 0);
    });

    test('trips are kept sorted by start time, ties in input order', () {
      final trips = [
        _trip('second', ['a', 'b'], [36100, 36600], [36100, 36600]),
        _trip('tieA', ['a', 'b'], [36000, 36600], [36000, 36600]),
        _trip('tieB', ['a', 'b'], [36000, 36600], [36000, 36600]),
      ];
      final engine = TransitEngine(trips, _places());
      expect(engine.trips.map((t) => t.id), ['tieA', 'tieB', 'second']);
      expect(engine.activeVehicles(36200).map((v) => v.tripId), ['tieA', 'tieB', 'second']);
    });
  });

  group('departures', () {
    final places = _places();

    test('next trips, grouped by line and destination, limited per group', () {
      final trips = [
        for (var i = 0; i < 5; i++)
          _trip('c$i', ['a', 'b', 'c'], [36000 + i * 600, 36300 + i * 600, 36600 + i * 600],
              [36030 + i * 600, 36330 + i * 600, 36600 + i * 600]),
        _trip('r0', ['c', 'b', 'a'], [36100, 36400, 36700], [36100, 36400, 36700], to: 'A'),
      ];
      final engine = TransitEngine(trips, places);
      final board = engine.departures('b', 36000, perGroup: 2);
      expect(board.map((d) => d.trip.id), ['c0', 'r0', 'c1']);
      expect(board.first.waitSeconds, 300);
      expect(board.first.atPlatform, isFalse);
      expect(board.first.destination, 'C');
    });

    test('a vehicle at the stop has wait 0 and is at the platform', () {
      final trip = _trip('t', ['a', 'b', 'c'], [36000, 36300, 36600], [36000, 36330, 36600]);
      final board = TransitEngine([trip], places).departures('b', 36310);
      expect(board.single.waitSeconds, 0);
      expect(board.single.atPlatform, isTrue);
      expect(TransitEngine([trip], places).departures('b', 36331), isEmpty);
    });

    test('trips ending at the place are not departures', () {
      final trip = _trip('t', ['a', 'b', 'c'], [36000, 36300, 36600], [36000, 36330, 36600]);
      expect(TransitEngine([trip], places).departures('c', 36000), isEmpty);
    });

    test('horizon limits how far ahead the board looks', () {
      final trip = _trip('t', ['a', 'b'], [40000, 40300], [40000, 40300]);
      final engine = TransitEngine([trip], places);
      expect(engine.departures('a', 36000), isNotEmpty); // 4000 s < 7200 s
      expect(engine.departures('a', 36000, horizon: 3600), isEmpty);
    });

    test('early-morning boards include trips that run past 27:00', () {
      final late = _trip('late', ['a', 'b', 'c'], [96000, 97500, 98000], [96000, 97520, 98000]);
      final board = TransitEngine([late], places).departures('b', 11000);
      // 11,000 + 86,400 = 97,400: the arrival at b is 100 s later.
      expect(board.single.waitSeconds, 100);
      expect(board.single.arrivalTime, 97500 - secondsPerDay);
      expect(board.single.departureTime, 97520 - secondsPerDay);
    });

    test('only the first visit of a loop line counts', () {
      final loop = _trip('loop', ['a', 'b', 'a', 'c'], [36000, 36300, 36600, 36900], [36000, 36300, 36600, 36900]);
      final board = TransitEngine([loop], places).departures('a', 35000);
      expect(board.single.arrivalTime, 36000);
    });

    test('with a horizon near 24 h a trip matching both passes is listed once, from today', () {
      final late = _trip('late', ['a', 'b', 'c'], [96000, 97500, 98000], [96000, 97520, 98000]);
      final board = TransitEngine([late], places).departures('b', 10800, horizon: 90000);
      expect(board.single.arrivalTime, 97500);
      expect(board.single.waitSeconds, 97500 - 10800);
      expect(
        _board(TransitEngine([late], places), 'b', 10800, horizon: 90000),
        _bruteForceBoard([late], 'b', 10800, horizon: 90000),
      );
    });

    test('a long dwell that starts inside the horizon and ends after it is on the board', () {
      // Arrival at b 7,000 s ahead (inside the 7,200 s horizon), departure 7,400 s ahead.
      final dwell = _trip('d', ['a', 'b', 'c'], [42000, 43000, 44000], [42000, 43400, 44000]);
      final engine = TransitEngine([dwell], places);
      expect(engine.departures('b', 36000).single.waitSeconds, 7000);
      expect(engine.departures('b', 36000, horizon: 6999), isEmpty);
    });

    test('same boards as checking every trip (synthetic weekday metro)', () {
      final trips = newScheduler().generateMetroSchedule(DayType.weekday);
      final engine = TransitEngine(trips, metroPlaces());
      final ids = trips.expand((t) => t.stopIds).toSet().toList()..sort();
      var checked = 0;
      for (var p = 0; p < ids.length; p += 7) {
        for (var t = serviceDayStart; t < serviceDayEnd; t += 1777) {
          final expected = _bruteForceBoard(trips, ids[p], t);
          expect(_board(engine, ids[p], t), expected, reason: '${ids[p]} t=$t');
          checked += expected.length;
        }
      }
      expect(checked, greaterThan(1000));
    });

    test('same boards as checking every trip (surface lines with dwells, early morning, small horizon)', () {
      final scheduler = newScheduler();
      final trips = [
        for (final line in ['90', '91', '15', '125']) ...scheduler.generateSurfaceSchedule(line, DayType.weekday),
      ];
      final engine = TransitEngine(trips, surfacePlaces());
      final ids = trips.expand((t) => t.stopIds).toSet().toList()..sort();
      for (var p = 0; p < ids.length; p += 11) {
        for (final t in [serviceDayStart, serviceDayStart + 1800.5, 30000, 61234.25, 86000, serviceDayEnd - 1]) {
          for (final horizon in [600, 7200]) {
            expect(
              _board(engine, ids[p], t, horizon: horizon, perGroup: 2),
              _bruteForceBoard(trips, ids[p], t, horizon: horizon, perGroup: 2),
              reason: '${ids[p]} t=$t horizon=$horizon',
            );
          }
        }
      }
    });
  });
}
