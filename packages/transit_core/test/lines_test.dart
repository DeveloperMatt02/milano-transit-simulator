// Unit tests of LineRoutes (routes, stops, termini and headway of a line from its trips) and of
// the engine's vehicle count per line.
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:transit_core/transit_core.dart';

import 'support/data.dart';

/// A north-south line: a trunk n-m-c, then branch A (s, a) and branch B (b) after c.
PlaceRegistry _places() =>
    PlaceRegistry()..addAll(const [
      Place(id: 'n', name: 'North', lat: 45.50, lon: 9.19),
      Place(id: 'm', name: 'Middle', lat: 45.48, lon: 9.19),
      Place(id: 'c', name: 'Centre', lat: 45.46, lon: 9.19),
      Place(id: 's', name: 'South', lat: 45.44, lon: 9.18),
      Place(id: 'a', name: 'Branch A', lat: 45.42, lon: 9.17),
      Place(id: 'b', name: 'Branch B', lat: 45.43, lon: 9.22),
    ]);

/// A trip leaving its first stop at [start] (seconds), two minutes between stops.
Trip _trip(String id, List<String> stops, int start, {String line = 'X', String? to}) => Trip(
  id: id,
  lineId: line,
  mode: TransitMode.bus,
  from: stops.first,
  to: to ?? stops.last,
  stopIds: stops,
  arrivals: Int32List.fromList([for (var i = 0; i < stops.length; i++) start + i * 120]),
  departures: Int32List.fromList([for (var i = 0; i < stops.length; i++) start + i * 120]),
);

const _h6 = 6 * 3600;

/// Outbound: 6 trips to A (06:00, every 10 min), 4 to B (06:05, every 10 min), 1 short turn to
/// m; inbound: 5 from A and 3 from B, in the same hour; one trip of another line.
List<Trip> _day() => [
  for (var k = 0; k < 6; k++) _trip('a$k', const ['n', 'm', 'c', 's', 'a'], _h6 + k * 600, to: 'A'),
  for (var k = 0; k < 4; k++) _trip('b$k', const ['n', 'm', 'c', 'b'], _h6 + 300 + k * 600, to: 'B'),
  _trip('short', const ['n', 'm'], _h6 + 100),
  for (var k = 0; k < 5; k++) _trip('ra$k', const ['a', 's', 'c', 'm', 'n'], _h6 + 60 + k * 600, to: 'N'),
  for (var k = 0; k < 3; k++) _trip('rb$k', const ['b', 'c', 'm', 'n'], _h6 + 200 + k * 600, to: 'N'),
  _trip('other', const ['n', 'c'], _h6, line: 'Y'),
];

