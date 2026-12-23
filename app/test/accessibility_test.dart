// Accessibility of the app (docs/reviews/F4-accessibility-audit.md): large text and small or
// short screens, the guidelines Flutter checks, and what screen readers and keyboards get.
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/l10n/app_localizations.dart';
import 'package:milano_transit/src/app.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/sim/service_day.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:milano_transit/src/router.dart';
import 'package:milano_transit/src/ui/departure_board.dart';
import 'package:milano_transit/src/ui/detail_sheet.dart';
import 'package:milano_transit/src/ui/line_details.dart';
import 'package:milano_transit/src/ui/status_panel.dart';
import 'package:milano_transit/src/ui/timeline_bar.dart';
import 'package:transit_core/transit_core.dart';

import 'support/fakes.dart';
import 'support/files.dart';

final en = lookupAppLocalizations(const Locale('en'));

/// The app in time travel (both panels on the map) on a weekday morning, without a dataset.
Future<FakeMap> _pumpApp(
  WidgetTester tester, {
  Size size = const Size(360, 740),
  double textScale = 1,
  bool mapAvailable = true,
}) async {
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
        mapAvailableProvider.overrideWithValue(mapAvailable),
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

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MilanoTransitApp)));

void _select(WidgetTester tester, Selection? selection) =>
    _container(tester).read(selectionProvider.notifier).select(selection);

/// A vehicle running now on [line].
String _vehicleOf(WidgetTester tester, String line) {
  final c = _container(tester);
  final day = c.read(serviceDayProvider(c.read(serviceDateProvider))).value!;
  return day.engine.activeVehicles(c.read(simTimeProvider)).firstWhere((v) => v.lineId == line).tripId;
}

/// Flutter's checks: tap targets (48 dp Android, 44 pt iOS), labelled targets, text contrast.
/// Contrast is measured on the rendered pixels, taking the most frequent light and dark
/// colours: the test font draws every glyph as a solid box, so this measures the colours the
/// app sets (with the bundled fonts the anti-aliased edges of small text would win instead).
///
/// [tapTargets] false for Material's own date picker: at 360 dp its day cells are 43 dp wide,
/// set by Flutter, not by the app. Its labels and contrast (the app's colours) are checked.
Future<void> _meetsGuidelines(WidgetTester tester, String where, {bool tapTargets = true}) async {
  for (final guideline in [
    if (tapTargets) ...[androidTapTargetGuideline, iOSTapTargetGuideline],
    labeledTapTargetGuideline,
    textContrastGuideline,
  ]) {
    final result = await guideline.evaluate(tester);
    expect(result.passed, isTrue, reason: '$where, ${guideline.description}: ${result.reason}');
  }
}

/// Where a panel shows on the screen: its scroll view (the panel itself may be taller).
Rect _shown(WidgetTester tester, Type panel) =>
    tester.getRect(find.ancestor(of: find.byType(panel), matching: find.byType(SingleChildScrollView)).first);

/// The fake map's surface (what a pointer reaches when no panel is over it).
final _mapSurface = find.byWidgetPredicate((w) => w is ColoredBox && w.color == const Color(0xFFE8E8E8));

