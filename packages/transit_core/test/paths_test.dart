// Vehicles along the streets and tunnels (StopPaths) instead of straight from stop to stop.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:transit_core/transit_core.dart';

import 'support/data.dart';

/// `a` to `b` round a corner: 0.01° north (1,112 m), then 0.01° east (780 m).
const _corner = [(45.46, 9.18), (45.47, 9.18), (45.47, 9.19)];

String _encode(List<(double, double)> points) {
  final out = StringBuffer();
  var (lat, lon) = (0, 0);
  for (final (pLat, pLon) in points) {
    final (iLat, iLon) = ((pLat * 1e5).round(), (pLon * 1e5).round());
    for (final delta in [iLat - lat, iLon - lon]) {
      var value = delta < 0 ? ~(delta << 1) : delta << 1;
      while (value >= 0x20) {
        out.writeCharCode((0x20 | (value & 0x1F)) + 63);
        value >>= 5;
      }
      out.writeCharCode(value + 63);
    }
    (lat, lon) = (iLat, iLon);
  }
  return '$out';
}

StopPaths _paths(Map<String, List<(double, double)>> paths) => StopPaths.fromJson({
  'precision': 5,
  'paths': {for (final MapEntry(:key, :value) in paths.entries) key: _encode(value)},
});

Trip _trip(List<String> stops, List<int> arrivals, [List<int>? departures]) => Trip(
  id: 't',
  lineId: 'X1',
  mode: TransitMode.bus,
  from: 'A',
  to: 'C',
  stopIds: stops,
  arrivals: Int32List.fromList(arrivals),
  departures: Int32List.fromList(departures ?? arrivals),
);

final _places =
    PlaceRegistry()..addAll(const [
      Place(id: 'a', name: 'A', lat: 45.4601, lon: 9.1801), // the post, a few metres from the street
      Place(id: 'b', name: 'B', lat: 45.4701, lon: 9.1901),
      Place(id: 'c', name: 'C', lat: 45.4701, lon: 9.2001),
    ]);

