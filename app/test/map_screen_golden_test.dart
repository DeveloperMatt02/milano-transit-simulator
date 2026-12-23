// The map screen on a phone (412 × 892 dp, like the OnePlus Nord 4) with a station's board,
// then a tracked vehicle, open over the fake map; the lines list and a line's details.
// Regenerate with Flutter 3.47.7 only (--update-goldens).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/app.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/router.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fakes.dart';
import 'support/files.dart';
import 'support/fonts.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final (brightness, locale) in const [(Brightness.light, Locale('it')), (Brightness.dark, Locale('en'))]) {
    /// The app on a phone at 08:00 on Wednesday 9 December 2026, no dataset (estimated
    /// timetable), in [brightness] and [locale].
    Future<FakeMap> pumpApp(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 892);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final map = FakeMap();
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            clockProvider.overrideWithValue(
              SimulationClock(now: () => DateTime.utc(2026, 12, 9, 7), monotonicMs: () => 0),
            ),
            syntheticFilesProvider.overrideWithValue(AsyncData(syntheticFiles())),
            gtfsLoadProvider.overrideWithValue(const AsyncData(GtfsLoad(null, GtfsOrigin.none))),
            dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
            transitMapBuilderProvider.overrideWithValue(map.builder),
            localeProvider.overrideWith(() => _FixedLocale(locale)),
          ],
          child: const MilanoTransitApp(),
        ),
      );
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      return map;
    }

    testWidgets('lines list and line details, ${brightness.name}, ${locale.languageCode}', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byIcon(Icons.route_outlined));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MilanoTransitApp),
        matchesGoldenFile('goldens/lines_${brightness.name}_${locale.languageCode}.png'),
      );

      // Trolleybus 90, from the search: drawn on the map (fake), its details open.
      await tester.enterText(find.byType(TextField), '90');
      await tester.pump();
      await tester.tap(find.textContaining(RegExp(r'^Lin(e|ea) 90$')));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MilanoTransitApp),
        matchesGoldenFile('goldens/line_${brightness.name}_${locale.languageCode}.png'),
      );
    });

    testWidgets(
      'iOS app: date wheels and settings, ${brightness.name}, ${locale.languageCode}',
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      (tester) async {
        await pumpApp(tester);
        final container = ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));
        container.read(simControlsProvider.notifier).setRealTime(false);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byIcon(Icons.calendar_month));
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        await expectLater(
          find.byType(MilanoTransitApp),
          matchesGoldenFile('goldens/ios_date_${brightness.name}_${locale.languageCode}.png'),
        );
        await tester.tapAt(const Offset(200, 20)); // outside the sheet: closes it
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        container.read(routerProvider).go(settingsPath);
        for (var i = 0; i < 4; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
        await expectLater(
          find.byType(MilanoTransitApp),
          matchesGoldenFile('goldens/ios_settings_${brightness.name}_${locale.languageCode}.png'),
        );
      },
    );

    testWidgets('station board, ${brightness.name}, ${locale.languageCode}', (tester) async {
      final map = await pumpApp(tester);
      map.tap!(const FeatureHit(placeIds: ['duomo']));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MilanoTransitApp),
        matchesGoldenFile('goldens/station_board_${brightness.name}_${locale.languageCode}.png'),
      );

      // The first metro vehicle on the map, tracked.
      final feature = (map.vehicles.last['features'] as List<Map<String, dynamic>>).first;
      map.tap!(FeatureHit(tripIds: [(feature['properties'] as Map<String, dynamic>)['t'] as String]));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MilanoTransitApp),
        matchesGoldenFile('goldens/vehicle_${brightness.name}_${locale.languageCode}.png'),
      );

      // Details closed, real time off: the time travel bar.
      final container = ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));
      container.read(selectionProvider.notifier).select(null);
      container.read(simControlsProvider.notifier).setRealTime(false);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MilanoTransitApp),
        matchesGoldenFile('goldens/time_travel_${brightness.name}_${locale.languageCode}.png'),
      );

      // Settings, from the status panel.
      await tester.tap(find.byIcon(Icons.settings_outlined));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(MilanoTransitApp),
        matchesGoldenFile('goldens/settings_${brightness.name}_${locale.languageCode}.png'),
      );
    });
  }
}

class _FixedLocale extends LocaleNotifier {
  _FixedLocale(this.locale);

  final Locale locale;

  @override
  Locale? build() => locale;
}