void main() {
  group('LineRoutes', () {
    final routes = LineRoutes.fromTrips('X', _day(), _places());

    test('distinct patterns, busiest first, with their trips and destination', () {
      expect(
        [for (final p in routes.patterns) (p.stopIds.join(), p.trips, p.to)],
        [('nmcsa', 6, 'A'), ('ascmn', 5, 'N'), ('nmcb', 4, 'B'), ('bcmn', 3, 'N'), ('nm', 1, 'm')],
      );
    });

    test('directions from the ends of the busiest pattern; short turns are not major', () {
      expect(routes.outbound.map((p) => p.stopIds.join()), ['nmcsa', 'nmcb']); // the short turn is 1 of 11
      expect(routes.inbound.map((p) => p.stopIds.join()), ['ascmn', 'bcmn']);
      expect(routes.major, hasLength(4));
    });

    test('stops of the main direction: the busiest pattern, then its branches', () {
      expect(routes.stops, ['n', 'm', 'c', 's', 'a', 'b']);
      expect(routes.termini, ('n', 'a'));
    });

    test('headway at the middle of the busiest pattern counts both branches, not the other direction', () {
      // Passes at c: A at 06:04, 06:14 … 06:54; B at 06:09 … 06:39.
      expect(routes.headway(_h6 + 1800), 333); // 10 passes in the hour: 50 min / 9
      expect(routes.headway(_h6 + 1800, window: 1200), 300); // 06:24, 06:29, 06:34, 06:39
      // One pass in the window: the gap around the time (06:44 -> 06:54).
      expect(routes.headway(_h6 + 3000, window: 600), 600);
    });

    test('no headway before the first pass or after the last', () {
      expect(routes.headway(_h6 + 200), isNull);
      expect(routes.headway(_h6 + 3600), isNull);
    });

    test('no headway in a gap longer than two hours (a night line during the day)', () {
      final night = LineRoutes.fromTrips('X', [
        _trip('early', const ['n', 'm', 'c'], 3600),
        _trip('late', const ['n', 'm', 'c'], 25 * 3600),
      ], _places());
      expect(night.headway(8 * 3600), isNull);
      expect(night.headway(8 * 3600, maxGap: 30 * 3600), 24 * 3600);
    });

    test('no headway in a long gap even with three passes in the window, and one at the first pass', () {
      // F4 review (Gemini #4). Passes (at m, the middle stop) at 03:15, 03:25, 03:35, then 23:30.
      final gap = LineRoutes.fromTrips('X', [
        for (final start in const [11580, 12180, 12780, 84480]) _trip('g$start', const ['n', 'm', 'c'], start),
      ], _places());
      expect(gap.headway(12600), 600); // 03:30, in service
      expect(gap.headway(13200), isNull); // 03:40: the next vehicle is at 23:30
      expect(gap.headway(83400), isNull); // 23:10
      // Every 40 minutes from 06:00: at 06:00 itself the line runs.
      final sparse = LineRoutes.fromTrips('X', [
        for (var k = 0; k < 3; k++) _trip('s$k', const ['n', 'm', 'c'], _h6 - 120 + k * 2400),
      ], _places());
      expect(sparse.headway(_h6), 2400);
    });

    test('a line without trips', () {
      final none = LineRoutes.fromTrips('Z', _day(), _places());
      expect(none.isEmpty, isTrue);
      expect(none.stops, isEmpty);
      expect(none.termini, isNull);
      expect(none.headway(_h6), isNull);
    });

    test('a loop is one direction', () {
      final loop = LineRoutes.fromTrips('L', [
        for (var k = 0; k < 3; k++) _trip('l$k', const ['n', 'c', 'b', 'n'], _h6 + k * 600, line: 'L'),
        for (var k = 0; k < 2; k++) _trip('r$k', const ['n', 'b', 'c', 'n'], _h6 + k * 600, line: 'L'),
      ], _places());
      expect(loop.outbound, hasLength(2));
      expect(loop.inbound, isEmpty);
    });

    test('synthetic M1 on a weekday: both branches listed, trunk headway of the service levels', () {
      final trips = newScheduler().generateMetroSchedule(DayType.weekday);
      final m1 = LineRoutes.fromTrips('M1', trips, metroPlaces());
      final names = [for (final id in m1.stops) metroNetwork.stations[id]!.name];
      expect(names, containsAll(['Sesto 1° Maggio', 'Rho Fieramilano', 'Bisceglie']));
      // In whole minutes, as the line details show it, within a time band.
      for (final hour in [8.5, 10.5, 18.0]) {
        final t = hour * 3600;
        expect(jsRound(m1.headway(t)! / 60), jsRound(newScheduler().headway('M1', t, DayType.weekday) / 60));
      }
    });
  });

  test('activeCountsByLine agrees with countActive', () {
    final trips = newScheduler().generateMetroSchedule(DayType.weekday);
    final engine = TransitEngine(trips, metroPlaces());
    const t = 8 * 3600;
    final counts = engine.activeCountsByLine(t);
    expect(counts.keys, containsAll(['M1', 'M2', 'M3', 'M4', 'M5']));
    for (final line in counts.keys) {
      expect(counts[line], engine.countActive(line, t));
    }
    expect(counts.values.fold<int>(0, (a, b) => a + b), engine.activeVehicles(t).length);
  });
}
