import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/l10n/app_localizations.dart';
import 'package:milano_transit/src/app.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/data/preferences.dart';
import 'package:milano_transit/src/map/geojson.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/map/vehicle_feed.dart';
import 'package:milano_transit/src/router.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:milano_transit/src/ui/detail_sheet.dart';
import 'package:milano_transit/src/ui/settings_screen.dart';
import 'package:milano_transit/src/ui/line_badge.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:milano_transit/src/ui/timeline_bar.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fakes.dart';
import 'support/files.dart';

/// The app at a fixed instant (or at [clock]'s), with the given dataset and a fake map.
Future<FakeMap> _pumpApp(
  WidgetTester tester, {
  required DateTime now,
  GtfsLoad? gtfs,
  DateTime Function()? clock,
  double Function()? monotonicMs,
  Preferences? preferences,
  bool simulation = false,
}) async {
  final map = FakeMap();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        clockProvider.overrideWithValue(SimulationClock(now: clock ?? () => now, monotonicMs: monotonicMs ?? () => 0)),
        syntheticFilesProvider.overrideWithValue(AsyncData(syntheticFiles())),
        gtfsLoadProvider.overrideWithValue(AsyncData(gtfs ?? const GtfsLoad(null, GtfsOrigin.none))),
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

void main() {
  testWidgets('without a dataset: metro network and moving vehicles, app-wide estimated notice', (tester) async {
    // 08:00 in Milan on Wednesday 9 December 2026 (CET).
    final map = await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));

    expect(find.text('08:00:00'), findsOneWidget);
    expect(find.text('Wed 9 Dec 2026 · WEEKDAY'), findsOneWidget);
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
    expect(find.textContaining(RegExp(r'day built in \d+ ms · \d+ trips')), findsOneWidget);
    expect(find.textContaining(RegExp(r'map: \d+ vehicles · update')), findsOneWidget);
  });

  testWidgets('with a valid dataset: official timetable and release', (tester) async {
    // 10:00 in Milan on Tuesday 6 October 2026 (CEST), inside the fixture's window.
    await _pumpApp(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(fixtureGtfs(), GtfsOrigin.cache));

    expect(find.text('10:00:00'), findsOneWidget);
    expect(find.text('ATM official timetable · release 999'), findsOneWidget);
    expect(find.textContaining('stimat'), findsNothing);
    expect(find.textContaining('Estimated'), findsNothing);
  });

  testWidgets('a metro line past its coverage: per-line notice under the official timetable', (tester) async {
    final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
    await _pumpApp(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(gtfs, GtfsOrigin.cache));

    expect(find.text('ATM official timetable · release 999'), findsOneWidget);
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
    expect(find.text('mer 9 dic 2026 · FERIALE'), findsOneWidget);
    expect(
      find.textContaining('Orari ufficiali non disponibili: tutte le linee mostrano orari stimati'),
      findsOneWidget,
    );
    expect(find.text('Posizioni simulate, non in tempo reale'), findsOneWidget);

    final container = ProviderScope.containerOf(tester.element(find.byType(StatusPanel)));
    container.read(localeProvider.notifier).set(const Locale('en'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Wed 9 Dec 2026 · WEEKDAY'), findsOneWidget);
    expect(find.text('Simulated positions, not live'), findsOneWidget);
  });

  testWidgets('a system language other than Italian or English falls back to English', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('de', 'DE')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await _pumpApp(tester, now: DateTime.utc(2026, 12, 9, 7));
    expect(find.text('Wed 9 Dec 2026 · WEEKDAY'), findsOneWidget);
  });

  testWidgets('Italian per-line notice under the official timetable (ADR 0006)', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('it')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
    await _pumpApp(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(gtfs, GtfsOrigin.cache));
    expect(find.text('Orario ufficiale ATM · versione 999'), findsOneWidget);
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
    expect(find.text('Sat 12 Dec 2026 · SATURDAY'), findsOneWidget);

    await tester.tap(find.text(en.timelineMorning));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('07:30:00'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('60×').last);
    await tester.pump(const Duration(milliseconds: 500));
    monotonic += 10000; // ten seconds at 60×: ten minutes
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('07:40:00'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TimelineBar), findsOneWidget); // present, empty in real time
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Wed 9 Dec 2026 · WEEKDAY'), findsOneWidget);
    expect(find.text('08:00:00'), findsOneWidget);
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
      expect(map.marks.last, isNotNull);

      await tester.tap(find.byTooltip(en.panelClose));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(map.marks.last, isNull);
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
    expect(find.text('mer 9 dic 2026 · FERIALE'), findsOneWidget);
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