void main() {
  group('StopPath', () {
    final path = StopPath(_corner);

    test('length, and positions by distance rather than by point', () {
      expect(path.length, closeTo(1112 + 780, 2));
      final (lat, lon, angle) = path.at(0.5); // 946 m: still on the way north
      expect(lat, closeTo(45.4685, 1e-4));
      expect(lon, 9.18);
      expect(angle, 0);
      final (lat2, lon2, angle2) = path.at(0.75);
      expect(lat2, 45.47);
      expect(lon2, closeTo(9.1839, 1e-4));
      expect(angle2, 90);
    });

    test('the ends', () {
      expect((path.at(0).$1, path.at(0).$2), path.start);
      final (lat, lon, _) = path.at(1);
      expect(lat, closeTo(path.end.$1, 1e-9));
      expect(lon, closeTo(path.end.$2, 1e-9));
    });

    test('repeated points and a path that goes nowhere', () {
      final repeated = StopPath(const [(45.46, 9.18), (45.46, 9.18), (45.47, 9.18), (45.47, 9.18)]);
      expect(repeated.at(0).$3, 0);
      expect(repeated.at(0.5).$1, closeTo(45.465, 1e-9));
      final still = StopPath(const [(45.46, 9.18), (45.46, 9.18)]);
      expect((still.at(0.5).$1, still.at(0.5).$2), (45.46, 9.18));
      expect(() => StopPath(const [(45.46, 9.18)]), throwsArgumentError);
    });
  });

  group('StopPaths', () {
    test('by direction, from a dataset first and then from the copy the app carries', () {
      final feed = _paths({'a>b': _corner});
      final carried = _paths({
        'a>b': const [(45.46, 9.18), (45.47, 9.19)],
        'b>a': _corner.reversed.toList(),
      });
      final paths = feed.orElse(carried);
      expect(paths.between('a', 'b')!.points, _corner);
      expect(paths.between('b', 'a')!.start, _corner.last);
      expect(paths.between('b', 'c'), isNull);
      expect(identical(paths.between('a', 'b'), paths.between('a', 'b')), isTrue);
    });

    test('a dataset without paths, or no dataset', () {
      expect(StopPaths.fromJson(null).between('a', 'b'), isNull);
      expect(StopPaths.fromJson(const {'version': 1, 'precision': 5, 'shapes': <String>[]}).between('a', 'b'), isNull);
      expect(fixtureDataset().paths.between('alfa', 'beta')!.points.length, greaterThanOrEqualTo(2));
    });
  });

  group('TransitEngine', () {
    final trip = _trip(['a', 'b', 'c'], [36000, 36300, 36600], [36000, 36330, 36600]);
    final straight = TransitEngine([trip], _places);
    final engine = TransitEngine([trip], _places, paths: _paths({'a>b': _corner}));

    test('a moving vehicle follows the path, at the speed the path needs', () {
      final v = engine.vehicleState(trip, 36150)!;
      expect(v.lat, closeTo(45.4685, 1e-4));
      expect(v.lon, 9.18);
      expect(v.angle, 0);
      expect(v.speed, 23); // 1,892 m in 300 s
      expect(straight.vehicleState(trip, 36150)!.speed, 16); // 1,356 m as the crow flies
      expect(v.progress, straight.vehicleState(trip, 36150)!.progress);
      expect(v.secondsToNext, 150);
    });

    test('a stopped vehicle is on the street, not at the post of the stop', () {
      final first = engine.vehicleState(trip, 36000)!;
      expect((first.status, first.lat, first.lon, first.angle), (VehicleStatus.stopped, 45.46, 9.18, 0));
      // At b the way ahead is not known: where the way there ended.
      final middle = engine.vehicleState(trip, 36310)!;
      expect((middle.lat, middle.lon), (45.47, 9.19));
      expect(middle.angle, 90); // towards c, straight
    });

    test('where the way is not known: a straight line, as without paths', () {
      final v = engine.vehicleState(trip, 36450)!;
      final s = straight.vehicleState(trip, 36450)!;
      expect((v.lat, v.lon, v.speed, v.angle), (s.lat, s.lon, s.speed, s.angle));
    });

    test('a path that ends away from its stops is not used', () {
      final wrong = TransitEngine(
        [trip],
        _places,
        paths: _paths({
          'a>b': const [(0.00041, -4.48865), (0.00041, -4.48865)], // as the shapes of release 426
          'b>c': const [(45.47, 9.19), (45.48, 9.21)],
        }),
      );
      for (final t in [36000, 36150, 36310, 36450, 36600]) {
        final v = wrong.vehicleState(trip, t)!;
        final s = straight.vehicleState(trip, t)!;
        expect((v.lat, v.lon), (s.lat, s.lon), reason: 't=$t');
      }
    });

    test('trips that share their stop list share its paths', () {
      final stops = ['a', 'b'];
      final trips = [
        _trip(stops, [36000, 36300]),
        _trip(stops, [37000, 37300]),
      ];
      final e = TransitEngine(trips, _places, paths: _paths({'a>b': _corner}));
      expect(identical(e.pathsAlong(trips[0].stopIds), e.pathsAlong(trips[1].stopIds)), isTrue);
    });
  });

  group('the copy the app carries (release 423)', () {
    final carried = StopPaths.fromJson(
      jsonDecode(File('$repoRoot/app/assets/data/stop_paths.json').readAsStringSync()) as Map<String, dynamic>,
    );
    final composer = ScheduleComposer(synthetic: newScheduler());
    final trips = composer.compose(CivilDate(2026, 12, 9)).trips;
    final places = composer.places();
    final straight = TransitEngine(trips, places);
    final engine = TransitEngine(trips, places, paths: carried);

    test('covers the whole metro and nearly every stop pair of the estimated timetable', () {
      final seen = <List<String>>{};
      var (known, all) = (0, 0);
      for (final trip in trips) {
        if (trip.mode == TransitMode.metro) {
          expect(engine.pathsAlong(trip.stopIds), everyElement(isNotNull), reason: trip.id);
        } else if (seen.add(trip.stopIds)) {
          final paths = engine.pathsAlong(trip.stopIds);
          known += paths.nonNulls.length;
          all += paths.length;
        }
      }
      expect(known / all, greaterThan(0.95));
    });

    test('same vehicles as in a straight line, none far away or jumping', () {
      for (final t in [5.5, 8.25, 13.0, 18.0, 24.5]) {
        final a = straight.activeVehicles(t * 3600);
        final b = engine.activeVehicles(t * 3600);
        expect(b.map((v) => v.tripId), a.map((v) => v.tripId));
        final next = {for (final v in engine.activeVehicles(t * 3600 + 1)) v.tripId: v};
        for (final v in b) {
          expect(v.lat, inInclusiveRange(45.2, 45.8), reason: v.tripId);
          expect(v.lon, inInclusiveRange(8.8, 9.6), reason: v.tripId);
          final after = next[v.tripId];
          // In one second: a metro train covers about 22 m; two paths may end a few metres apart.
          if (after != null) expect(haversine(v.lat, v.lon, after.lat, after.lon), lessThan(150), reason: v.tripId);
        }
      }
    });
  });
}
