import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show StringCodec;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:milano_transit/l10n/app_localizations.dart';
import 'package:milano_transit/src/app.dart';
import 'package:milano_transit/src/data/files.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/data/preferences.dart';
import 'package:milano_transit/src/map/geojson.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/map/vehicle_feed.dart';
import 'package:milano_transit/src/router.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:milano_transit/src/ui/detail_sheet.dart';
import 'package:milano_transit/src/ui/line_details.dart';
import 'package:milano_transit/src/ui/lines_screen.dart';
import 'package:milano_transit/src/ui/settings_screen.dart';
import 'package:milano_transit/src/ui/line_badge.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:milano_transit/src/ui/timeline_bar.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fakes.dart';
import 'support/files.dart';

/// The status panel's date line: the date and the day type, set apart by space.
void expectDateLine(String date, String dayType) {
  expect(find.text(date), findsOneWidget);
  expect(find.text(dayType), findsOneWidget);
}

/// The app at a fixed instant (or at [clock]'s), with the given dataset and a fake map.
Future<FakeMap> _pumpApp(
  WidgetTester tester, {
  required DateTime now,
  GtfsLoad? gtfs,
  Stream<GtfsLoad>? gtfsLoads,
  GtfsRepository? repository,
  DateTime Function()? clock,
  double Function()? monotonicMs,
  Preferences? preferences,
  bool simulation = false,
  bool mapReady = true,
}) async {
  final map = FakeMap()..ready = mapReady;
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        clockProvider.overrideWithValue(SimulationClock(now: clock ?? () => now, monotonicMs: monotonicMs ?? () => 0)),
        syntheticFilesProvider.overrideWithValue(AsyncData(syntheticFiles())),
        // With a repository alone, the real loads from it, retried at the app's resumes.
        if (gtfsLoads != null)
          gtfsLoadProvider.overrideWith((ref) => gtfsLoads)
        else if (repository == null)
          gtfsLoadProvider.overrideWithValue(AsyncData(gtfs ?? const GtfsLoad(null, GtfsOrigin.none))),
        if (repository != null) gtfsRepositoryProvider.overrideWithValue(repository),
        dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
        transitMapBuilderProvider.overrideWithValue(map.builder),
        if (preferences != null) preferencesProvider.overrideWithValue(preferences),
        startInSimulationProvider.overrideWithValue(simulation),
      ],
      child: const MilanoTransitApp(),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
  return map;
}

class _WrittenCache implements GtfsCache {
  final written = <String>[];

  @override
  Future<GtfsFiles?> read() async => null;

  @override
  Future<void> write(GtfsFiles files) async => written.add(files.builtAt);
}

