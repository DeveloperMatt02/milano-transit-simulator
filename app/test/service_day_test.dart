import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/data/files.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:transit_core/transit_core.dart';

import 'support/files.dart';

class _RecordingCache implements GtfsCache {
  _RecordingCache([this.saved]);

  final GtfsFiles? saved;
  final written = <String>[];

  @override
  Future<GtfsFiles?> read() async => saved;

  @override
  Future<void> write(GtfsFiles files) async => written.add(files.builtAt);
}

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

  test('a dataset that parses but cannot be composed is reported and the day is estimated', () {
    // F4 review (Gemini #1): an index out of range passed GtfsDataset.fromJson and failed
    // later, outside the try, leaving the app on "could not be loaded" with no timetable.
    final timetable = jsonDecode(gtfs.timetable) as Map<String, dynamic>;
    ((timetable['trips'] as Map<String, dynamic>)['profile'] as List<dynamic>)[0] = 99;
    final broken = GtfsFiles(
      meta: gtfs.meta,
      network: gtfs.network,
      timetable: jsonEncode(timetable),
      shapes: gtfs.shapes,
    );
    final day = build(CivilDate(2026, 10, 6), files: broken);
    expect(day.gtfsError, isNotNull);
    expect(day.gtfsLoaded, isFalse); // so the bad copy is not saved
    expect(day.schedule.sources['M1'], TimetableSource.synthetic);
  });

  test('meta fields of an unexpected type do not break the day', () {
    final meta = jsonDecode(gtfs.meta) as Map<String, dynamic>;
    meta['attribution'] = ['CC BY 4.0'];
    (meta['feed'] as Map<String, dynamic>).remove('version');
    final odd = GtfsFiles(
      meta: jsonEncode(meta),
      network: gtfs.network,
      timetable: gtfs.timetable,
      shapes: gtfs.shapes,
    );
    final day = build(CivilDate(2026, 10, 6), files: odd);
    expect(day.schedule.sources['M1'], TimetableSource.gtfs);
    expect(day.feedAttribution, isNull);
    expect(day.feedVersion, '?'); // not "null"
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

  group('lines list', () {
    test('without a dataset: every line of the estimate, metro first, numbers by value', () {
      final day = build(CivilDate(2026, 12, 9));
      final ids = day.lines.map((l) => l.id).toList();
      expect(ids.take(5), ['M1', 'M2', 'M3', 'M4', 'M5']);
      expect(ids.length, 5 + 142);
      expect(ids.indexOf('2'), lessThan(ids.indexOf('15')));
      expect(ids.indexOf('90'), lessThan(ids.indexOf('N25'))); // numbers before names
      expect(day.lines.every((l) => l.source == TimetableSource.synthetic), isTrue);
      expect(day.line('2')?.mode, TransitMode.tram);
      expect(day.line('90')?.mode, TransitMode.trolleybus);
    });

    test('a valid feed: its lines only (ADR 0006 hides the others), estimated past coverage', () {
      expect(build(CivilDate(2026, 10, 6), files: gtfs).lines.map((l) => (l.id, l.source)), [
        ('M1', TimetableSource.gtfs),
        ('15', TimetableSource.gtfs),
        ('90', TimetableSource.gtfs),
        ('N25', TimetableSource.gtfs),
      ]);
      expect(build(CivilDate(2026, 10, 9), files: gtfs).line('15')?.source, TimetableSource.synthetic);
    });

    test('a line the feed lists without a timetable on the date is listed as such', () {
      // Renamed to a line the 2024-25 estimate does not know, with its coverage ended.
      final renamed = fixtureGtfs(
        editNetwork: (network) {
          for (final r in network['routes'] as List<dynamic>) {
            if ((r as Map<String, dynamic>)['name'] == '90') {
              r['name'] = '9X';
              r['coverage_end'] = '2026-10-05';
            }
          }
        },
      );
      final line = build(CivilDate(2026, 10, 6), files: renamed).line('9X');
      expect(line?.hasTimetable, isFalse);
      expect(line?.mode, TransitMode.trolleybus);
    });

    test('routes of a line are read once per day', () {
      final day = build(CivilDate(2026, 12, 9));
      final routes = lineRoutesOf(day, '90');
      expect(identical(lineRoutesOf(day, '90'), routes), isTrue);
      expect(routes.stops, isNotEmpty);
      expect(routes.headway(10 * 3600), isNotNull);
    });

    test('natural order of line ids', () {
      final ids = ['N25', '2', 'M1', '15', 'N3', '90', '10', 'Z601', '9X'];
      expect(ids..sort(compareLineIds), ['2', '9X', '10', '15', '90', 'M1', 'N3', 'N25', 'Z601']);
    });
  });

  /// The fixture under another `built_at`; with [timetable], a build that cannot be used.
  GtfsFiles rebuilt(String builtAt, {String? timetable}) => GtfsFiles(
    meta: jsonEncode((jsonDecode(gtfs.meta) as Map<String, dynamic>)..['built_at'] = builtAt),
    network: gtfs.network,
    timetable: timetable ?? gtfs.timetable,
    shapes: gtfs.shapes,
  );
  final broken = rebuilt('broken', timetable: '{"version": 1}');
  final newer = rebuilt('newer');

  group('a downloaded dataset that cannot be used, with a saved copy (F4 review L1)', () {
    final date = CivilDate(2026, 10, 6);

    test('the day comes from the saved copy, with the error of the new one', () {
      final day = buildServiceDay(DayRequest(date: date, synthetic: synthetic, gtfs: broken, savedGtfs: gtfs));
      expect((day.gtfsLoaded, day.feedVersion, day.gtfsBuiltAt), (true, '999', 'fixture'));
      expect(day.gtfsError, isNotNull);
      expect(day.schedule.sources['M1'], TimetableSource.gtfs);
      final usable = buildServiceDay(DayRequest(date: date, synthetic: synthetic, gtfs: newer, savedGtfs: gtfs));
      expect((usable.gtfsBuiltAt, usable.gtfsError), ('newer', null));
    });

    /// The day and what the cache was asked to write, through the providers.
    Future<(ServiceDay, List<String>)> dayThroughProviders(GtfsLoad load) async {
      final cache = _RecordingCache();
      final container = ProviderContainer.test(
        overrides: [
          syntheticFilesProvider.overrideWithValue(AsyncData(synthetic)),
          gtfsLoadProvider.overrideWithValue(AsyncData(load)),
          dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
          gtfsRepositoryProvider.overrideWithValue(
            GtfsRepository(fetch: (name, {build}) => throw UnimplementedError(), cache: cache),
          ),
        ],
      );
      final day = await container.listen(serviceDayProvider(date).future, (_, _) {}).read();
      await Future<void>.delayed(Duration.zero); // the save is not awaited
      return (day, cache.written);
    }

    test('the saved copy is not overwritten by the build that could not be used', () async {
      final (day, written) = await dayThroughProviders(GtfsLoad(broken, GtfsOrigin.network, saved: gtfs));
      expect(day.gtfsBuiltAt, 'fixture');
      expect(written, isEmpty);
      final (_, newerWritten) = await dayThroughProviders(GtfsLoad(newer, GtfsOrigin.network, saved: gtfs));
      expect(newerWritten, ['newer']);
      final (alone, aloneWritten) = await dayThroughProviders(GtfsLoad(broken, GtfsOrigin.network));
      expect(alone.gtfsLoaded, isFalse);
      expect(aloneWritten, isEmpty);
    });
  });

  group('a saved copy at start, then the download (F4 Gemini review #11)', () {
    final date = CivilDate(2026, 10, 6);

    /// The real providers, the fixture saved, and a site that answers once [gate] completes:
    /// with [published], or offline when it is null.
    ProviderContainer containerWith(_RecordingCache cache, Future<void> gate, GtfsFiles? published) =>
        ProviderContainer.test(
          overrides: [
            syntheticFilesProvider.overrideWithValue(AsyncData(synthetic)),
            dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
            gtfsRepositoryProvider.overrideWithValue(
              GtfsRepository(
                fetch: (name, {build}) async {
                  await gate;
                  if (published == null) throw const SocketException('offline');
                  return published[name];
                },
                cache: cache,
              ),
            ),
            // No widgets binding in these tests: the app's resumes are tested in map_screen_test.
            appResumesProvider.overrideWithValue(const Stream.empty()),
          ],
        );

    test('the day comes from the saved copy without waiting for the download', () async {
      final container = containerWith(_RecordingCache(gtfs), Completer<void>().future, newer);
      final day = await container
          .listen(serviceDayProvider(date).future, (_, _) {})
          .read()
          .timeout(const Duration(seconds: 2));
      expect((day.gtfsBuiltAt, day.feedVersion), ('fixture', '999'));
    });

    for (final (what, published, builtAt, written) in [
      ('a newer build: the day is built again from it, and it is saved', newer, 'newer', ['newer']),
      ('a newer build that cannot be used: the day stays on the saved copy, kept', broken, 'fixture', <String>[]),
      ('no network: the day stays as it was', null, 'fixture', <String>[]),
    ]) {
      test(what, () async {
        final gate = Completer<void>();
        final cache = _RecordingCache(gtfs);
        final container = containerWith(cache, gate.future, published);
        final states = <AsyncValue<ServiceDay>>[];
        container.listen(serviceDayProvider(date), (_, next) => states.add(next), fireImmediately: true);
        final first = await container.read(serviceDayProvider(date).future);
        expect(first.gtfsBuiltAt, 'fixture');

        gate.complete();
        final rebuilds = published != null;
        for (var i = 0; i < 200; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          final now = container.read(serviceDayProvider(date)).value;
          if (rebuilds ? !identical(now, first) && now != null : i >= 20) break;
        }
        final day = container.read(serviceDayProvider(date)).requireValue;
        expect(identical(day, first), !rebuilds);
        expect(day.gtfsBuiltAt, builtAt);
        if (published == broken) expect(day.gtfsError, isNotNull); // in the diagnostics
        await Future<void>.delayed(Duration.zero); // the save is not awaited
        expect(cache.written, written);
        // The map keeps the day it has while the next one is built.
        final afterFirst = states.skipWhile((state) => !state.hasValue);
        expect(afterFirst.every((state) => state.hasValue && !state.hasError), isTrue, reason: '$states');
      });
    }
  });

  test('in the background (an isolate on the VM) the result is the same', () async {
    final date = CivilDate(2026, 10, 6);
    final background = await buildServiceDayInBackground(DayRequest(date: date, synthetic: synthetic, gtfs: gtfs));
    final here = build(date, files: gtfs);
    expect(background.schedule.trips.length, here.schedule.trips.length);
    expect(background.engine.activeVehicles(8 * 3600).length, here.engine.activeVehicles(8 * 3600).length);
  });
}
