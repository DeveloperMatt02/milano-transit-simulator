// Lines, stations and vehicles along the streets and tunnels (StopPaths), as the app draws them.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/data/files.dart';
import 'package:milano_transit/src/map/geojson.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/theme/noorda.dart';
import 'package:transit_core/transit_core.dart';

import 'support/files.dart';

/// Metres from a point to a drawn line.
double _off(double lat, double lon, Iterable<(double, double)> line) {
  const metres = 111195.0;
  final cos = math.cos(45.46 * math.pi / 180);
  var best = double.infinity;
  (double, double)? from;
  for (final (pLat, pLon) in line) {
    final to = ((pLon - lon) * metres * cos, (pLat - lat) * metres);
    if (from != null) {
      final (dx, dy) = (to.$1 - from.$1, to.$2 - from.$2);
      final squared = dx * dx + dy * dy;
      final t = squared == 0 ? 0.0 : (-(from.$1 * dx + from.$2 * dy) / squared).clamp(0.0, 1.0);
      best = math.min(best, math.sqrt(math.pow(from.$1 + t * dx, 2) + math.pow(from.$2 + t * dy, 2)));
    }
    from = to;
  }
  return best;
}

List<List<(double, double)>> _lines(Json collection) => [
  for (final f in collection['features'] as List<Json>)
    [
      for (final point in (f['geometry'] as Json)['coordinates'] as List<dynamic>)
        ((point as List<dynamic>)[1] as double, point[0] as double),
    ],
];

void main() {
  final synthetic = syntheticFiles();
  ServiceDay build(CivilDate date, {GtfsFiles? gtfs}) =>
      buildServiceDay(DayRequest(date: date, synthetic: synthetic, gtfs: gtfs));
  final day = build(CivilDate(2026, 12, 9)); // no dataset: the estimated timetable

  test('metro lines are drawn along the tunnels, and every train runs on its line', () {
    for (final line in day.metroLines) {
      final points = line.paths.fold(0, (sum, path) => sum + path.length);
      expect(points, greaterThan(60), reason: line.id); // more than its stations
    }
    final drawn = {for (final line in day.metroLines) line.id: line.paths};
    for (final v in day.engine.activeVehicles(8.25 * 3600)) {
      if (v.trip.mode != TransitMode.metro) continue;
      final off = drawn[v.lineId]!.map((path) => _off(v.lat, v.lon, path)).reduce(math.min);
      expect(off, lessThan(40), reason: '${v.tripId} at ${v.currentStopId}'); // the two tracks
    }
  });

  test('a station is on its line; platforms far apart have a dot each', () {
    final lines = {for (final line in day.metroLines) line.id: line.paths};
    for (final station in day.metroStations) {
      expect({for (final dot in station.dots) ...dot.lines}, station.lines.toSet());
      for (final dot in station.dots) {
        for (final line in dot.lines) {
          final off = lines[line]!.map((path) => _off(dot.lat, dot.lon, path)).reduce(math.min);
          expect(off, lessThan(25), reason: '${station.place.name} on $line');
        }
      }
    }
    final loreto = day.metroStations.firstWhere((s) => s.place.id == 'loreto');
    expect(
      loreto.dots.map((d) => d.lines),
      unorderedEquals([
        ['M1'],
        ['M2'],
      ]),
    );
    expect(day.positionsOf('loreto'), hasLength(2));
    expect(day.positionsOf('loreto', lineId: 'M2'), hasLength(1));
    // One feature each, both opening the same board.
    final features = metroStationsGeoJson(day, noordaLight)['features'] as List<Json>;
    expect(features.where((f) => (f['properties'] as Json)['id'] == 'loreto'), hasLength(2));
  });

  test('a surface line is drawn along the streets, with its stops beside it', () {
    final shown = shownLineGeoJson(day, '15', noordaLight);
    final routes = _lines(shown.routes);
    final stops = shown.stops['features'] as List<Json>;
    expect(routes.fold(0, (sum, r) => sum + r.length), greaterThan(stops.length * 2));
    for (final stop in stops) {
      final [lon, lat] = (stop['geometry'] as Json)['coordinates'] as List<double>;
      expect(routes.map((r) => _off(lat, lon, r)).reduce(math.min), lessThan(80), reason: '${stop['properties']}');
    }
    final bounds = shownLineBounds(day, '15')!;
    for (final (lat, lon) in routes.expand((r) => r)) {
      expect(bounds.contains(lat, lon), isTrue);
    }
  });

  test('positions of a surface stop and of an unknown place', () {
    final stop = day.schedule.trips.firstWhere((t) => t.lineId == '15').stopIds.first;
    final place = day.engine.places[stop]!;
    expect(day.positionsOf(stop), [(place.lat, place.lon)]);
    expect(day.positionsOf('nowhere'), isEmpty);
  });

  test('where the way is not known the line goes straight, without doubling back', () {
    final places = PlaceRegistry()
      ..addAll([
        for (final (i, id) in ['a', 'b', 'c', 'd'].indexed) Place(id: id, name: id, lat: 45.46 + i / 1000, lon: 9.19),
      ]);
    TransitEngine engine(Map<String, String> paths) =>
        TransitEngine(const [], places, paths: StopPaths.fromJson({'precision': 5, 'paths': paths}));
    // b to c by a street 8 m aside: straight to its start and from its end, not through b and c.
    final known = engine({'b>c': 'gbntGc}aw@gE?'});
    expect(routePoints(known, ['a', 'b', 'c', 'd']), [
      (45.46, 9.19),
      (45.461, 9.1901),
      (45.462, 9.1901),
      (45.463, 9.19),
    ]);
    expect(routePoints(known, ['b', 'c']), [(45.461, 9.1901), (45.462, 9.1901)]);
    expect(routePoints(engine({}), ['a', 'b', 'c', 'd']), hasLength(4));
    expect(routePoints(engine({}), ['a', 'x', 'c']), [(45.46, 9.19), (45.462, 9.19)]);
    expect(routePoints(engine({}), ['a']), isEmpty);
  });

  test("a dataset's own paths come first, the carried ones fill in", () {
    GtfsFiles edited(void Function(Json shapes) edit) {
      final files = fixtureGtfs();
      final shapes = jsonDecode(files.shapes) as Json;
      edit(shapes);
      return GtfsFiles(
        meta: files.meta,
        network: files.network,
        timetable: files.timetable,
        shapes: jsonEncode(shapes),
      );
    }

    final date = CivilDate(2026, 10, 6);
    final own = build(date, gtfs: fixtureGtfs()).engine;
    expect(own.paths.between('alfa', 'beta'), isNotNull); // the fixture's
    expect(own.paths.between('duomo', 'cordusio'), isNotNull); // the carried copy's

    // Built before the paths were added, and as release 426 with every shape collapsed.
    final before = build(date, gtfs: edited((s) => s.remove('paths')));
    expect(before.gtfsError, isNull);
    expect(before.engine.paths.between('alfa', 'beta'), isNull);
    expect(before.engine.paths.between('duomo', 'cordusio'), isNotNull);
    final collapsed = build(date, gtfs: edited((s) => (s['paths'] as Json).updateAll((_, _) => 'oAdxqY??')));
    for (final v in collapsed.engine.activeVehicles(5.6 * 3600)) {
      expect(v.lat, inInclusiveRange(45.2, 45.8), reason: v.tripId);
    }
  });
}
