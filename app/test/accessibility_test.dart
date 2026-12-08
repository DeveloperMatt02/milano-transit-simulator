// Accessibility of the app (docs/reviews/F4-accessibility-audit.md): large text and small or
// short screens, the guidelines Flutter checks, and what screen readers and keyboards get.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/l10n/app_localizations.dart';
import 'package:milano_transit/src/app.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:milano_transit/src/ui/timeline_bar.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fakes.dart';
import 'support/files.dart';

final en = lookupAppLocalizations(const Locale('en'));

/// The app in time travel (both panels on the map) on a weekday morning, without a dataset.
Future<FakeMap> _pumpApp(WidgetTester tester, {Size size = const Size(360, 740), double textScale = 1}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final map = FakeMap();
  final now = DateTime.utc(2026, 12, 9, 7);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        clockProvider.overrideWithValue(SimulationClock(now: () => now, monotonicMs: () => 0)),
        syntheticFilesProvider.overrideWithValue(AsyncData(syntheticFiles())),
        gtfsLoadProvider.overrideWithValue(const AsyncData(GtfsLoad(null, GtfsOrigin.none))),
        dayBuilderProvider.overrideWithValue((request) async => buildServiceDay(request)),
        transitMapBuilderProvider.overrideWithValue(map.builder),
        startInSimulationProvider.overrideWithValue(true),
      ],
      child: const MilanoTransitApp(),
    ),
  );
  await _frames(tester, 5);
  return map;
}

Future<void> _frames(WidgetTester tester, [int count = 3]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Rect _rect(WidgetTester tester, Finder finder) => tester.getRect(finder);

/// Where a panel shows on the screen: its scroll view (the panel itself may be taller).
Rect _shown(WidgetTester tester, Type panel) =>
    tester.getRect(find.ancestor(of: find.byType(panel), matching: find.byType(SingleChildScrollView)).first);

/// The fake map's surface (what a pointer reaches when no panel is over it).
final _mapSurface = find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFFE8E8E8));

void main() {
  group('reduced motion', () {
    for (final reduce in [false, true]) {
      testWidgets('the camera ${reduce ? 'jumps' : 'flies'} to a searched station and a shown line', (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: reduce);
        addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final map = await _pumpApp(tester);
        final container = ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));
        container.read(selectionProvider.notifier).select(const StationSelection('duomo', focus: true));
        await _frames(tester);
        expect(map.focuses, hasLength(1));
        container.read(selectionProvider.notifier).select(null);
        container.read(shownLineProvider.notifier).show('M2');
        await _frames(tester, 14); // past the wait after the camera move
        expect(map.fits, hasLength(1));
        expect(map.animated, [!reduce, !reduce]);
      });
    }
  });

  group('panels on the map', () {
    for (final (name, size, scale) in [
      ('a phone with text at 200%', const Size(360, 740), 2.0),
      ('a phone held sideways', const Size(740, 360), 1.0),
      ('a phone held sideways with text at 200%', const Size(740, 360), 2.0),
      ('a desktop window with text at 200%', const Size(1280, 800), 2.0),
    ]) {
      testWidgets('never overlap on $name, and the disclaimer stays in view', (tester) async {
        await _pumpApp(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull); // no overflow
        final status = _shown(tester, StatusPanel);
        final timeline = _shown(tester, TimelineBar);
        final screen = Offset.zero & size;
        expect(status.intersect(timeline).isEmpty, isTrue, reason: '$status $timeline');
        expect(screen.contains(status.topLeft) && screen.contains(status.bottomRight - const Offset(1, 1)), isTrue);
        expect(screen.contains(timeline.topLeft) && screen.contains(timeline.bottomRight - const Offset(1, 1)), isTrue);
        // The panel scrolls when it is taller than its share: its disclaimer is there to reach.
        await tester.scrollUntilVisible(
          find.text(en.statusSimulated),
          40,
          scrollable: find.ancestor(of: find.byType(StatusPanel), matching: find.byType(Scrollable)).first,
        );
        final disclaimer = _rect(tester, find.text(en.statusSimulated));
        expect(screen.contains(disclaimer.center), isTrue);
        expect(timeline.contains(disclaimer.center), isFalse);
      });
    }

    testWidgets('a phone held sideways puts the time travel bar beside the status panel', (tester) async {
      await _pumpApp(tester, size: const Size(740, 360));
      final status = _shown(tester, StatusPanel);
      final timeline = _shown(tester, TimelineBar);
      expect(timeline.left, greaterThanOrEqualTo(status.right));
    });

    testWidgets('the map between the panels still takes taps and drags', (tester) async {
      await _pumpApp(tester);
      final status = _shown(tester, StatusPanel);
      final timeline = _shown(tester, TimelineBar);
      final gap = Offset(180, (status.bottom + timeline.top) / 2);
      expect(timeline.top - status.bottom, greaterThan(40));
      final hit = tester.hitTestOnBinding(gap);
      final surface = tester.renderObject(_mapSurface);
      expect(hit.path.any((entry) => entry.target == surface), isTrue);
    });

    testWidgets('the clock stays on one line with large text', (tester) async {
      await _pumpApp(tester, textScale: 1.3);
      final clock = find.text('08:00:00');
      expect(clock, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(clock);
      final boxes = paragraph.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 8));
      expect({for (final box in boxes) box.top}, hasLength(1)); // every character on the same line
    });
  });
}
