import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/data/files.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:transit_core/transit_core.dart';

import 'support/files.dart';

void main() {
  final synthetic = syntheticFiles();
  final gtfs = fixtureGtfs();

  ServiceDay build(CivilDate date, {GtfsFiles? files}) =>
      buildServiceDay(DayRequest(date: date, synthetic: synthetic, gtfs: files));

  test('without a dataset every line is estimated, with one notice for the app', () {
    final day = build(CivilDate(2026, 12, 9)); // a Wednesday (7 December is Sant'Ambrogio)
    expect(day.gtfsLoaded, isFalse);
    expect(day.schedule.feedCoversDate, isFalse);
    expect(day.schedule.sources['M1'], TimetableSource.synthetic);
    expect(day.schedule.dayType, DayType.weekday);
    expect(day.engine.activeVehicles(8 * 3600).where((v) => v.trip.mode == TransitMode.metro), isNotEmpty);
  });

  test('a valid feed: GTFS lines, lines missing from it hidden (ADR 0006)', () {
    final day = build(CivilDate(2026, 10, 6), files: gtfs);
    expect(day.feedVersion, '999');
    expect(day.schedule.feedCoversDate, isTrue);
    expect(day.schedule.sources['M1'], TimetableSource.gtfs);
    expect(day.schedule.sources['15'], TimetableSource.gtfs);
    expect(day.schedule.sources['M2'], TimetableSource.none);
    // Not shown means not drawn either: only M1 and its stations.
    expect(day.metroLines.map((l) => l.id), ['M1']);
    expect(day.metroStations.map((s) => s.place.id), isNot(contains('tricolore'))); // M4 only
    final duomo = day.metroStations.firstWhere((s) => s.place.id == 'duomo');
    expect(duomo.lines, ['M1']); // M3 is not drawn
    expect(duomo.isInterchange, isFalse);
  });

  test('a line past its coverage is estimated, with a notice on the line', () {
    final day = build(CivilDate(2026, 10, 9), files: gtfs);
    expect(day.schedule.feedCoversDate, isTrue);
    expect(day.schedule.sources['15'], TimetableSource.synthetic);
    expect(day.schedule.estimatedLines, contains('15'));
  });

  test('an expired saved dataset: every line estimated, app-wide notice', () {
    final day = build(CivilDate(2026, 11, 2), files: gtfs);
    expect(day.gtfsLoaded, isTrue);
    expect(day.schedule.feedCoversDate, isFalse);
    expect(day.schedule.sources['M1'], TimetableSource.synthetic);
  });

  test('a dataset that does not parse is reported and the day is estimated', () {
    final broken = GtfsFiles(meta: gtfs.meta, network: gtfs.network, timetable: '{"version": 1}', shapes: gtfs.shapes);
    final day = build(CivilDate(2026, 10, 6), files: broken);
    expect(day.gtfsError, isNotNull);
    expect(day.gtfsLoaded, isFalse);
    expect(day.schedule.sources['M1'], TimetableSource.synthetic);
  });

  test('metro lines are drawn with the coordinates the engine uses', () {
    final day = build(CivilDate(2026, 12, 9));
    expect(day.metroLines.map((l) => l.id), containsAll(['M1', 'M2', 'M3', 'M4', 'M5']));
    final m1 = day.metroLines.firstWhere((l) => l.id == 'M1');
    expect(m1.paths.every((p) => p.length > 1), isTrue);
    final station = day.metroStations.firstWhere((s) => s.place.id == 'duomo');
    expect(m1.paths.expand((p) => p), contains((station.place.lat, station.place.lon)));
    expect(station.lines, ['M1', 'M3']);
    expect(station.isInterchange, isTrue);
    // Lines through each place today (stations and surface stops), and their modes.
    expect(day.placeLines['duomo'], containsAll(['M1', 'M3']));
    expect(day.lineModes['M1'], TransitMode.metro);
    expect(day.lineModes.values, contains(TransitMode.tram));
    expect(day.placeLines.length, greaterThan(1000));
  });

  test('in the background (an isolate on the VM) the result is the same', () async {
    final date = CivilDate(2026, 10, 6);
    final background = await buildServiceDayInBackground(DayRequest(date: date, synthetic: synthetic, gtfs: gtfs));
    final here = build(date, files: gtfs);
    expect(background.schedule.trips.length, here.schedule.trips.length);
    expect(background.engine.activeVehicles(8 * 3600).length, here.engine.activeVehicles(8 * 3600).length);
  });
}