void main() {
  testWidgets('without a dataset: metro network and moving vehicles, app-wide estimated notice', (tester) async {
    // 08:00 in Milan on Wednesday 9 December 2026 (CET).
    final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));

    expect(find.text('08:00:00'), findsOneWidget);
    expectDateLine('Wed 9 Dec 2026', 'WEEKDAY');
    expect(find.textContaining('every line shows estimated times'), findsOneWidget);
    expect(find.text('Simulated positions, not live'), findsOneWidget);

    expect(map.networks, hasLength(1));
    final lines = {for (final f in map.networks.single['features'] as List<Json>) (f['properties'] as Json)['l']};
    expect(lines, {'M1', 'M2', 'M3', 'M4', 'M5'});
    expect(map.vehicles, isNotEmpty);
    final vehicles = map.vehicles.last['features'] as List<Json>;
    expect(vehicles.length, greaterThan(50)); // weekday morning peak, whole metro
    expect({for (final v in vehicles) (v['properties'] as Json)['l']}, everyElement(startsWith('M')));

    // Diagnostics on tap: build time of the day and map update figures.
    await tester.tap(find.text('08:00:00'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining(RegExp(r'day built in \d+ ms, \d+ trips')), findsOneWidget);
    expect(find.textContaining(RegExp(r'map: \d+ vehicles\nupdate')), findsOneWidget);
  });

  testWidgets('with a valid dataset: official timetable and release', (tester) async {
    // 10:00 in Milan on Tuesday 6 October 2026 (CEST), inside the fixture's window.
    await _pumpApp(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache));

    expect(find.text('10:00:00'), findsOneWidget);
    expect(find.text('ATM official timetable, release 999'), findsOneWidget);
    expect(find.textContaining('stimat'), findsNothing);
    expect(find.textContaining('Estimated'), findsNothing);
  });

  testWidgets('a metro line past its coverage: per-line notice under the official timetable', (tester) async {
    final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
    await _pumpApp(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(gtfs, GtfsOrigin.cache));

    expect(find.text('ATM official timetable, release 999'), findsOneWidget);
    expect(find.text('Estimated times on M1: the official timetable does not cover this line today.'), findsOneWidget);
  });

  testWidgets('Automatic follows the system: dark mode recolours the network; an explicit choice wins', (tester) async {
    String m1Colour(FakeMap map) =>
        [
              for (final f in map.networks.last['features'] as List<Json>)
                if ((f['properties'] as Json)['l'] == 'M1') (f['properties'] as Json)['c'],
            ].first
            as String;
    Brightness panelBrightness() => Theme.of(tester.element(find.byType(StatusPanel))).brightness;

    final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
    expect(m1Colour(map), '#E2231A');
    expect(panelBrightness(), Brightness.light);

    // The theme animates (200 ms); the network goes out on the frame after the rebuild.
    Future<void> settle() async {
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await settle();
    expect(panelBrightness(), Brightness.dark);
    expect(m1Colour(map), '#E0261C');

    final container = ProviderScope.containerOf(tester.element(find.byType(StatusPanel)));
    container.read(themeModeProvider.notifier).set(ThemeMode.light);
    await settle();
    expect(panelBrightness(), Brightness.light);
    expect(m1Colour(map), '#E2231A');
  });

  testWidgets('Italian from the system; an explicit language wins (?lang=, settings)', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('it', 'IT')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
    expectDateLine('mer 9 dic 2026', 'FERIALE');
    expect(
      find.textContaining('Orari ufficiali non disponibili: tutte le linee mostrano orari stimati'),
      findsOneWidget,
    );
    expect(find.text('Posizioni simulate, non in tempo reale'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(StatusPanel)));
    container.read(localeProvider.notifier).set(const Locale('en'));
    await tester.pump(const Duration(milliseconds: 300));
    expectDateLine('Wed 9 Dec 2026', 'WEEKDAY');
    expect(find.text('Simulated positions, not live'), findsOneWidget);
  });

  testWidgets('a system language other than Italian or English falls back to English', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
    expectDateLine('Wed 9 Dec 2026', 'WEEKDAY');
  });

  testWidgets('Italian per-line notice under the official timetable (ADR 0006)', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('it')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
    await _pumpApp(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(gtfs, GtfsOrigin.cache));
    expect(find.text('Orario ufficiale ATM, versione 999'), findsOneWidget);
    expect(find.text("Orari stimati su M1: l'orario ufficiale ATM non copre questa linea oggi."), findsOneWidget);
  });

  group('station details', () {
    final en = lookupAppLocalizations(const Locale('en'));

    Future<FakeMap> openDuomo(
      WidgetTester tester, {
      Size size = const Size(412, 892),
      GtfsLoad? gtfs,
      DateTime? now,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: now ?? DateTime.utc(2026, 12, 9, 7), gtfs: gtfs);
      map.tap!(const FeatureHit(placeIds: ['cordusio', 'duomo'], lat: 45.4647, lon: 9.1890));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      return map;
    }

    testWidgets('a tap on a station opens its board in a bottom sheet on a phone', (tester) async {
      await openDuomo(tester);
      expect(find.byType(DraggableScrollableSheet), findsOneWidget);
      expect(find.text('Duomo'), findsOneWidget);
      expect(find.text(en.panelDepartures), findsOneWidget);
      // Badges M1 and M3 in the header, then one per row; times estimated (no dataset): "~".
      expect(find.byType(LineBadge), findsAtLeastNWidgets(6));
      expect(find.textContaining(RegExp(r'^to ')), findsWidgets);
      expect(find.textContaining(RegExp(r'^arr\. ~\d\d:\d\d$')), findsWidgets);
    });

    testWidgets('a side panel on wide screens', (tester) async {
      await openDuomo(tester, size: const Size(1280, 800));
      expect(find.byType(DraggableScrollableSheet), findsNothing);
      expect(find.text('Duomo'), findsOneWidget);
      expect(tester.getSize(find.byType(StationDetails)).width, lessThanOrEqualTo(380));
    });

    testWidgets('closed by its button', (tester) async {
      await openDuomo(tester);
      await tester.tap(find.byTooltip(en.panelClose));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(StationDetails), findsNothing);
    });

    testWidgets('closed by back, which then stays on the map screen', (tester) async {
      final map = await openDuomo(tester);
      expect(find.byType(StationDetails), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(StationDetails), findsNothing);
      expect(map.networks, isNotEmpty);
      expect(find.byType(StatusPanel), findsOneWidget);
    });

    testWidgets('a metro line past its coverage: the ADR 0006 line notice on the board', (tester) async {
      final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
      await openDuomo(tester, gtfs: GtfsLoad(gtfs, GtfsOrigin.cache), now: DateTime.utc(2026, 10, 6, 8));
      expect(find.text(en.noticeLineEstimated), findsOneWidget);
    });
  });

  group('vehicle tracking', () {
    final en = lookupAppLocalizations(const Locale('en'));

    /// A metro vehicle on the map: its trip and position from the last update.
    ({String trip, double lat, double lon}) aVehicle(FakeMap map) {
      final feature = (map.vehicles.last['features'] as List<Json>).first;
      final [lon, lat] = (feature['geometry'] as Json)['coordinates'] as List<double>;
      return (trip: (feature['properties'] as Json)['t'] as String, lat: lat, lon: lon);
    }

    testWidgets('a tap on a vehicle opens its details, marks it and zooms on it', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
      final v = aVehicle(map);
      map.tap!(FeatureHit(tripIds: [v.trip], placeIds: const ['duomo'], lat: v.lat, lon: v.lon));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(VehicleDetails), findsOneWidget);
      expect(find.textContaining(RegExp('^Train to ')), findsOneWidget);
      expect(find.text(en.panelUpcoming), findsOneWidget);
      expect(find.textContaining(RegExp(r'^~\d\d:\d\d$')), findsWidgets); // estimated timetable
      final tracked = [
        for (final f in map.vehicles.last['features'] as List<Json>)
          if ((f['properties'] as Json)['s'] == true) (f['properties'] as Json)['t'],
      ];
      expect(tracked, [v.trip]);
      final (lat, lon, zoom, offset) = map.focuses.first;
      expect(zoom, 14);
      expect((lat - v.lat).abs() < 0.01 && (lon - v.lon).abs() < 0.01, isTrue);
      expect(offset.dy, lessThan(0)); // above the bottom sheet
    });

    testWidgets('one camera move per selection until the map reports where it stopped', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
      // A vehicle in the south of the fake's area (45.38-45.56): under the sheet once it opens.
      final features = map.vehicles.last['features'] as List<Json>;
      final south = features.firstWhere((f) => ((f['geometry'] as Json)['coordinates'] as List<double>)[1] < 45.44);
      final [lon, lat] = (south['geometry'] as Json)['coordinates'] as List<double>;
      map.tap!(FeatureHit(tripIds: [(south['properties'] as Json)['t'] as String], lat: lat, lon: lon));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(map.focuses, hasLength(1)); // the old bounds must not trigger a second move

      // The camera stops elsewhere: the vehicle is out of sight, so the camera goes back to it.
      map.reportBounds!(const GeoBounds(south: 45.60, west: 9.30, north: 45.65, east: 9.40));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(map.focuses, hasLength(2));
      expect(map.focuses.last.$3, isNull); // current zoom
    });

    testWidgets('the details close when the trip ends', (tester) async {
      var now = DateTime.utc(2026, 12, 9, 7);
      final map = await _pumpApp(tester, now: now, clock: () => now);
      final v = aVehicle(map);
      map.tap!(FeatureHit(tripIds: [v.trip], lat: v.lat, lon: v.lon));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(VehicleDetails), findsOneWidget);
      now = now.add(const Duration(hours: 3)); // no metro trip lasts that long
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(VehicleDetails), findsNothing);
    });
  });

  group('without a map (no WebGL, or its style did not load)', () {
    // F4 review (Gemini #7): the frame loop stopped before these checks when the map was missing.
    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));

    testWidgets('the details of a vehicle still close when its trip ends', (tester) async {
      var now = DateTime.utc(2026, 12, 9, 7);
      await _pumpApp(tester, now: now, clock: () => now, mapReady: false);
      final c = container(tester);
      final day = c.read(serviceDayProvider(c.read(serviceDateProvider))).value!;
      final trip = day.engine.activeVehicles(c.read(simTimeProvider)).first.tripId;
      c.read(selectionProvider.notifier).select(VehicleSelection(trip));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(VehicleDetails), findsOneWidget);
      now = now.add(const Duration(hours: 3)); // no metro trip lasts that long
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(VehicleDetails), findsNothing);
      expect(c.read(selectionProvider), isNull);
    });

    testWidgets('a day that hides the shown line still clears it', (tester) async {
      await _pumpApp(
        tester,
        now: DateTime.utc(2026, 11, 2, 8), // fixture expired: tram 2 estimated
        gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache),
        mapReady: false,
      );
      final c = container(tester);
      c.read(shownLineProvider.notifier).show('2');
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.read(shownLineProvider), '2');
      c.read(simControlsProvider.notifier).setDate(CivilDate(2026, 10, 6)); // valid feed, no tram 2
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(c.read(shownLineProvider), isNull);
      expect(c.read(selectionProvider), isNull);
    });
  });

  group('time travel bar', () {
    final en = lookupAppLocalizations(const Locale('en'));
    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));

    testWidgets('the calendar opens on a date the clock carried past its range', (tester) async {
      // F4 review (Gemini #5): 60 days ahead, past 03:00 the clock moves to day 61, and the
      // date picker asserted that its initial date was out of range.
      await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), simulation: true);
      container(tester).read(simControlsProvider.notifier).setDate(CivilDate(2027, 2, 8));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip(en.timeTravelPickDate));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('the slider dragged to its right end stays at the end of the service day', (tester) async {
      // F4 review (Gemini #8): rounding to 30 s reached 27:00, which wraps to 03:00.
      await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), simulation: true);
      await tester.drag(find.byType(Slider), const Offset(3000, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(container(tester).read(clockProvider).simTime, greaterThan(serviceDayEnd - 120));
    });
  });

  testWidgets('time travel: real time off, next Saturday, a scenario, 60×, back to real time', (tester) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final en = lookupAppLocalizations(const Locale('en'));
    var monotonic = 0.0;
    await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), monotonicMs: () => monotonic);
    expect(find.byType(Slider), findsNothing);

    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Slider), findsOneWidget);

    await tester.tap(find.text(en.timeTravelNextSaturday));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expectDateLine('Sat 12 Dec 2026', 'SATURDAY');

    await tester.tap(find.text(en.timelineMorning));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('07:30:00'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('60×').last);
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 10; i++) {
      monotonic += 1000; // ten seconds at 60×, one frame a second: ten minutes
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.text('07:40:00'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TimelineBar), findsNothing); // not built in real time
    expect(find.byType(Slider), findsNothing);
    expectDateLine('Wed 9 Dec 2026', 'WEEKDAY');
    expect(find.text('08:00:00'), findsOneWidget);
  });

  testWidgets('a newer dataset replaces the day of the same date: drawn again, the line stays shown', (tester) async {
    // F4 Gemini review #11: the saved copy first, then the build downloaded meanwhile.
    final saved = fixtureGtfs();
    final newer = rebuiltAs(saved, 'newer');
    final loads = StreamController<GtfsLoad>()..add(GtfsLoad(saved, GtfsOrigin.cache));
    addTearDown(loads.close);
    final cache = _WrittenCache();
    final map = await _pumpApp(
      tester,
      now: DateTime.utc(2026, 10, 6, 6), // 08:00 on a day of the fixture
      gtfsLoads: loads.stream,
      repository: GtfsRepository(fetch: (name, {build}) => throw UnimplementedError(), cache: cache),
    );
    final container = ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));
    ServiceDay? day() => container.read(serviceDayProvider(container.read(serviceDateProvider))).value;
    final first = day()!;
    expect(first.gtfsBuiltAt, 'fixture');
    container.read(shownLineProvider.notifier).show('M1');
    await tester.pump(const Duration(milliseconds: 300));
    final networks = map.networks.length;

    loads.add(GtfsLoad(newer, GtfsOrigin.network, saved: saved));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(day()!.gtfsBuiltAt, 'newer');
    expect(map.networks.length, greaterThan(networks)); // the network pushed again
    expect(container.read(shownLineProvider), 'M1');
    expect(cache.written, ['newer']);
  });

  testWidgets('offline at start without a saved copy: the official timetable once the app is back', (tester) async {
    // F4 Gemini review #11: a failed download is tried again at the next resume (author's decision).
    GtfsFiles? published;
    final cache = _WrittenCache();
    await _pumpApp(
      tester,
      now: DateTime.utc(2026, 10, 6, 6), // 08:00 on a day of the fixture
      repository: GtfsRepository(
        fetch: (name, {build}) async => (published ?? (throw Exception('offline')))[name],
        cache: cache,
      ),
    );
    final notice = find.textContaining('every line shows estimated times');
    expect(notice, findsOneWidget);

    published = fixtureGtfs();
    await tester.pump(const Duration(seconds: 5));
    expect(notice, findsOneWidget); // no new attempt by itself

    Future<void> lifecycle(AppLifecycleState state) => tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/lifecycle',
      const StringCodec().encodeMessage(state.toString()),
      (_) {},
    );
    await lifecycle(AppLifecycleState.inactive);
    await lifecycle(AppLifecycleState.resumed);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(notice, findsNothing);
    expect(cache.written, ['fixture']);
  });

  group('lines', () {
    final en = lookupAppLocalizations(const Locale('en'));

    Future<void> settle(WidgetTester tester, [int frames = 3]) async {
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    Future<FakeMap> phone(WidgetTester tester, {DateTime? now, GtfsLoad? gtfs}) {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      return _pumpApp(tester, now: now ?? DateTime.utc(2026, 12, 9, 7), gtfs: gtfs);
    }

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));

    List<Json> features(Json collection) => collection['features'] as List<Json>;
    Object? prop(Json feature, String key) => (feature['properties'] as Json)[key];

    /// From the status panel's button, the list filtered to [query], then the line.
    Future<void> chooseFromList(WidgetTester tester, String query, String line) async {
      await tester.tap(find.byTooltip(en.linesOpen));
      await settle(tester);
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
      await tester.tap(find.text(en.linesName(line)));
      await settle(tester, 4);
    }

    testWidgets('the list: metro first, kinds, search, vehicles now, the app-wide notice', (tester) async {
      await phone(tester);
      await tester.tap(find.byTooltip(en.linesOpen));
      await settle(tester);
      expect(find.byType(LinesScreen), findsOneWidget);
      expect(find.text(en.linesName('M1')), findsOneWidget);
      expect(find.text(en.noticeAppEstimated), findsOneWidget); // no dataset: every line estimated
      expect(find.text(en.linesEstimated, findRichText: true), findsNothing); // so no per-row marker

      await tester.tap(find.widgetWithText(ChoiceChip, en.filterTram));
      await tester.pump();
      expect(find.text(en.linesName('M1')), findsNothing);
      expect(find.text(en.linesName('2')), findsOneWidget);

      await tester.tap(find.widgetWithText(ChoiceChip, en.filterAll));
      await tester.enterText(find.byType(TextField), '90');
      await tester.pump();
      expect(find.text(en.linesName('90')), findsOneWidget);
      expect(find.text(en.linesName('2')), findsNothing);
      // 08:00 on a weekday: trolleybuses running.
      expect(find.text('Trolleybus'), findsWidgets);
      expect(find.text('IN SERVICE'), findsWidgets);
      expect(find.textContaining(RegExp(r'^\d+ vehicles$')), findsWidgets);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text(en.linesNone), findsOneWidget);
    });

    testWidgets('the list ends with the network statistics, whatever the filters (F4 review L4)', (tester) async {
      await phone(tester);
      await tester.tap(find.byTooltip(en.linesOpen));
      await settle(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, en.filterTram)); // the figures stay the network's
      await tester.pump();
      final title = find.text(en.statsTitle.toUpperCase());
      await tester.scrollUntilVisible(
        title,
        400,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      expect(title, findsOneWidget);

      final c = container(tester);
      final day = c.read(serviceDayProvider(c.read(serviceDateProvider))).requireValue;
      String figure(String label) => tester
          .widget<DataBox>(find.ancestor(of: find.text(label.toUpperCase()), matching: find.byType(DataBox)))
          .value;
      final running = day.engine.activeCountsByLine(c.read(simTimeProvider)).values.fold(0, (sum, n) => sum + n);
      expect(running, greaterThan(0)); // 08:00 on a weekday
      expect(figure(en.statsRunning), NumberFormat.decimalPattern('en').format(running));
      // Thousands grouped for the language, as the Lite app's toLocaleString().
      expect(figure(en.statsTripsToday), matches(RegExp(r'^\d{1,3}(,\d{3})+$')));
      expect(figure(en.statsTripsToday), NumberFormat.decimalPattern('en').format(day.schedule.trips.length));
      expect(figure(en.statsStations), '${day.metroStations.length}');
      final stops = day.placeLines.values.where((lines) => lines.any((l) => day.lineModes[l] != TransitMode.metro));
      expect(stops, isNotEmpty);
      expect(figure(en.statsStops), NumberFormat.decimalPattern('en').format(stops.length));
    });

    testWidgets('a line: drawn with its stops, camera on it, details; a stop opens its board, the line stays', (
      tester,
    ) async {
      final map = await phone(tester);
      await chooseFromList(tester, '90', '90');
      expect(find.byType(StatusPanel), findsOneWidget); // back on the map
      expect(find.byType(LineDetails), findsOneWidget);
      expect(find.text(en.filterFilobus), findsOneWidget);
      expect(find.textContaining(RegExp(r'^every \d+ min$')), findsOneWidget); // no ~ (F4 review N1)
      expect(find.text(en.panelTermini), findsOneWidget);
      expect(find.textContaining(RegExp(r'^[^\n]+\n[^\n]+$')), findsOneWidget); // two termini, one per line
      expect(find.text(en.panelStopsList), findsOneWidget);

      final line = map.lines.last;
      expect(features(line.routes), isNotEmpty);
      expect(features(line.routes).map((f) => prop(f, 'l')), everyElement('90'));
      expect(features(line.stops).map((f) => prop(f, 'id')), everyElement(isA<String>()));
      expect(features(map.networks.last).map((f) => prop(f, 'o')), everyElement(0.3)); // metro faded
      expect(features(map.vehicles.last).map((f) => prop(f, 'l')), contains('90'));
      expect(map.fits, hasLength(1));
      final (bounds, padding) = map.fits.single;
      expect(bounds.north, greaterThan(bounds.south));
      expect(padding.top, greaterThan(200)); // status panel and the line's chip
      expect(padding.bottom, greaterThan(300)); // the details

      // The stops come after the vehicles running: scrolled into view first.
      await tester.ensureVisible(find.text(en.panelShow).first);
      await tester.pump();
      await tester.tap(find.text(en.panelShow).first);
      await settle(tester);
      expect(find.byType(StationDetails), findsOneWidget);
      expect(find.byTooltip(en.lineHide('90')), findsOneWidget);
      expect(features(map.lines.last.routes), isNotEmpty);
      expect(map.fits, hasLength(1));

      // The chip reopens the line's details.
      await tester.tap(find.text(en.linesName('90')));
      await settle(tester);
      expect(find.byType(LineDetails), findsOneWidget);
    });

    testWidgets('a metro line: the others fade, its stations listed, named once in the notice', (tester) async {
      final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
      final map = await phone(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(gtfs, GtfsOrigin.cache));
      container(tester).read(shownLineProvider.notifier).show('M1');
      await settle(tester);
      expect({for (final f in features(map.networks.last)) prop(f, 'l'): prop(f, 'o')}, {'M1': 1.0});
      expect(find.text(en.panelStationsList), findsOneWidget);
      expect(find.text(en.noticeLineEstimated), findsOneWidget);
      expect(
        find.text('Estimated times on M1: the official timetable does not cover this line today.'),
        findsOneWidget,
      );
    });

    testWidgets('a metro line shown: the other metro lines fade', (tester) async {
      // F4 review (Gemini #20): the fixture dataset draws M1 only, so the test above cannot
      // see the others fade. Without a dataset all five are drawn.
      final map = await phone(tester);
      container(tester).read(shownLineProvider.notifier).show('M1');
      await settle(tester);
      expect(
        {for (final f in features(map.networks.last)) prop(f, 'l'): prop(f, 'o')},
        {'M1': 1.0, 'M2': 0.3, 'M3': 0.3, 'M4': 0.3, 'M5': 0.3},
      );
    });

    testWidgets('a phone held sideways with time travel open: the fit still leaves room', (tester) async {
      tester.view.physicalSize = const Size(892, 412);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), simulation: true);
      container(tester).read(shownLineProvider.notifier).show('90');
      await settle(tester);
      final (_, padding) = map.fits.single;
      expect(412 - padding.vertical, greaterThanOrEqualTo(120));
      expect(892 - padding.horizontal, greaterThanOrEqualTo(120));
    });

    testWidgets('the same line chosen again after the map moved: the camera fits it again', (tester) async {
      final map = await phone(tester);
      await chooseFromList(tester, '90', '90');
      final fits = map.fits.length;
      expect(fits, greaterThan(0));
      map.reportBounds!(const GeoBounds(south: 45.60, west: 9.30, north: 45.65, east: 9.40));
      await settle(tester);
      await chooseFromList(tester, '90', '90');
      expect(map.fits, hasLength(fits + 1));
    });

    testWidgets('a tap on a stop of the shown line opens its board', (tester) async {
      final map = await phone(tester);
      container(tester).read(shownLineProvider.notifier).show('90');
      await settle(tester);
      final stop = features(map.lines.last.stops).first;
      final [lon, lat] = (stop['geometry'] as Json)['coordinates'] as List<double>;
      map.tap!(FeatureHit(placeIds: [prop(stop, 'id')! as String], lat: lat, lon: lon));
      await settle(tester);
      expect(container(tester).read(selectionProvider), StationSelection(prop(stop, 'id')! as String));
      expect(container(tester).read(shownLineProvider), '90');
    });

    testWidgets('hidden by back once the details are closed, or by its chip', (tester) async {
      final map = await phone(tester);
      container(tester).read(shownLineProvider.notifier).show('90');
      await settle(tester);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(LineDetails), findsNothing);
      expect(container(tester).read(shownLineProvider), '90');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(container(tester).read(shownLineProvider), isNull);
      expect(features(map.lines.last.routes), isEmpty);
      expect(features(map.networks.last).map((f) => prop(f, 'o')), everyElement(1.0));

      container(tester).read(shownLineProvider.notifier).show('2');
      await settle(tester);
      await tester.tap(find.byTooltip(en.lineHide('2')));
      await settle(tester);
      expect(container(tester).read(shownLineProvider), isNull);
      expect(container(tester).read(selectionProvider), isNull);
      expect(features(map.lines.last.routes), isEmpty);
    });

    testWidgets('a tracked vehicle stays on the map when its line is hidden', (tester) async {
      final map = await phone(tester);
      container(tester).read(shownLineProvider.notifier).show('90');
      await settle(tester);
      final trip = features(map.vehicles.last).firstWhere((f) => prop(f, 'l') == '90');
      map.tap!(FeatureHit(tripIds: [prop(trip, 't')! as String]));
      await settle(tester);
      expect(find.byType(VehicleDetails), findsOneWidget);
      await tester.tap(find.byTooltip(en.lineHide('90')));
      await settle(tester);
      final shown = features(map.vehicles.last).where((f) => prop(f, 'l') == '90').map((f) => prop(f, 't'));
      expect(shown, [prop(trip, 't')]);
      expect(find.byType(VehicleDetails), findsOneWidget);
    });

    testWidgets('kept through a theme switch and a date change; cleared by a day that hides it', (tester) async {
      // 2 November 2026: the fixture dataset has expired, every line is estimated (tram 2 too).
      final map = await phone(
        tester,
        now: DateTime.utc(2026, 11, 2, 8),
        gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache),
      );
      container(tester).read(shownLineProvider.notifier).show('2');
      await settle(tester);
      final pushed = map.lines.length;
      final light = prop(features(map.lines.last.routes).first, 'c');

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await settle(tester);
      expect(map.lines.length, greaterThan(pushed));
      expect(features(map.lines.last.routes), isNotEmpty);
      expect(prop(features(map.lines.last.routes).first, 'c'), isNot(light));

      container(tester).read(simControlsProvider.notifier).setDate(CivilDate(2026, 11, 3));
      await settle(tester, 4);
      expectDateLine('Tue 3 Nov 2026', 'WEEKDAY');
      expect(container(tester).read(shownLineProvider), '2');
      expect(features(map.lines.last.routes), isNotEmpty);

      // Inside the feed's window the feed is valid and does not list tram 2: hidden (ADR 0006).
      container(tester).read(simControlsProvider.notifier).setDate(CivilDate(2026, 10, 6));
      await settle(tester, 4);
      expect(container(tester).read(shownLineProvider), isNull);
      expect(container(tester).read(selectionProvider), isNull);
      expect(features(map.lines.last.routes), isEmpty);
    });

    testWidgets('a tram past its coverage: marked in the list, the ADR 0006 notice in its details', (tester) async {
      await phone(tester, now: DateTime.utc(2026, 10, 9, 8), gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache));
      await tester.tap(find.byTooltip(en.linesOpen));
      await settle(tester);
      expect(find.text(en.linesName('M1')), findsOneWidget);
      expect(find.text(en.linesName('2')), findsNothing); // not in the feed: hidden
      expect(find.textContaining(en.linesEstimated, findRichText: true), findsOneWidget); // tram 15 only
      await tester.tap(find.text(en.linesName('15')));
      await settle(tester, 4);
      expect(find.byType(LineDetails), findsOneWidget);
      expect(find.text(en.noticeLineEstimated), findsOneWidget);
      // The status panel names it too, while it is on the map.
      expect(find.textContaining('Estimated times on 15'), findsOneWidget);
    });
  });

  group('surface vehicles nearby', () {
    // About 2.2 × 3.1 km around the Duomo: close enough for every surface vehicle.
    const close = GeoBounds(south: 45.454, west: 9.17, north: 45.474, east: 9.21);
    const wide = GeoBounds(south: 45.38, west: 9.04, north: 45.56, east: 9.32);

    List<Json> features(Json collection) => collection['features'] as List<Json>;
    Object? prop(Json feature, String key) => (feature['properties'] as Json)[key];
    bool metro(Json feature) => (prop(feature, 'l')! as String).startsWith('M');
    (double, double) at(Json feature) {
      final [lon, lat] = (feature['geometry'] as Json)['coordinates'] as List<double>;
      return (lat, lon);
    }

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));

    Future<void> frames(WidgetTester tester, [int count = 3]) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    testWidgets('close up every surface vehicle in view, the shown line standing out; farther out the metro only', (
      tester,
    ) async {
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
      expect(features(map.vehicles.last).every(metro), isTrue);

      map.reportBounds!(close);
      await frames(tester);
      final pushed = features(map.vehicles.last);
      final surface = [...pushed.where((f) => !metro(f))];
      expect(surface.length, greaterThan(10));
      expect(pushed.length, lessThanOrEqualTo(500));
      final area = close.expanded(0.2);
      // Close up, the metro too is drawn only around the view.
      expect(pushed.every((f) => area.contains(at(f).$1, at(f).$2)), isTrue);
      expect(pushed.every((f) => prop(f, 'o') == 1.0), isTrue);

      final line = prop(surface.first, 'l')! as String;
      container(tester).read(shownLineProvider.notifier).show(line);
      await frames(tester, 4);
      final faded = {for (final f in features(map.vehicles.last)) prop(f, 'l'): prop(f, 'o')};
      expect(faded[line], 1.0);
      expect(faded.entries.where((e) => e.key != line).every((e) => e.value == 0.35), isTrue);

      container(tester).read(shownLineProvider.notifier).hide();
      map.reportBounds!(wide);
      await frames(tester);
      expect(features(map.vehicles.last).every(metro), isTrue);
    });

    testWidgets('while the map is dragged the vehicles follow the area, the camera leaves the tracked one', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
      // A metro train just north of the Duomo, in the part of the fake's area the panels leave
      // free (between the status panel, measured, and the details sheet).
      final train = features(map.vehicles.last).firstWhere((f) => at(f).$1 > 45.47 && at(f).$1 < 45.49);
      final (lat, lon) = at(train);
      map.tap!(FeatureHit(tripIds: [prop(train, 't')! as String], lat: lat, lon: lon));
      await frames(tester, 14); // past the wait after the camera move
      expect(map.focuses, hasLength(1));

      // Dragged to the Duomo, finger still down: the train is out of sight, the camera stays.
      map.reportBounds!(close, moving: true);
      await frames(tester);
      expect(map.focuses, hasLength(1));
      expect(features(map.vehicles.last).where((f) => !metro(f)), isNotEmpty);

      // Released there: the camera goes back to the train.
      map.reportBounds!(close);
      await frames(tester);
      expect(map.focuses, hasLength(2));
    });

    testWidgets('following a vehicle on a large screen zooms in enough to keep the others drawn', (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
      final train = features(map.vehicles.last).first;
      final (lat, lon) = at(train);
      map.tap!(FeatureHit(tripIds: [prop(train, 't')! as String], lat: lat, lon: lon));
      await frames(tester);
      expect(map.focuses.single.$3, closeTo(14.2, 1e-9)); // 20 km² at zoom 14.11
    });

    testWidgets('a line with estimated times drawn nearby is named in the status panel', (tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Tram 15 is past its coverage on 9 October (ADR 0006: estimated times).
      final map = await _pumpApp(
        tester,
        now: DateTime.utc(2026, 10, 9, 8),
        gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache),
      );
      final c = container(tester);
      final day = c.read(serviceDayProvider(c.read(serviceDateProvider))).value!;
      final tram = day.engine.activeVehicles(c.read(simTimeProvider)).firstWhere((v) => v.lineId == '15');
      expect(find.textContaining('Estimated times on 15'), findsNothing);

      map.reportBounds!(
        GeoBounds(south: tram.lat - 0.01, west: tram.lon - 0.014, north: tram.lat + 0.01, east: tram.lon + 0.014),
      );
      await frames(tester);
      expect(features(map.vehicles.last).any((f) => prop(f, 'l') == '15'), isTrue);
      expect(find.textContaining('Estimated times on 15'), findsOneWidget);

      map.reportBounds!(wide);
      await frames(tester);
      expect(find.textContaining('Estimated times on 15'), findsNothing);
    });
  });

  testWidgets('a tracked vehicle of a line with estimated times: named in the panel, the notice in its details', (
    tester,
  ) async {
    // F4 review (Gemini #3): far out the tram is drawn only because it is followed, so the
    // panel did not name its line and the details had no notice.
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final en = lookupAppLocalizations(const Locale('en'));
    final map = await _pumpApp(
      tester,
      now: DateTime.utc(2026, 10, 9, 8), // tram 15 past its coverage
      gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache),
    );
    final c = ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));
    final day = c.read(serviceDayProvider(c.read(serviceDateProvider))).value!;
    final tram = day.engine.activeVehicles(c.read(simTimeProvider)).firstWhere((v) => v.lineId == '15');
    map.tap!(FeatureHit(tripIds: [tram.tripId], lat: tram.lat, lon: tram.lon));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    final drawn = [
      for (final f in map.vehicles.last['features'] as List<Json>)
        if ((f['properties'] as Json)['l'] == '15') f,
    ];
    expect(drawn, hasLength(1)); // the view is wide: only the tracked tram
    expect(find.byType(VehicleDetails), findsOneWidget);
    expect(find.text(en.noticeLineEstimated), findsOneWidget);
    expect(find.textContaining('Estimated times on 15'), findsOneWidget);
  });

  group('panels over the map (on the web its clicks, drags and wheel would reach the map too)', () {
    final en = lookupAppLocalizations(const Locale('en'));
    Finder interceptorOver(Finder child) => find.ancestor(of: child, matching: find.byType(PointerInterceptor));
    final mapCover = find.byWidgetPredicate((w) => w is PointerInterceptor && w.child is SizedBox);

    testWidgets('the status panel, the time travel bar and the details sit on interceptors', (tester) async {
      await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), simulation: true);
      expect(interceptorOver(find.byType(StatusPanel)), findsOneWidget);
      expect(interceptorOver(find.byType(TimelineBar)), findsOneWidget);
      ProviderScope.containerOf(tester.element(find.byType(StatusPanel)))
          .read(selectionProvider.notifier)
          .select(const StationSelection('duomo'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(interceptorOver(find.byType(StationDetails)), findsOneWidget);
      expect(mapCover, findsNothing);
    });

    testWidgets('a dialog over the map covers the whole map until it closes', (tester) async {
      await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), simulation: true);
      await tester.tap(find.byTooltip(en.timeTravelPickDate));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(DatePickerDialog), findsOneWidget);
      expect(mapCover, findsOneWidget);
      expect(tester.getSize(mapCover), tester.view.physicalSize / tester.view.devicePixelRatio);

      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(mapCover, findsNothing);
    });
  });

  group('search', () {
    final en = lookupAppLocalizations(const Locale('en'));

    Future<FakeMap> search(WidgetTester tester, String query) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
      await tester.tap(find.byTooltip(en.searchOpen));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.byType(TextField), query);
      await tester.pump(const Duration(milliseconds: 300));
      return map;
    }

    testWidgets('a station found by name opens its board; the camera goes there and rings it', (tester) async {
      final map = await search(tester, 'duomo');
      await tester.tap(find.text('Duomo').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(StationDetails), findsOneWidget);
      expect(find.text('Duomo'), findsOneWidget);
      expect(map.focuses.last.$3, 15);
      // M1 and M3 stop about 115 m apart: both rings, and the camera between them.
      final [m1, m3] = map.marks.last;
      expect(haversine(m1.$1, m1.$2, m3.$1, m3.$2), closeTo(115, 15));
      expect(map.focuses.last.$1, closeTo((m1.$1 + m3.$1) / 2, 1e-9));
      expect(map.focuses.last.$2, closeTo((m1.$2 + m3.$2) / 2, 1e-9));

      await tester.tap(find.byTooltip(en.panelClose));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(map.marks.last, isEmpty);
    });

    testWidgets('the same station found again after the map moved: the camera goes back to it', (tester) async {
      // F4 review (Gemini #15): the second search left the camera where the user had moved it.
      final map = await search(tester, 'duomo');
      await tester.tap(find.text('Duomo').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      final moves = map.focuses.length;
      map.reportBounds!(const GeoBounds(south: 45.60, west: 9.30, north: 45.65, east: 9.40));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byTooltip(en.searchOpen));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.byType(TextField), 'duomo');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Duomo').first);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(map.focuses, hasLength(moves + 1));
      expect(map.focuses.last.$3, 15);
    });

    testWidgets('surface stops too: the board of a stop that the map does not draw', (tester) async {
      await search(tester, 'cadorna');
      final tiles = find.byType(ListTile);
      expect(tiles, findsAtLeastNWidgets(2));
      // First the metro station, then surface stops.
      expect(find.descendant(of: tiles.first, matching: find.text('Cadorna')), findsOneWidget);
      await tester.tap(tiles.at(1));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.byType(StationDetails), findsOneWidget);
      expect(find.text(en.panelDepartures), findsOneWidget);
    });

    testWidgets('no match: the Lite app message', (tester) async {
      await search(tester, 'zzzz');
      expect(find.text(en.stationsNoResults), findsOneWidget);
    });
  });

  testWidgets('settings: Noorda dark and English, saved; about with the dataset attribution; licences', (tester) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.localesTestValue = const [Locale('it')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final it = lookupAppLocalizations(const Locale('it'));
    final en = lookupAppLocalizations(const Locale('en'));
    final prefs = MemoryPreferences();
    await _pumpApp(
      tester,
      now: DateTime.utc(2026, 10, 6, 8),
      gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache),
      preferences: prefs,
    );

    await tester.tap(find.byTooltip(it.settingsOpen));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    await tester.tap(find.text(it.themeNoordaDark));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byType(SettingsScreen))).brightness, Brightness.dark);
    expect(prefs.get(Preferences.themeKey), 'noorda-dark');

    await tester.tap(find.text(it.languageEnglish));
    await tester.pumpAndSettle();
    expect(find.text(en.settingsTitle), findsOneWidget);
    expect(prefs.get(Preferences.languageKey), 'en');

    await tester.scrollUntilVisible(find.text(en.aboutLicenses), 200);
    expect(find.text(en.aboutDisclaimer), findsOneWidget);
    expect(find.text('Timetables: Comune di Milano / AMAT, GTFS feed (CC BY)'), findsOneWidget);
    expect(find.text(en.statusOfficialRelease('999')), findsOneWidget);
    await tester.tap(find.text(en.aboutLicenses));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('a saved choice is applied at start-up', (tester) async {
    await _pumpApp(
      tester,
      now: DateTime.utc(2026, 12, 9, 7),
      preferences: MemoryPreferences({'mts.theme': 'noorda-dark', 'mts.lang': 'it'}),
    );
    expect(Theme.of(tester.element(find.byType(StatusPanel))).brightness, Brightness.dark);
    expectDateLine('mer 9 dic 2026', 'FERIALE');
  });

  testWidgets('?simulation opens with real time off (author\'s decision)', (tester) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7), simulation: true);
    expect(find.byType(Slider), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
  });

  testWidgets('routes: settings at /settings, back to /, unknown locations to /', (tester) async {
    final en = lookupAppLocalizations(const Locale('en'));
    await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
    final router = ProviderScope.containerOf(tester.element(find.byType(StatusPanel))).read(routerProvider);
    String location() => router.routerDelegate.currentConfiguration.uri.toString();
    expect(location(), '/');

    await tester.tap(find.byTooltip(en.settingsOpen));
    await tester.pumpAndSettle();
    expect(location(), settingsPath);
    // Back on the map the frame loop never settles: pump a fixed time.
    await tester.tap(find.byType(BackButton));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(location(), '/');
    expect(find.byType(StatusPanel), findsOneWidget);

    router.go('/simulation'); // an old Lite link (#simulation)
    await tester.pump(const Duration(milliseconds: 500));
    expect(location(), '/');
  });

  testWidgets('at 03:00 the next service date is loaded', (tester) async {
    var now = DateTime.utc(2026, 12, 10, 1, 59, 59); // 02:59:59 on the 10th: service day of the 9th
    final map = FakeMap();
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          clockProvider.overrideWithValue(SimulationClock(now: () => now, monotonicMs: () => 0)),
          syntheticFilesProvider.overrideWithValue(AsyncData(syntheticFiles())),
          gtfsLoadProvider.overrideWithValue(const AsyncData(GtfsLoad(null, GtfsOrigin.none))),
          dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
          transitMapBuilderProvider.overrideWithValue(map.builder),
        ],
        child: const MilanoTransitApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Wed 9 Dec 2026'), findsOneWidget);

    now = DateTime.utc(2026, 12, 10, 2, 0, 1);
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.textContaining('Thu 10 Dec 2026'), findsOneWidget);
    expect(map.networks, hasLength(2)); // the new day's network was pushed
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
