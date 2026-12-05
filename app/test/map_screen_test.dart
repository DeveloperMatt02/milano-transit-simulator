import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/app.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/map/geojson.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fakes.dart';
import 'support/files.dart';

/// The app at a fixed instant, with the given dataset and a fake map.
Future<FakeMap> _pumpApp(WidgetTester tester, {required DateTime now, GtfsLoad? gtfs}) async {
  final map = FakeMap();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        clockProvider.overrideWithValue(SimulationClock(now: () => now, monotonicMs: () => 0)),
        syntheticFilesProvider.overrideWithValue(AsyncData(syntheticFiles())),
        gtfsLoadProvider.overrideWithValue(AsyncData(gtfs ?? const GtfsLoad(null, GtfsOrigin.none))),
        dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
        transitMapBuilderProvider.overrideWithValue(map.builder),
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