void main() {
  group('Flutter accessibility guidelines', () {
    for (final (theme, language, size, scale) in [
      (ThemeMode.light, 'en', const Size(360, 740), 1.0),
      (ThemeMode.dark, 'it', const Size(360, 740), 2.0),
      (ThemeMode.light, 'it', const Size(1280, 800), 1.0),
      (ThemeMode.light, 'en', const Size(740, 360), 1.0),
      (ThemeMode.dark, 'en', const Size(1280, 800), 1.5),
    ]) {
      testWidgets('every screen, ${theme.name} theme, $language, $size, text ×$scale', (tester) async {
        final semantics = tester.ensureSemantics();
        await _pumpApp(tester, size: size, textScale: scale);
        final c = _container(tester);
        c.read(themeModeProvider.notifier).set(theme);
        c.read(localeProvider.notifier).set(Locale(language));
        await _frames(tester);
        await _meetsGuidelines(tester, 'map');
        await tester.tap(find.byTooltip(language == 'it' ? 'Scegli una data' : en.timeTravelPickDate));
        await _frames(tester);
        await _meetsGuidelines(tester, 'date picker', tapTargets: false);
        await tester.tapAt(Offset.zero); // outside the dialog: closes it
        await _frames(tester);
        _select(tester, const StationSelection('duomo'));
        await _frames(tester);
        await _meetsGuidelines(tester, 'station');
        _select(tester, VehicleSelection(_vehicleOf(tester, 'M1')));
        await _frames(tester);
        await _meetsGuidelines(tester, 'vehicle');
        c.read(shownLineProvider.notifier).show('M2');
        await _frames(tester, 14);
        await _meetsGuidelines(tester, 'line');
        c.read(routerProvider).go(linesPath);
        await _frames(tester);
        await _meetsGuidelines(tester, 'lines');
        c.read(routerProvider).go(settingsPath);
        await _frames(tester);
        await _meetsGuidelines(tester, 'settings');
        semantics.dispose();
      });
    }
  });

  testWidgets('without WebGL a message replaces the map, and boards, lines and search still work', (tester) async {
    final map = await _pumpApp(tester, mapAvailable: false);
    expect(find.text(en.mapUnavailable), findsOneWidget);
    expect(map.tap, isNull); // the map was never built
    expect(find.byType(StatusPanel), findsOneWidget);
    expect(find.byTooltip(en.searchOpen), findsOneWidget);
    _select(tester, const StationSelection('duomo'));
    await _frames(tester);
    expect(find.byType(DepartureBoard), findsOneWidget);
    _container(tester).read(shownLineProvider.notifier).show('M1');
    await _frames(tester);
    expect(find.text(en.panelVehiclesList), findsOneWidget);
  });

  group('screen readers and keyboards', () {
    testWidgets('a line is named once: its badge is not read before its name', (tester) async {
      // F4 review (Gemini #17): "90" then "Line 90" in the line details and in the chip.
      final semantics = tester.ensureSemantics();
      await _pumpApp(tester, size: const Size(412, 892));
      _container(tester).read(shownLineProvider.notifier).show('90');
      await _frames(tester, 4);
      expect(find.bySemanticsLabel(RegExp(r'^90$')), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^90\n')), findsNothing);
      semantics.dispose();
    });

    testWidgets('a line lists its vehicles running; a row opens and follows the vehicle', (tester) async {
      await _pumpApp(tester);
      _container(tester).read(shownLineProvider.notifier).show('M1');
      await _frames(tester, 14);
      expect(find.text(en.panelVehiclesList), findsOneWidget);
      final firstVehicle = find.byIcon(Icons.chevron_right).first; // vehicles come before the stations
      await tester.ensureVisible(firstVehicle);
      await tester.pump();
      await tester.tap(firstVehicle);
      await _frames(tester);
      expect(_container(tester).read(selectionProvider), isA<VehicleSelection>());
    });

    testWidgets('estimated times are spoken as "about", not "tilde"', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpApp(tester); // no dataset: every time is estimated
      _select(tester, const StationSelection('duomo'));
      await _frames(tester);
      final row = find.descendant(of: find.byType(DepartureBoard), matching: find.textContaining('~')).first;
      final label = tester.getSemantics(row).getSemanticsData().label;
      expect(label, contains('about'));
      expect(label, isNot(contains('~')));
      expect(spokenEstimate(en, 'arr. ~14:32'), 'arr. about 14:32');
      semantics.dispose();
    });

    testWidgets('the details take the keyboard focus when they open, and Escape closes them', (tester) async {
      await _pumpApp(tester);
      _select(tester, const StationSelection('duomo'));
      await _frames(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus!.context!;
      expect(focused.findAncestorWidgetOfExactType<IconButton>()?.tooltip, en.panelClose);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await _frames(tester);
      expect(_container(tester).read(selectionProvider), isNull);
    });

    testWidgets('the status panel offers screen readers no unlabelled tap, and the map says where to go', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pumpApp(tester);
      expect(tester.getSemantics(find.byType(StatusPanel)).getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
      expect(find.bySemanticsLabel(en.mapLabel), findsOneWidget);
      semantics.dispose();
    });
  });

  group('details', () {
    for (final size in [const Size(412, 892), const Size(1280, 800)]) {
      testWidgets('another selection opens at the top of the details, $size', (tester) async {
        // F4 review (Gemini #16): the scroll position was kept from the previous details.
        await _pumpApp(tester, size: size);
        _container(tester).read(shownLineProvider.notifier).show('90');
        await _frames(tester, 4);
        Finder scrollable(Type details) =>
            find.ancestor(of: find.byType(details), matching: find.byType(Scrollable)).first;
        double scrolled(Type details) => tester.state<ScrollableState>(scrollable(details)).position.pixels;
        // On a phone the first drag opens the sheet to its full height, the second scrolls it.
        for (var i = 0; i < 2; i++) {
          await tester.drag(scrollable(LineDetails), const Offset(0, -3000));
          await _frames(tester);
        }
        expect(scrolled(LineDetails), greaterThan(0));
        _select(tester, const StationSelection('duomo'));
        await _frames(tester);
        expect(scrolled(StationDetails), 0);
      });
    }

    testWidgets('on a phone the sheet keeps its end clear of the system bar', (tester) async {
      // F4 review (Gemini #18).
      tester.view.padding = const FakeViewPadding(bottom: 40);
      await _pumpApp(tester, size: const Size(412, 892));
      _select(tester, const StationSelection('duomo'));
      await _frames(tester);
      final scroll = tester.widget<SingleChildScrollView>(
        find.ancestor(of: find.byType(StationDetails), matching: find.byType(SingleChildScrollView)).first,
      );
      expect(scroll.padding!.resolve(TextDirection.ltr).bottom, greaterThanOrEqualTo(16 + 40));
    });

    testWidgets('the network statistics fit at text ×2, and each figure reads with its label', (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpApp(tester, textScale: 2.0);
      _container(tester).read(routerProvider).go(linesPath);
      await _frames(tester);
      // One line, so the statistics follow it (they count the whole network anyway).
      await tester.enterText(find.byType(TextField), 'M1');
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text(en.statsStops.toUpperCase()),
        100,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      await tester.pump();
      expect(tester.takeException(), isNull); // no overflow
      for (final label in [en.statsRunning, en.statsTripsToday, en.statsStations, en.statsStops]) {
        final box = find.ancestor(of: find.text(label.toUpperCase()), matching: find.byType(DataBox));
        final value = tester.widget<DataBox>(box).value;
        expect(tester.getSemantics(find.text(label.toUpperCase())).label, '${label.toUpperCase()}\n$value');
      }
      expect(tester.getSemantics(find.text(en.statsTitle.toUpperCase())).flagsCollection.isHeader, isTrue);
      semantics.dispose();
    });

    testWidgets('at text ×2 the search and filters scroll away: the list gets the whole page', (tester) async {
      await _pumpApp(tester, textScale: 2.0);
      _container(tester).read(routerProvider).go(linesPath);
      await _frames(tester);
      await tester.enterText(find.byType(TextField), '1');
      await tester.pump();
      final page = _rect(tester, find.byType(CustomScrollView));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await tester.pump();
      expect(tester.takeException(), isNull); // no overflow
      // Rows fill the page from its top edge, where the search was.
      final rows = [for (final e in find.byType(ListTile).evaluate()) tester.getRect(find.byWidget(e.widget))];
      expect(rows.where((r) => r.top <= page.top && r.bottom > page.top), isNotEmpty);
      expect(find.byType(TextField).hitTestable(), findsNothing);

      // Back at the top the search still holds what was typed.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 2000));
      await tester.pump();
      expect(find.byType(TextField).hitTestable(), findsOneWidget);
      expect(find.widgetWithText(TextField, '1'), findsOneWidget);
    });

    testWidgets('the lines list ends clear of the system bar', (tester) async {
      tester.view.padding = const FakeViewPadding(bottom: 40);
      await _pumpApp(tester);
      _container(tester).read(routerProvider).go(linesPath);
      await _frames(tester);
      await tester.enterText(find.byType(TextField), 'M1');
      await tester.pump();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -2000));
      await tester.pump();
      expect(_rect(tester, find.byType(DataBox).last).bottom, lessThanOrEqualTo(740 - 40));
    });

    testWidgets('the lines list keeps its search and filters clear of a side cutout', (tester) async {
      tester.view.padding = const FakeViewPadding(left: 48);
      await _pumpApp(tester, size: const Size(892, 412));
      _container(tester).read(routerProvider).go(linesPath);
      await _frames(tester);
      expect(_rect(tester, find.byType(TextField)).left, greaterThanOrEqualTo(48));
    });
  });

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

    for (final (name, size) in [
      ('a desktop window', const Size(1280, 800)),
      ('a wide phone held sideways', const Size(892, 412)),
    ]) {
      testWidgets('details at the side leave the panels room on $name', (tester) async {
        // F4 review (Gemini #6): the side panel opened over the time travel bar.
        await _pumpApp(tester, size: size);
        _select(tester, const StationSelection('duomo'));
        await _frames(tester);
        expect(tester.takeException(), isNull); // no overflow
        final details = _rect(tester, find.byType(StationDetails));
        final status = _shown(tester, StatusPanel);
        final timeline = _shown(tester, TimelineBar);
        expect(status.right, lessThanOrEqualTo(details.left), reason: '$status $details');
        expect(timeline.right, lessThanOrEqualTo(details.left), reason: '$timeline $details');
        expect(status.intersect(timeline).isEmpty, isTrue, reason: '$status $timeline');
        expect((Offset.zero & size).contains(timeline.bottomRight - const Offset(1, 1)), isTrue);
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

    testWidgets('a board with large text cuts no name short with an ellipsis (F4 review N2)', (tester) async {
      await _pumpApp(tester, textScale: 2.0);
      _select(tester, const StationSelection('duomo'));
      await _frames(tester);
      expect(find.byType(DepartureBoard), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is RichText && w.overflow == TextOverflow.ellipsis), findsNothing);
    });
  });

  // The iOS app cannot run on the development PC: these run its controls on Flutter's test engine.
  group('Apple controls in the iOS app (PRODUCT.md principle 5)', () {
    final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
    final others = TargetPlatformVariant(TargetPlatform.values.toSet()..remove(TargetPlatform.iOS));

    /// iOS asks for 44 pt targets, labels and contrast.
    Future<void> meetsAppleGuidelines(WidgetTester tester, String where) async {
      for (final guideline in [iOSTapTargetGuideline, labeledTapTargetGuideline, textContrastGuideline]) {
        final result = await guideline.evaluate(tester);
        expect(result.passed, isTrue, reason: '$where, ${guideline.description}: ${result.reason}');
      }
    }

    for (final (theme, scale) in [(ThemeMode.light, 1.0), (ThemeMode.dark, 2.0)]) {
      testWidgets('switch, choices and date wheels, ${theme.name}, text ×$scale', variant: ios, (tester) async {
        final semantics = tester.ensureSemantics();
        await _pumpApp(tester, textScale: scale);
        final c = _container(tester);
        c.read(themeModeProvider.notifier).set(theme);
        await _frames(tester);

        expect(find.byType(CupertinoSwitch), findsOneWidget);
        expect(find.byType(Switch), findsNothing);
        await meetsAppleGuidelines(tester, 'map');

        await tester.tap(find.byTooltip(en.timeTravelPickDate));
        await _frames(tester);
        expect(find.byType(CupertinoDatePicker), findsOneWidget);
        expect(find.byType(DatePickerDialog), findsNothing);
        expect(tester.takeException(), isNull); // no overflow
        await meetsAppleGuidelines(tester, 'date wheels');
        await tester.tap(find.text('Cancel'));
        await _frames(tester);
        expect(find.byType(CupertinoDatePicker), findsNothing);

        c.read(routerProvider).go(settingsPath);
        await _frames(tester);
        expect(find.byType(CupertinoRadio<ThemeMode>), findsNWidgets(3));
        await meetsAppleGuidelines(tester, 'settings');
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    testWidgets('they do what the Material ones do', variant: ios, (tester) async {
      await _pumpApp(tester);
      final c = _container(tester);
      final before = c.read(serviceDateProvider);

      // The wheels: Cancel keeps the date, OK takes the day rolled to.
      Future<void> roll(String button) async {
        await tester.tap(find.byTooltip(en.timeTravelPickDate));
        await _frames(tester);
        await tester.drag(find.text('${before.day}').first, const Offset(0, -64), warnIfMissed: false);
        await _frames(tester);
        await tester.tap(find.text(button));
        await _frames(tester);
      }

      await roll('Cancel');
      expect(c.read(serviceDateProvider), before);
      await roll('OK');
      final picked = c.read(serviceDateProvider);
      expect(picked > before, isTrue);
      expect((picked.year, picked.month), (before.year, before.month));

      await tester.tap(find.byType(CupertinoSwitch));
      await _frames(tester);
      expect(c.read(simControlsProvider).realTime, isTrue);

      c.read(routerProvider).go(settingsPath);
      await _frames(tester);
      await tester.tap(find.text(en.themeNoordaDark));
      await _frames(tester);
      expect(c.read(themeModeProvider), ThemeMode.dark);
      await tester.tap(find.text(en.languageItalian));
      await _frames(tester);
      expect(c.read(localeProvider), const Locale('it'));
    });

    testWidgets('the wheels stay inside the range of the calendar', variant: ios, (tester) async {
      await _pumpApp(tester);
      final c = _container(tester);
      final today = c.read(clockProvider).milanNow.serviceDate;
      await tester.tap(find.byTooltip(en.timeTravelPickDate));
      await _frames(tester);
      final wheels = tester.widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker));
      final last = today.addDays(60);
      expect(wheels.maximumDate, DateTime(last.year, last.month, last.day));
      // Mid-roll the wheels report days past the end: OK takes the last day allowed.
      wheels.onDateTimeChanged(wheels.maximumDate!.add(const Duration(days: 5)));
      await tester.tap(find.text('OK'));
      await _frames(tester);
      expect(c.read(serviceDateProvider), last);
    });

    testWidgets('the time slider still says the time', variant: ios, (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpApp(tester);
      expect(find.byType(CupertinoSlider), findsNothing);
      expect(find.byType(Slider), findsOneWidget);
      expect(find.semantics.byValue('08:00'), findsOne); // not a percentage
      semantics.dispose();
    });

    testWidgets('every other platform keeps the Material controls', variant: others, (tester) async {
      await _pumpApp(tester);
      expect(find.byType(CupertinoSwitch), findsNothing);
      expect(find.byType(Switch), findsOneWidget);
      await tester.tap(find.byTooltip(en.timeTravelPickDate));
      await _frames(tester);
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tapAt(Offset.zero);
      await _frames(tester);
      _container(tester).read(routerProvider).go(settingsPath);
      await _frames(tester);
      expect(find.byType(CupertinoRadio<ThemeMode>), findsNothing);
      expect(find.byType(RadioListTile<ThemeMode>), findsNWidgets(3));
    });
  });
}
