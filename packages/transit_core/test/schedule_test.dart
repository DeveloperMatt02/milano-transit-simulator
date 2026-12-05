// ScheduleComposer: the per-line, per-day rule of ADR 0004.
import 'package:test/test.dart';
import 'package:transit_core/transit_core.dart';

import 'support/data.dart';

void main() {
  final scheduler = newScheduler();
  final monday = CivilDate(2026, 10, 5);
  const lines = ['M1', '15', '90', 'N25'];

  group('without GTFS', () {
    final composer = ScheduleComposer(synthetic: scheduler);

    test('every known line is synthetic, unknown lines have no data', () {
      final day = composer.compose(monday, lines: ['M1', '15', 'XYZ']);
      expect(day.sources, {
        'M1': TimetableSource.synthetic,
        '15': TimetableSource.synthetic,
        'XYZ': TimetableSource.none,
      });
      expect(day.estimatedLines, ['M1', '15']);
      expect(day.dayType, DayType.weekday);
    });

    test('same trips as the synthetic scheduler, sorted', () {
      final day = composer.compose(monday, lines: ['M1', '90']);
      final m1 = scheduler.generateMetroSchedule(DayType.weekday).where((t) => t.lineId == 'M1');
      final bus = scheduler.generateSurfaceSchedule('90', DayType.weekday);
      expect(day.trips.map((t) => t.id).toSet(), {...m1.map((t) => t.id), ...bus.map((t) => t.id)});
      expect(day.trips, hasLength(m1.length + bus.length));
      for (var i = 1; i < day.trips.length; i++) {
        expect(day.trips[i].startTime, greaterThanOrEqualTo(day.trips[i - 1].startTime));
      }
    });

    test('all lines by default; day type from the calendar', () {
      final day = composer.compose(CivilDate(2026, 12, 7)); // Sant'Ambrogio
      expect(day.dayType, DayType.holiday);
      expect(day.sources.keys.toSet(), composer.lineIds);
      expect(day.sources.values.toSet(), {TimetableSource.synthetic});
    });
  });

  group('with GTFS', () {
    final composer = ScheduleComposer(synthetic: scheduler, gtfs: fixtureDataset());

    test('lines and places from both sources', () {
      expect(composer.lineIds, containsAll(['M1', 'M5', '15', '90', 'N25']));
      final places = composer.places();
      expect(places['duomo'], isNotNull);
      expect(places['alfa'], isNotNull);
      expect(places['101'], isNotNull);
    });

    test('covered lines use GTFS', () {
      final day = composer.compose(monday, lines: lines);
      expect(day.sources.values.toSet(), {TimetableSource.gtfs});
      expect(day.estimatedLines, isEmpty);
      expect(day.trips.map((t) => t.id), ['M1-g0', 'M1-g1', '15-g2', '90-g5', 'N25-g6']);
    });

    test('after its coverage end a line falls back to the synthetic timetable', () {
      final day = composer.compose(CivilDate(2026, 10, 8), lines: lines);
      expect(day.sources['M1'], TimetableSource.gtfs);
      expect(day.sources['15'], TimetableSource.synthetic);
      expect(day.sources['N25'], TimetableSource.gtfs);
      expect(day.estimatedLines, ['15']);
      final tram = day.trips.where((t) => t.lineId == '15').toList();
      expect(tram, isNotEmpty);
      expect(tram.every((t) => !t.id.startsWith('15-g')), isTrue);
    });

    test('outside the window: synthetic where possible, otherwise no data', () {
      final day = composer.compose(CivilDate(2026, 10, 12), lines: [...lines, 'XYZ']);
      expect(day.sources, {
        'M1': TimetableSource.synthetic,
        '15': TimetableSource.synthetic,
        '90': TimetableSource.synthetic,
        'N25': TimetableSource.synthetic, // AMAT line 125 in the open data
        'XYZ': TimetableSource.none,
      });
    });

    test('before the feed starts every line falls back to the synthetic timetable', () {
      final fresh = ScheduleComposer(
        synthetic: scheduler,
        gtfs: fixtureDataset(
          editNetwork: (n) {
            for (final r in n['routes'] as List<dynamic>) {
              (r as Map<String, dynamic>)['coverage_start'] = '2026-10-06';
            }
          },
        ),
      );
      final before = fresh.compose(monday, lines: ['M1', '15', '94']);
      expect(before.feedCoversDate, isFalse);
      expect(before.sources.values.toSet(), {TimetableSource.synthetic});
      final first = fresh.compose(CivilDate(2026, 10, 6), lines: ['M1', '15']);
      expect(first.feedCoversDate, isTrue);
      expect(first.sources.values.toSet(), {TimetableSource.gtfs});
    });

    test('a line missing from a valid feed is not shown (ADR 0004)', () {
      // 94 is in the 2024-25 open data but not in the feed.
      final day = composer.compose(monday, lines: ['94', 'M1']);
      expect(day.feedCoversDate, isTrue);
      expect(day.sources, {'94': TimetableSource.none, 'M1': TimetableSource.gtfs});
      expect(day.estimatedLines, isEmpty);
      expect(day.trips.where((t) => t.lineId == '94'), isEmpty);
    });

    test('outside the feed, a line missing from it is estimated like every other line', () {
      final day = composer.compose(CivilDate(2026, 10, 12), lines: ['94']);
      expect(day.feedCoversDate, isFalse);
      expect(day.sources['94'], TimetableSource.synthetic);
    });

    test('a dataset that lists only the routes of the window cannot hide lines', () {
      final old = ScheduleComposer(
        synthetic: scheduler,
        gtfs: fixtureDataset(editNetwork: (n) => n.remove('all_routes')),
      );
      expect(old.compose(monday, lines: ['94']).sources['94'], TimetableSource.synthetic);
    });

    test('without GTFS the whole timetable is estimated', () {
      final day = ScheduleComposer(synthetic: scheduler).compose(monday, lines: ['M1']);
      expect(day.feedCoversDate, isFalse);
      expect(day.estimatedLines, ['M1']);
    });

    test('GTFS places win over synthetic ones with the same id', () {
      // Rename the fixture station `alfa` to the id of a JS metro station.
      final shared = ScheduleComposer(
        synthetic: scheduler,
        gtfs: fixtureDataset(
          editNetwork: (n) => ((n['stations'] as List<dynamic>)[0] as Map<String, dynamic>)['id'] = 'duomo',
        ),
      );
      expect(metroNetwork.stations['duomo']!.lat, isNot(45.4601));
      expect(shared.places()['duomo']!.lat, 45.4601);
      expect(shared.places()['duomo']!.name, 'Alfa');
    });

    group('night trips dated the next day', () {
      final night = ScheduleComposer(
        synthetic: scheduler,
        gtfs: fixtureDataset(
          editTimetable: (t) => ((t['trips'] as Map<String, dynamic>)['start'] as List<dynamic>)[6] = 5400,
        ),
      );

      test('included once when both days are GTFS', () {
        final day = night.compose(monday, lines: ['N25']);
        expect(day.trips.map((t) => t.id), ['N25-g6+1']);
      });

      test('not added to a day that is not GTFS for the line', () {
        // 10-04 is before the window: N25 runs on the synthetic timetable (AMAT line 125),
        // which has its own trips after midnight; the 01:30 GTFS trip of 10-05 is not added.
        final day = night.compose(CivilDate(2026, 10, 4), lines: ['N25']);
        expect(day.sources['N25'], TimetableSource.synthetic);
        expect(day.trips.every((t) => t.lineId == 'N25'), isTrue);
        expect(day.trips.where((t) => t.id.contains('-g') || t.id.endsWith('+1')), isEmpty);
      });

      test('not taken from a next day outside the coverage', () {
        final day = night.compose(CivilDate(2026, 10, 11), lines: ['N25']);
        expect(day.sources['N25'], TimetableSource.gtfs);
        expect(day.trips, isEmpty);
      });
    });
  });

  group('night lines: AMAT numbers in the open data, public names in GTFS', () {
    test('canonicalLineId', () {
      expect(canonicalLineId('125'), 'N25');
      expect(canonicalLineId('154'), 'NM4');
      expect(canonicalLineId('N25'), 'N25');
      expect(canonicalLineId('M1'), 'M1');
      expect(canonicalLineId('90'), '90');
    });

    test('every alias is a synthetic line; the public names are not', () {
      for (final MapEntry(key: amat, value: public) in syntheticLineAliases.entries) {
        expect(surfaceNetwork.lines.containsKey(amat), isTrue, reason: amat);
        expect(surfaceNetwork.lines.containsKey(public), isFalse, reason: public);
      }
    });

    test('without GTFS: public ids only, synthetic trips renamed', () {
      final composer = ScheduleComposer(synthetic: scheduler);
      expect(composer.lineIds, containsAll(syntheticLineAliases.values));
      expect(composer.lineIds.intersection(syntheticLineAliases.keys.toSet()), isEmpty);
      final day = composer.compose(monday, lines: ['125']);
      expect(day.sources, {'N25': TimetableSource.synthetic});
      final amat = scheduler.generateSurfaceSchedule('125', DayType.weekday);
      expect(amat, isNotEmpty);
      expect(day.trips.map((t) => t.id).toSet(), amat.map((t) => t.id).toSet());
      expect(day.trips.every((t) => t.lineId == 'N25'), isTrue);
    });

    test('with GTFS: the AMAT number selects the GTFS route of the public name', () {
      final composer = ScheduleComposer(synthetic: scheduler, gtfs: fixtureDataset());
      final day = composer.compose(monday, lines: ['125']);
      expect(day.sources, {'N25': TimetableSource.gtfs});
      expect(day.trips.map((t) => t.id), ['N25-g6']);
    });
  });
}
