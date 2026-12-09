# F4 adversarial review by Gemini (via Antigravity)

Run on 2026-12-08 at `1346b73`: Gemini 4 Neon (High) through the Antigravity CLI (`agy -p`, plan mode, sandbox, file tools only, no shell). Gemini was asked to find what the author's AI missed, with file:line and a failure scenario for each finding. Its report follows unedited. Each finding was then checked in the code before any change; the dispositions are in the table below.

## Dispositions

Every finding was read against the code at `1346b73` before any change. Each fix came with a test that failed first, except #10 (checked by hand in Chrome) and three parts of #19 (the stops heading, the loading spinner, the WebGL probe). Of the 20 findings, 18 are fixed, 2 are deferred with reasons, and 3 claims inside them turned out false. On 2026-12-09, after Matteo's decisions, #11 was fixed and #7's style fallback was added (rows 7 and 11). Both "unverified items" were checked and are false.

| # | Finding | Checked | Disposition |
|---|---|---|---|
| 1 | GTFS that parses but fails to compose leaves no timetable | Confirmed. The division by zero in `engine.dart` is false: the moving branch runs only when departure < t < next arrival, so the duration is positive. | Fixed in `cb8325b`: composing and building the engine sit inside the fallback, the day uses estimated times with the error, and the copy is not saved. |
| 2 | The downloaded copy saved again on every date, writes overlapping | Confirmed | Fixed in `4944cfa`: saved once per build per run, writes queued, a failed write retried by the next day. |
| 3 | No estimated-times notice for a followed vehicle | Confirmed | Fixed in `2408c40`: the vehicle details show the ADR 0006 line notice, and the status panel counts the followed vehicle's line. |
| 4 | Headway across long service gaps, none at the first pass | Confirmed | Fixed in `6a31c0d` (core): only the stretch of service around the time counts. |
| 5 | Date picker asserts on a date past its range | Confirmed | Fixed in `a423c93`: the range widens to the date shown. |
| 6 | Side details over the time travel bar from 840 dp | Confirmed (32 dp at 1280×800, most of the bar at 892×412) | Fixed in `0833aac`: with the side panel open the panels keep to its left and stack when held sideways. Checked in Chrome at 1280×800. |
| 7 | Without a map the frame loop skipped closing ended trips and hiding dropped lines | Confirmed | Fixed in `2408c40`. Deferred: a fallback when the map style cannot load offline, with #11. Then, by Matteo's decision (2026-12-09), **fixed** in the commit that changes this row: when OpenFreeMap's style has not loaded 10 s after the map was created, the map uses a plain style built from the palette (`map_style.dart`, tested in `map_style_test.dart` with a stand-in map). Not yet seen on a device, nor in a browser. |
| 8 | Slider's right end wraps to 03:00 | Confirmed | Fixed in `a423c93`: the last step is 02:59:30. |
| 9 | Whole-network `activeVehicles` every frame | Confirmed in substance | Deferred: already an open item in `STATO_transit.md`. The diagnostics line shows the time it takes; measure on the OnePlus Nord 4 before filtering in the core. |
| 10 | Stale async results after a theme switch or close | Confirmed | Fixed in `0833aac`: style loads, area reports and taps drop results of a replaced map or a closed screen; a failed area report is no longer unhandled. No widget test (needs the platform map); checked in Chrome with five theme switches 200 ms apart. |
| 11 | Offline start waits for the download timeout; no retry later | Confirmed | Deferred: already an open item; needs Matteo's decision (saved copy at once and a refresh in the background). Then, by Matteo's decisions (2026-12-09), **fixed** in `2d9b59b` and in the commit that adds this sentence: with a saved copy the day is built from it at once, and a newer build downloaded meanwhile replaces it; a failed download is tried again each time the app comes back to the foreground. A first start without network and without a saved copy still waits up to 20 s, as there is nothing else to show but the estimated timetable. Tested in `gtfs_repository_test.dart`, `service_day_test.dart` and `map_screen_test.dart`. |
| 12 | Browser cache defeats the before/after `meta.json` check | Confirmed (Pages sends `max-age=600`) | Fixed in `4944cfa`: `meta.json` asked with a new query each time, data files with their build. Checked in Chrome. Remaining risk: Pages' CDN ignores the query (checked with curl), and the data files carry no build stamp, so a deploy reaching its caches unevenly can still mix builds for a moment. A build stamp in each file belongs to the builder (`scripts/build_gtfs.py`). |
| 13 | Dark theme: white on the accent is 3.29:1 | Confirmed | Fixed in `a423c93`: the panel's near black, 5.35:1. The dark Real time switch now has a dark thumb. |
| 14 | Manual clock jumps after a page or the background | Confirmed | Fixed in `6a31c0d` (core): at most 1 s of wall time per tick in manual mode. |
| 15 | A pick does not refocus the camera | Confirmed in a narrower case: the same station or line picked again after moving the map (a first search pick after a map tap did move it) | Fixed in `2408c40`: picks compared by identity. |
| 16 | Details keep the previous scroll position | Confirmed | Fixed in `a423c93`: scroll view and sheet keyed by the selection. |
| 17 | Slider without a label; badges read before names | The slider part is false: `Slider` puts its `label` on its semantics node (`slider.dart`, `config.label = label`). The badges are confirmed. | Badges fixed in `a423c93`. |
| 18 | No safe area under the phone sheet and beside the lines header | Confirmed | Fixed in `a423c93` (widget tests; not tried on a device with a notch). |
| 19 | `'null'` release, empty stops heading, blank loading details, WebGL probe context | Confirmed | Fixed in `cb8325b` (release, tested) and `a423c93` (the rest, without tests: the heading and the spinner were read in the code, the probe is web only and ran in Chrome). |
| 20 | Test gaps | Confirmed | Fixed in `a423c93`: other metro lines fading, all four ADR 0006 notices, a phone held sideways in the guideline checks (now three window sizes, as the docs say), and the date picker's labels and contrast (Material's 43 dp day cells are outside the tap-size check). The search page and the no-WebGL screen are still outside the guideline loop. |
| U1 | `#simulation` lost to the router's redirect | False: a release build opened at `#simulation` starts with real time off (Chrome, twice). | None |
| U2 | Android padding units for `newLatLngBounds` | False: `maplibre_gl` 0.27.1 converts them with `toPixels(density)` (`Convert.java`). | None |

## Gemini's report

## Adversarial Code Review: Phase F4 (Flutter App & Core Additions)

---

### Critical

#### 1. Corrupt or inconsistent GTFS JSON crashes `buildServiceDay` outside `try/catch` instead of falling back to estimated times
- **Severity:** Critical
- **Where:** `app/lib/src/sim/service_day.dart:165-181`, `app/lib/src/sim/service_day.dart:242-243`, `packages/transit_core/lib/src/gtfs.dart:139-223`, `packages/transit_core/lib/src/gtfs.dart:266-268`, `packages/transit_core/lib/src/gtfs.dart:334-365`, `packages/transit_core/lib/src/engine.dart:218-229`
- **What:** `buildServiceDay` only wraps `GtfsDataset.fromJson` in `try/catch`, leaving `composer.compose(request.date)`, `TransitEngine(...)`, and `dataset?.meta['attribution'] as String?` unprotected. Any type mismatch in `meta.json` or index/length inconsistency in `network.json` / `timetable.json` crashes the entire service-day build and locks the app into `TimetableStatus.failed` (no map network, no vehicles, no search, no lines) instead of falling back to the bundled synthetic timetable.
- **Failure scenario:**
  1. Published `meta.json` contains `"attribution": ["CC BY"]` (non-String) -> `service_day.dart:243` throws `TypeError` outside `try/catch`.
  2. Partial/corrupt `timetable.json` passes `GtfsDataset.fromJson` (which does not validate cross-array lengths or index bounds, and `_patternPlaceIds` is `late final`) -> `composer.compose(request.date)` throws `RangeError` or `StateError` (empty `pattern.stops`) outside `try/catch`.
  3. A GTFS trip with two consecutive stops sharing the same timestamp (`arrivals[i + 1] == departures[i]`) produces `duration == 0`, so `engine.dart:229` computes `jsRound((distance / 0) * 3.6)` -> `UnsupportedError: Infinity or NaN toInt` on every frame where that trip is active.
  4. In cases 1–2, `serviceDayProvider` enters `AsyncError` while `gtfsLoadProvider` keeps the bad files cached in memory; after Riverpod 3's retries exhaust, the status panel permanently displays `"The timetable could not be loaded. Trying again shortly."` with no recovery path.
- **Evidence:**
  ```dart
  // app/lib/src/sim/service_day.dart:165-181
  if (files != null) {
    try {
      dataset = GtfsDataset.fromJson(
        network: _json(files.network),
        timetable: _json(files.timetable),
        shapes: _json(files.shapes),
        meta: _json(files.meta),
      );
    } on Object catch (error) {
      gtfsError = '$error';
    }
  }
  final composer = ScheduleComposer(synthetic: scheduler, gtfs: dataset);
  final schedule = composer.compose(request.date);
  ```
  ```dart
  // app/lib/src/sim/service_day.dart:243
  feedAttribution: dataset?.meta['attribution'] as String?,
  ```
- **Fix:** Validate index bounds, array lengths, non-empty patterns, and monotonic stop times in `GtfsDataset.fromJson`, guard `duration <= 0` in `TransitEngine.vehicleState`, safely type-check `meta['attribution']` (`meta['attribution'] is String ? ... : null`), and fall back to composing with `gtfs: null` if composing or building from `dataset` throws.

---

#### 2. Unsynchronized GTFS cache writes run on every date change and can corrupt or delete the saved copy
- **Severity:** Critical
- **Where:** `app/lib/src/state/providers.dart:53-62`, `app/lib/src/data/gtfs_cache_io.dart:28-41`
- **What:** `serviceDayProvider` triggers an unawaited `gtfsRepositoryProvider.save(files)` on every date build whenever `load.origin == GtfsOrigin.network`, because `gtfsLoadProvider` never changes origin after the first save. `DirectoryGtfsCache.write` uses fixed `gtfs.new` and `gtfs.old` paths with no concurrency lock, so overlapping writes race and can leave the cache directory missing.
- **Failure scenario:** On Android/iOS after a fresh GTFS download (`load.origin == GtfsOrigin.network`), the user opens Time Travel and taps `Tomorrow` then `Next Saturday` within a few hundred milliseconds. Both `serviceDayProvider` builds launch concurrent `DirectoryGtfsCache.write(files)` calls. Write #2 executes `await fresh.delete(recursive: true)` (line 32) or `await old.delete(recursive: true)` (line 37) while Write #1 is writing files to `gtfs.new` or between `dir.rename(old.path)` (line 38) and `fresh.rename(dir.path)` (line 39). Write #1 fails (silently swallowed by `.catchError((Object _) {})`) and `gtfs/` can be left deleted. Even without a race, every date change rewrites several MB with `flush: true`.
- **Evidence:**
  ```dart
  // app/lib/src/state/providers.dart:58-60
  if (load.origin == GtfsOrigin.network && files != null && day.gtfsLoaded) {
    unawaited(ref.read(gtfsRepositoryProvider).save(files).catchError((Object _) {}));
  }
  ```
  ```dart
  // app/lib/src/data/gtfs_cache_io.dart:30-40
  final fresh = Directory('${dir.path}.new');
  final old = Directory('${dir.path}.old');
  if (await fresh.exists()) await fresh.delete(recursive: true);
  ...
  if (await dir.exists()) await dir.rename(old.path);
  await fresh.rename(dir.path);
  ```
- **Fix:** Track the last saved `builtAt` in `GtfsRepository` so each downloaded build is saved at most once per run, and serialize `DirectoryGtfsCache.write` (or use a unique temporary directory name per write).

---

#### 3. Missing ADR 0006 estimated-times notice when tracking a vehicle on an estimated surface line under a valid GTFS feed
- **Severity:** Critical
- **Where:** `app/lib/src/ui/map_screen.dart:293-300`, `app/lib/src/ui/map_screen.dart:482-493`, `app/lib/src/ui/detail_sheet.dart:255-386`
- **What:** Under a valid GTFS feed, a tracked vehicle on an estimated surface line (past `coverage_end`, e.g., Tram 15) can be displayed on the map and in `VehicleDetails` with **no** ADR 0006 estimated-times notice in either the status panel or the vehicle sheet.
- **Failure scenario:**
  1. Valid GTFS feed on 9 October 2026 where Tram 15 is past coverage (`TimetableSource.synthetic`).
  2. User selects Line 15, taps a running Tram 15 vehicle, and hides Line 15 (or zooms into a close-up view where that vehicle is the only Tram 15 vehicle visible, or zooms out past 20 km²).
  3. Because `map_screen.dart:293` puts `v.tripId == tracked` into `always` (passed as `vehicles`, not `nearby`), `feed.nearbyLines` does not include `'15'`.
  4. `_Status` (`map_screen.dart:482-493`) only lists estimated lines from `metroLines`, `shown`, and `nearbyEstimatedLinesProvider`, so it displays `"ATM official timetable, release 426"` with no estimated-line notice.
  5. `VehicleDetails` (`detail_sheet.dart:255-386`) has no `noticeLineEstimated` banner at all (unlike `StationDetails` and `LineDetails`), leaving only unlabelled `~` prefixes.
- **Evidence:**
  ```dart
  // app/lib/src/ui/map_screen.dart:293-299
  bool always(VehicleState v) => v.trip.mode == TransitMode.metro || v.lineId == shown || v.tripId == tracked;
  feed.frame(running.where(always), _palette, tracked: tracked, highlight: shown, nearby: running.where((v) => !always(v)));
  ```
  ```dart
  // app/lib/src/ui/map_screen.dart:484-493
  [
    for (final line in value.metroLines)
      if (value.schedule.sources[line.id] == TimetableSource.synthetic) line.id,
    if (shown != null && value.line(shown)?.mode != TransitMode.metro &&
        value.schedule.sources[shown] == TimetableSource.synthetic) shown,
    for (final line in ref.watch(nearbyEstimatedLinesProvider))
      if (line != shown) line,
  ]
  ```
- **Fix:** Show `l.noticeLineEstimated` in `VehicleDetails` when `day.schedule.feedCoversDate && day.schedule.sources[trip.lineId] == TimetableSource.synthetic`, and include the tracked vehicle's line (when estimated and not already listed) in `_Status.estimatedLines`.

---

#### 4. `LineRoutes.headway` reports normal headway inside multi-hour service gaps and returns `null` at the first pass
- **Severity:** Critical
- **Where:** `packages/transit_core/lib/src/lines.dart:135-145`
- **What:** `LineRoutes.headway(t)` returns the windowed average whenever `to - from >= 3` without checking whether the gap actually straddling `t` exceeds `maxGap`, and returns `null` when `t == p.first` if fewer than 3 passes fall in the half-window.
- **Failure scenario:**
  1. **False headway during no-service hours:** A night line has passes at `03:15`, `03:25`, `03:35`, then no service until `23:30` (a ~20-hour gap). At `t = 03:40` (5 minutes after service ended, with the next vehicle 19 h 50 min away), `t - 1800 = 03:10` and `t + 1800 = 04:10` enclose all 3 early passes (`to - from == 3`), so `headway(03:40)` returns `600` (`"every ~10 min"`) instead of `null` (`"no service"`). The same happens for up to 30 minutes before the first evening pass.
  2. **False "no service" at the first pass:** A line with passes every 40 minutes (`06:00`, `06:40`, `07:20`) queried at `t = 06:00` (`p.first`) has only 1 pass in `[05:30, 06:30)`. It falls through to `next = _lowerBound(p, 06:00) == 0`, hits `if (next == 0 || next == p.length) return null;`, and reports `"no service"` at the exact moment the first bus departs.
- **Evidence:**
  ```dart
  // packages/transit_core/lib/src/lines.dart:136-144
  final p = _passes;
  if (p.isEmpty || t < p.first || t > p.last) return null;
  final from = _lowerBound(p, t - window / 2);
  final to = _lowerBound(p, t + window / 2);
  if (to - from >= 3) return ((p[to - 1] - p[from]) / (to - from - 1)).round();
  final next = _lowerBound(p, t);
  if (next == 0 || next == p.length) return null;
  final gap = p[next] - p[next - 1];
  return gap > maxGap ? null : gap;
  ```
- **Fix:** Compute the straddling gap first (handling `next == 0` with `p.length > 1 ? p[1] - p[0] : null`, and returning `null` whenever the straddling gap exceeds `maxGap`), then compute the windowed average only over passes not separated from `t` by a gap larger than `maxGap`.

---

#### 5. `TimelineBar` date picker crashes with an `AssertionError` when `date` drifts outside `[today - 7, today + 60]`
- **Severity:** Critical
- **Where:** `app/lib/src/ui/timeline_bar.dart:78-87`, `app/lib/src/ui/map_screen.dart:232-235`
- **What:** `showDatePicker` is called with `initialDate: asDate(date)` while clamping `firstDate` to `today - 7` and `lastDate` to `today + 60`, without clamping `initialDate` to that range.
- **Failure scenario:**
  1. In Time Travel, pick `today + 60` from the calendar and let the simulation (e.g. at 60× speed, or after picking "After midnight") cross 27:00 -> `map_screen.dart:234` sets `serviceDateProvider` to `today + 61`.
  2. Alternatively, pick `today - 7` and leave the app open across 03:00 so `today` advances by 1 day.
  3. Tap the calendar button -> `showDatePicker` throws `AssertionError: initialDate must be on or before lastDate` (or `on or after firstDate`).
- **Evidence:**
  ```dart
  // app/lib/src/ui/timeline_bar.dart:80-85
  final picked = await showDatePicker(
    context: context,
    initialDate: asDate(date),
    firstDate: asDate(today.addDays(-7)),
    lastDate: asDate(today.addDays(60)),
  );
  ```
- **Fix:** Clamp `initialDate` into `[firstDate, lastDate]` (or expand `firstDate`/`lastDate` to include `date`).

---

### Major

#### 6. `DetailSheet` side panel overlaps `TimelineBar` on desktop (`1280×800`) and buries it on landscape phones `>= 840 dp`
- **Severity:** Major
- **Where:** `app/lib/src/ui/map_screen.dart:384`, `app/lib/src/ui/map_screen.dart:394`, `app/lib/src/ui/map_screen.dart:424-452`, `app/lib/src/ui/detail_sheet.dart:16`, `app/lib/src/ui/detail_sheet.dart:75-89`
- **What:** `DetailSheet` sits in the root `Stack` independently of `_Panels`, opening a 380 dp right-hand side panel from width `840 dp` upwards. Meanwhile `_Panels` places `TimelineBar` centered horizontally (width up to 560 dp) or in the right `Expanded` column when `_panelsSideBySide` holds (`width >= 720 && height < 560`). Opening any detail sheet while Time Travel is active overlaps `TimelineBar`.
- **Failure scenario:**
  1. **Desktop `1280×800`:** `TimelineBar` spans `x = 360..920`; `DetailSheet` spans `x = 888..1268` (full height for any departure board or line details) -> 32 dp overlap directly over `TimelineBar`'s calendar button and right end of the slider.
  2. **Landscape OnePlus Nord 4 (`892×412`, the author's test phone, used in `map_screen_test.dart:468`):** `_panelsSideBySide` is `true` and `width >= 840` is also `true`. `TimelineBar` sits in the right `Expanded` area (`x = 384..880`), and `DetailSheet` sits over `x = 500..880`, burying almost the entire `TimelineBar`.
  3. `accessibility_test.dart` missed this because it only tests `StatusPanel` vs `TimelineBar` without `DetailSheet` open and only checks `740×360` (below `840`) for landscape.
- **Evidence:**
  ```dart
  // app/lib/src/ui/detail_sheet.dart:75-83
  if (constraints.maxWidth >= sidePanelMinWidth) { // 840.0
    return Align(
      alignment: Alignment.topRight,
      child: SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: SizedBox(width: 380, ...))),
    );
  }
  ```
  ```dart
  // app/lib/src/ui/map_screen.dart:428-438
  if (_panelsSideBySide(MediaQuery.sizeOf(context))) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        topPanel,
        const SizedBox(width: 12),
        Expanded(child: Align(alignment: Alignment.bottomCenter, child: timelinePanel)),
      ],
    );
  }
  ```
- **Fix:** Constrain `_Panels`'s right edge by the side panel width (`380 + 12`) whenever `selected && width >= sidePanelMinWidth`, and do not open a 380 dp side panel on short landscape screens (`height < 560`) where a 360 dp status panel and timeline bar already share the width.

---

#### 7. No-WebGL mode and map style load failure skip `_follow` and hidden-line cleanup, stranding `VehicleDetails` as a blank box
- **Severity:** Major
- **Where:** `app/lib/src/ui/map_screen.dart:258-267`, `app/lib/src/ui/map_screen.dart:301-315`, `app/lib/src/ui/detail_sheet.dart:270`, `app/lib/src/map/maplibre_transit_map.dart:56, 63`
- **What:** `MapScreen._onFrame` returns at line 261 whenever `_map == null || _feed == null`, before checking whether the shown line was hidden by a new service day and before `_follow` closes a finished vehicle's `VehicleDetails`. This occurs both when WebGL is disabled on the web (`_NoMap` never calls `_onReady`) and whenever OpenFreeMap's style URL fails to load (e.g. offline on mobile, where `onStyleLoadedCallback` never fires and no error or fallback is shown).
- **Failure scenario:**
  1. On a browser without WebGL (or on a phone launched offline so `tiles.openfreemap.org` cannot load), open Lines -> Line M1 -> tap a running vehicle from the vehicles list.
  2. Wait for its trip to end (or scrub the timeline / change the date).
  3. Because `_map == null`, `_follow` never runs, `selectionProvider` is never cleared, and `VehicleDetails` (`detail_sheet.dart:270`) renders `const SizedBox(height: 120)` — an empty white/dark box with **no close button** (on desktop/wide web there is no drag handle either).
  4. Similarly, showing tram `2` on an estimated date and switching to a covered GTFS date leaves `_ShownLineChip` and `LineDetails` stuck open (misclassified as `TransitMode.bus` because `day.line('2') == null`) instead of hiding tram `2` per ADR 0006.
- **Evidence:**
  ```dart
  // app/lib/src/ui/map_screen.dart:258-267
  final day = ref.read(serviceDayProvider(ref.read(serviceDateProvider))).value;
  final map = _map;
  final feed = _feed;
  if (day == null || map == null || feed == null) return;
  var shown = ref.read(shownLineProvider);
  if (shown != null && day.line(shown) == null) {
    ref.read(shownLineProvider.notifier).hide();
    shown = null;
  }
  ```
  ```dart
  // app/lib/src/ui/detail_sheet.dart:270
  if (day == null || v == null) return const SizedBox(height: 120); // closing: the trip has ended
  ```
- **Fix:** Run the hidden-line cleanup and the ended-trip selection check (using `day.engine.activeVehicles` or a single-trip lookup) whenever `day != null`, independent of `map != null`. Also handle style-load timeout/failure in `MapLibreTransitMap` (or fall back to an inline blank style so lines, stations, and vehicles still render offline).

---

#### 8. Dragging the timeline slider to the right end wraps back to `03:00:00`
- **Severity:** Major
- **Where:** `app/lib/src/ui/timeline_bar.dart:108-116`, `packages/transit_core/lib/src/clock.dart:52-56, 72-77`
- **What:** The timeline `Slider` has `max: (serviceDayEnd - 1).toDouble()` (`97199`), while `onChanged` rounds to 30-second steps (`(v / 30).round() * 30`). Any value `>= 97185` (the right end of the slider) rounds to `97200` (`serviceDayEnd`), which `SimulationClock.wrap` wraps to `10800` (`03:00:00`).
- **Failure scenario:** Turn Real time off and drag the timeline slider all the way to the right (`02:59:45`–`02:59:59`). `onChanged` passes `97200` to `notifier.setTime`, wrapping `simTime` to `10800` and snapping the thumb all the way back to the left edge (`03:00:00`).
- **Evidence:**
  ```dart
  // app/lib/src/ui/timeline_bar.dart:109-115
  min: serviceDayStart.toDouble(),
  max: (serviceDayEnd - 1).toDouble(),
  value: simTime.clamp(serviceDayStart.toDouble(), (serviceDayEnd - 1).toDouble()),
  ...
  onChanged: (v) => notifier.setTime((v / 30).round() * 30),
  ```
- **Fix:** Set `max: (serviceDayEnd - 30).toDouble()` (02:59:30) or clamp the rounded value to `serviceDayEnd - 30`.

---

#### 9. Hot-path performance: full-network `activeVehicles` (~1,222 vehicles) computed every frame even when throttled, paused, or zoomed out, plus redundant city-wide scans in UI widgets
- **Severity:** Major
- **Where:** `app/lib/src/ui/map_screen.dart:283-300`, `app/lib/src/ui/detail_sheet.dart:266-269`, `app/lib/src/ui/line_details.dart:52-60`, `app/lib/src/ui/line_details.dart:123`, `app/lib/src/ui/lines_screen.dart:41`, `packages/transit_core/lib/src/engine.dart:150-156`
- **What:** Multiple hot paths recompute full `VehicleState` objects (including `haversine`, `bearing`, and interpolation) for all ~1,222 active vehicles city-wide unnecessarily:
  1. `MapScreen._onFrame` calls `day.engine.activeVehicles(clock.simTime)` on **every frame** (60–90 Hz on the OnePlus Nord 4) *before* `VehicleFeed` checks `_inFlight` or `interval` (10 Hz), throwing away 80–90% of the work when throttled, computing ~1,077 unused surface vehicles when zoomed out (> 20 km²), and pushing identical GeoJSON over the platform channel 60–90×/sec even when the simulation is **paused** (`!clock.isPlaying`).
  2. `VehicleDetails.build` (4×/sec) scans `day.engine.activeVehicles(now)` across the entire city just to find one `tripId`.
  3. `LineDetails.build` (4×/sec) calls `day.engine.activeVehicles(now)` across the entire city to filter one line, and then calls `day.engine.countActive(lineId, now)` again on line 123 instead of `${vehicles.length}`.
  4. `LinesScreen.build` calls `day.engine.activeCountsByLine(simTime)` on every search keystroke and filter chip tap; `activeCountsByLine` calls `_active(t, null)`, computing full positions, haversine distances, and bearings for all ~1,222 vehicles just to count `v.lineId`.
- **Failure scenario:** On a mid-range phone at 08:10 peak (1,222 running vehicles), opening `LineDetails` or `VehicleDetails` or pausing time travel runs 60–90 full-city `activeVehicles` passes per second on the UI thread (plus 4–8 more from the open sheet), defeating `VehicleFeed`'s adaptive 10 Hz fallback.
- **Evidence:**
  ```dart
  // app/lib/src/ui/map_screen.dart:286-300
  final running = _running = day.engine.activeVehicles(clock.simTime);
  ...
  feed.frame(running.where(always), _palette, ...); // skips if _inFlight or < interval
  ```
  ```dart
  // app/lib/src/ui/line_details.dart:54 & 123
  for (final v in day.engine.activeVehicles(now)) if (v.lineId == lineId) v,
  ...
  child: DataBox(title: l.panelRunning, value: '${day.engine.countActive(lineId, now)}'),
  ```
- **Fix:** Gate `activeVehicles` and `feed.frame` behind a `feed.ready` check and skip pushes when `(simTime, day, palette, shown, tracked, bounds)` are unchanged; expose `activeVehiclesForLine(lineId, t)` and `vehicleForTrip(tripId, t)` on `TransitEngine`; count active trips in `activeCountsByLine` without computing coordinates/bearings, and memoize counts in `LinesScreen` by `(day, simTime)`.

---

#### 10. `MapLibreTransitMap` async lifecycle races and unhandled exceptions on theme switch or disposal
- **Severity:** Major
- **Where:** `app/lib/src/map/maplibre_transit_map.dart:52-68`, `app/lib/src/map/maplibre_transit_map.dart:224-228`, `app/lib/src/map/maplibre_transit_map.dart:233-300`
- **What:** Async callbacks in `_MapLibreTransitMapState` do not check whether the controller instance has been replaced (e.g., on theme switch, which recreates `MapLibreMap` via `ValueKey(_palette.mapStyle)`) or whether the widget is still `mounted`, and `_reportBounds` lets `getVisibleRegion()` exceptions escape unhandled.
- **Failure scenario:**
  1. User switches theme while `_onStyleLoaded` is mid-way through its 12 `await map.add...` calls. `onMapCreated` replaces `_map` and sets `_layersAdded = false`, then the stale `_onStyleLoaded` finishes and sets `_layersAdded = true` on line 224 for the new uninitialized controller, causing subsequent `setGeoJsonSource` calls to fail.
  2. While dragging the map (`_onCameraMove` -> `unawaited(_reportBounds(moving: true))`), a theme switch or route dispose tears down the map controller -> `await map.getVisibleRegion()` throws an unhandled exception (no `catch`), or resolves after unmount and invokes `widget.onBounds` on a disposed state.
  3. Similarly, `_onMapClick` invokes `widget.onTap` after `await map.queryRenderedFeaturesInRect(...)` without checking `if (!mounted) return;`, which would call `ref.read(...)` on a disposed `ConsumerState`.
- **Evidence:**
  ```dart
  // app/lib/src/map/maplibre_transit_map.dart:224-227
  _layersAdded = true;
  if (!mounted) return;
  widget.onReady(this);
  await _reportBounds();
  ```
  ```dart
  // app/lib/src/map/maplibre_transit_map.dart:282-299
  Future<void> _reportBounds({bool moving = false}) async {
    final map = _map;
    if (map == null) return;
    _reporting = true;
    try {
      final region = await map.getVisibleRegion();
      widget.onBounds(...);
    } finally {
      _reporting = false;
    }
  }
  ```
- **Fix:** Check `if (!mounted || !identical(_map, map)) return;` after every `await` in `_onStyleLoaded`, `_reportBounds`, and `_onMapClick`, catch errors in `_reportBounds`, and clear `_map = null; _layersAdded = false;` in `dispose()`.

---

#### 11. Offline or stalled network blocks startup for 20 seconds even with a saved GTFS copy, and failed downloads never retry later
- **Severity:** Major
- **Where:** `app/lib/src/data/gtfs_repository.dart:66, 74-89`, `app/lib/src/state/providers.dart:34, 53-56`
- **What:** `GtfsRepository.load()` always awaits the network download (up to 20 s timeout) before returning an existing saved cache copy or falling back to synthetic times. Once `gtfsLoadProvider` completes with `GtfsOrigin.none` (or stale cache), there is no retry mechanism or refresh action for the lifetime of the app.
- **Failure scenario:**
  1. A commuter opens the app in a Milan metro tunnel with flaky/blackhole connectivity while a valid cached GTFS dataset is already on disk. For 20 seconds `serviceDayProvider` stays `AsyncLoading`: the map has no metro lines or vehicles, the search button is hidden, and `/lines` shows only a spinner.
  2. If the app was opened completely offline (no cache), `gtfsLoadProvider` resolves once to `GtfsOrigin.none`. When the user exits the metro and regains internet, the app remains stuck on estimated times until force-restarted.
- **Evidence:**
  ```dart
  // app/lib/src/data/gtfs_repository.dart:81-88
  try {
    final fresh = await _download(skipIfBuiltAt: saved?.builtAt).timeout(timeout);
    return fresh == null ? GtfsLoad(saved, GtfsOrigin.cache) : GtfsLoad(fresh, GtfsOrigin.network);
  } on Object catch (error) { ... }
  ```
  ```dart
  // app/lib/src/state/providers.dart:34
  final gtfsLoadProvider = FutureProvider<GtfsLoad>((ref) => ref.watch(gtfsRepositoryProvider).load());
  ```
- **Fix:** Emit the cached `GtfsFiles` immediately (stale-while-revalidate) and check for a newer build in the background; offer a retry/refresh trigger (or re-attempt on app resume when `origin == GtfsOrigin.none` or the loaded feed has expired).

---

#### 12. Browser HTTP caching defeats `GtfsRepository`'s before/after `meta.json` consistency check on the web
- **Severity:** Major
- **Where:** `app/lib/src/data/gtfs_repository.dart:54-63`, `app/lib/src/data/gtfs_repository.dart:96-110`
- **What:** `_download` fetches `meta.json` before and after `network.json`, `timetable.json`, and `shapes.json` to ensure a GitHub Pages deploy mid-download cannot mix two builds. However, `httpFetcher` performs plain `client.get(root.resolve(name))` requests with no cache bypass, and on the web the browser's HTTP cache applies (GitHub Pages serves static assets with `Cache-Control: max-age=600`).
- **Failure scenario:**
  1. A web user loads the page right as a CI deploy replaces `data/gtfs/`.
  2. First `fetch('meta.json')` returns build B1 and populates the browser's HTTP cache for 10 minutes.
  3. `fetch('network.json')` or `fetch('timetable.json')` hits the network after the deploy and returns build B2.
  4. Second `fetch('meta.json')` 200 ms later is served straight from the browser HTTP cache (still B1), so `builtAt == builtAt` passes and B1 `meta.json` / B2 `timetable.json` are silently mixed.
- **Evidence:**
  ```dart
  // app/lib/src/data/gtfs_repository.dart:56-57 & 98-106
  final response = await client.get(root.resolve(name));
  ...
  final meta = await fetch('meta.json');
  ...
  if (GtfsFiles.builtAtOf(await fetch('meta.json')) == builtAt) {
  ```
- **Fix:** Append a cache-busting query parameter (e.g. `?t=<timestamp>` or `?_=<attempt>`) to the `meta.json` fetches (or pass `Cache-Control: no-cache` on the verification check) and pass `?v=<builtAt>` when fetching the data files if supported, or validate consistency across the decoded JSONs.

---

#### 13. Dark theme `ColorScheme.onPrimary` (`#FFFFFF`) on `primary` (`#FF4D40`) fails WCAG AA contrast (3.29:1)
- **Severity:** Major
- **Where:** `app/lib/src/theme/noorda.dart:120`, `app/lib/src/theme/noorda.dart:151-156`, `app/test/theme_test.dart:31-46`
- **What:** `noordaDark` sets `ColorScheme.primary` (and `error`) to `#FF4D40` (`noordaDark.accent`) with `onPrimary: Color(0xFFFFFFFF)`. White text on `#FF4D40` has a WCAG contrast ratio of **3.29:1**, below the required 4.5:1 for normal text (line 154 already switched `onSecondary` to `p.panel` in dark mode for the same reason, but missed `onPrimary` and `onError`).
- **Failure scenario:** Switch to Noorda dark, turn Real time off, and open the Material `DatePickerDialog` (`Icons.calendar_month`): the selected day number is drawn in `#FFFFFF` on `#FF4D40` at 3.29:1 contrast. `theme_test.dart` missed it because it only checks `p.accent` against `p.panel`, and `accessibility_test.dart` never opens `DatePickerDialog`.
- **Evidence:**
  ```dart
  // app/lib/src/theme/noorda.dart:120 & 151-156
  accent: Color(0xFFFF4D40),
  ...
  primary: p.accent,
  onPrimary: const Color(0xFFFFFFFF),
  secondary: p.focus,
  onSecondary: brightness == Brightness.dark ? p.panel : const Color(0xFFFFFFFF),
  error: p.accent,
  onError: const Color(0xFFFFFFFF),
  ```
- **Fix:** Use `p.panel` (`#17191D`, ~5.3:1 on `#FF4D40`) for `onPrimary` and `onError` in dark mode, and assert `contrastRatio(scheme.onPrimary, scheme.primary) >= 4.5` (and `onSecondary`/`onError`) in `theme_test.dart`.

---

#### 14. Manual time-travel clock jumps forward while browsing `/lines` or `/settings`, and multi-day jumps only advance the date by 1 day
- **Severity:** Major
- **Where:** `packages/transit_core/lib/src/clock.dart:81-96`, `app/lib/src/ui/lines_screen.dart:40`, `app/lib/src/ui/map_screen.dart:232-235`
- **What:** `lines_screen.dart:40` claims `"the map's clock pauses under this page"`, but only `MapScreen`'s `Ticker` pauses while `/lines` or `/settings` is on top (or when the app is backgrounded). Because `SimulationClock.tick()` computes `dt` from a monotonic `Stopwatch`, returning to the map advances `simTime` by the entire wall-clock duration multiplied by `speed`. Moreover, if `dt * speed` crosses more than one 24-hour service day, `map_screen.dart:234` only calls `date.addDays(1)` once.
- **Failure scenario:** Turn Real time off, set speed to `60×`, keep playing, and spend 30 seconds browsing `/lines` or `/settings`. Upon returning to the map, the simulation immediately jumps forward by 30 minutes (or wraps into the next day; if backgrounded for 40 minutes at 60×, 40 simulated hours elapse but `serviceDate` only advances by 1 day instead of 2).
- **Evidence:**
  ```dart
  // packages/transit_core/lib/src/clock.dart:82-96
  final now = _monotonicMs();
  final dt = (now - _lastTick) / 1000;
  _lastTick = now;
  ...
  if (isPlaying) {
    final next = simTime + dt * speed;
    simTime = wrap(next);
    return next >= serviceDayEnd;
  }
  ```
  ```dart
  // app/lib/src/ui/map_screen.dart:232-235
  if (clock.tick()) {
    final date = ref.read(serviceDateProvider);
    ref.read(serviceDateProvider.notifier).set(clock.isRealTime ? clock.milanNow.serviceDate : date.addDays(1));
  }
  ```
- **Fix:** Clamp `dt` in manual mode (e.g. to a single frame / 100 ms, or reset `_lastTick` when `MapScreen`'s ticker resumes / `TickerMode` toggles) so the manual clock actually pauses while off-screen or suspended, and compute the exact day delta `((next - serviceDayStart) / secondsPerDay).floor()` if multi-day jumps remain possible.

---

#### 15. Re-selecting an already-open station from search or an already-shown line from `/lines` fails to refocus the camera
- **Severity:** Major
- **Where:** `app/lib/src/state/providers.dart:191-234`, `app/lib/src/state/providers.dart:248-251`, `app/lib/src/ui/map_screen.dart:199`, `app/lib/src/ui/map_screen.dart:214`
- **What:** `StationSelection` and `LineSelection` intentionally exclude `focus` from `operator ==`, so Riverpod's `Notifier` ignores `select(StationSelection(id, focus: true))` when `StationSelection(id, focus: false)` is already active. In addition, `_placeFocused` and `_lineFocused` remain equal to the id while that selection stays open, preventing a second focus/fit even if `focus` were already `true`.
- **Failure scenario:**
  1. Tap `Duomo` on the map (`StationSelection('duomo', focus: false)`), pan the map away to another district, then open Search and pick `Duomo`.
  2. `_openSearch` calls `select(StationSelection('duomo', focus: true))`. Because `StationSelection('duomo', focus: true) == StationSelection('duomo', focus: false)` is `true`, Riverpod drops the update and the camera never moves back to Duomo.
  3. Same for opening `/lines` and re-selecting the line whose `LineDetails` is already open after panning away.
- **Evidence:**
  ```dart
  // app/lib/src/state/providers.dart:196-200
  /// Move the camera to it (chosen from the search, not tapped on the map). Not part of equality.
  final bool focus;

  @override
  bool operator ==(Object other) => other is StationSelection && other.placeId == placeId;
  ```
- **Fix:** Include a monotonic request token (or handle camera focus via an explicit one-shot callback/event instead of a field ignored by `==`) so every explicit search pick or line pick triggers a camera move.

---

#### 16. `DetailSheet` keeps the previous scroll position when switching to a different station, vehicle, or line
- **Severity:** Major
- **Where:** `app/lib/src/ui/detail_sheet.dart:57-61`, `app/lib/src/ui/detail_sheet.dart:84`, `app/lib/src/ui/detail_sheet.dart:96-108`
- **What:** Only the inner `details` widget receives a `ValueKey`, while the enclosing `SingleChildScrollView` (wide layout) and `DraggableScrollableSheet` / `SingleChildScrollView` (phone layout) have no key. Switching selections reuses the same `ScrollPosition`.
- **Failure scenario:** Open Line 90 details, scroll down past the vehicles list to a stop near the bottom of the stops list, and tap it. `StationDetails` opens scrolled to the bottom of the departure board, with the station name, line badges, ADR 0006 notice, and close button scrolled off the top of the panel.
- **Evidence:**
  ```dart
  // app/lib/src/ui/detail_sheet.dart:84
  child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: content),
  ```
  ```dart
  // app/lib/src/ui/detail_sheet.dart:102-107
  builder: (context, scroll) => _Panel(
    child: SingleChildScrollView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const _Handle(), content]),
    ),
  ),
  ```
- **Fix:** Key the `SingleChildScrollView` (or jump its `ScrollController` to `0`) when `selection` changes, and reset/key `DraggableScrollableSheet` if appropriate.

---

### Minor

#### 17. Accessibility follow-up gaps: timeline `Slider` has no semantic label, and decorative `LineBadge` duplicates remain in `LineDetails` and `_ShownLineChip`
- **Severity:** Minor
- **Where:** `app/lib/src/ui/timeline_bar.dart:108-116`, `app/lib/src/ui/line_details.dart:85-94`, `app/lib/src/ui/map_screen.dart:584-590`
- **What:**
  1. `TimelineBar`'s `Slider` passes `label: l.timelineLabel` without setting `divisions` and without wrapping in `Semantics(label: l.timelineLabel)`. In Material `Slider`, `label` is only the floating value-indicator tooltip (suppressed when `divisions == null`), not an accessibility label, so screen readers hear only `"08:00"` with no control name.
  2. The audit follow-up wrapped `LineBadge` in `ExcludeSemantics` in `LinesScreen` (`lines_screen.dart:155`) to avoid announcing `"90, Line 90"`, but missed the identical pattern in `LineDetails` (`line_details.dart:85`) and `_ShownLineChip` (`map_screen.dart:584`).
- **Failure scenario:** A screen-reader user focuses the timeline slider and hears `"08:00, slider"` with no indication that it is the simulation timeline; focusing a line header or chip announces `"90"` followed immediately by `"Line 90"`.
- **Evidence:**
  ```dart
  // app/lib/src/ui/timeline_bar.dart:108-116
  Slider(
    min: serviceDayStart.toDouble(),
    max: (serviceDayEnd - 1).toDouble(),
    value: simTime.clamp(serviceDayStart.toDouble(), (serviceDayEnd - 1).toDouble()),
    semanticFormatterCallback: (v) => formatClock(v, withSeconds: false),
    label: l.timelineLabel,
    ...
  )
  ```
- **Fix:** Wrap the `Slider` in `Semantics(label: l.timelineLabel, child: ...)` and wrap the decorative `LineBadge` in `ExcludeSemantics` in `LineDetails` and `_ShownLineChip`.

---

#### 18. Missing `SafeArea` padding in mobile `DetailSheet` and landscape `LinesScreen` header
- **Severity:** Minor
- **Where:** `app/lib/src/ui/detail_sheet.dart:96-109`, `app/lib/src/ui/lines_screen.dart:48-84`
- **What:** On phones, `DetailSheet`'s `DraggableScrollableSheet` has no `SafeArea` (only fixed 16 dp bottom padding), so the last departure or stop row can sit behind the iOS home indicator or Android gesture bar. In `LinesScreen`, the search `TextField` and filter `ChoiceChip` row sit outside `SafeArea`, so in landscape on notched devices they can overlap horizontal display cutouts.
- **Failure scenario:** Open a station board or line stops list on an iPhone or gesture-navigation Android phone and scroll to the last item: it renders underneath the home indicator pill.
- **Evidence:**
  ```dart
  // app/lib/src/ui/detail_sheet.dart:103-106
  child: SingleChildScrollView(
    controller: scroll,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: ...,
  )
  ```
- **Fix:** Add `MediaQuery.paddingOf(context).bottom` (or `SafeArea(top: false, ...)`) to the bottom sheet's padding, and wrap `LinesScreen`'s header controls in `SafeArea(top: false, bottom: false, ...)`.

---

#### 19. Minor empty/loading/edge-case blemishes (`feedVersion` `'null'`, orphaned `STOPS` header, blank loading `VehicleDetails`, unreleased WebGL probe context)
- **Severity:** Minor
- **Where:** `app/lib/src/sim/service_day.dart:242`, `app/lib/src/ui/line_details.dart:192-198`, `app/lib/src/ui/detail_sheet.dart:270`, `app/lib/src/map/webgl_web.dart:19-26`
- **What:**
  1. `service_day.dart:242` formats `feed['version']` as `'${feed['version']}'`, which yields the literal string `'null'` (displaying `"ATM official timetable, release null"`) if `meta['feed']` is a map missing `'version'`.
  2. `line_details.dart:192-198` renders the `"STOPS"` section heading even when `!info.hasTimetable` (`TimetableSource.none`), leaving an empty heading with no rows and no `"No trips"` text beneath it.
  3. `detail_sheet.dart:270` renders a blank `SizedBox(height: 120)` when `day == null` (while a new service date is loading), unlike `StationDetails` and `LineDetails` which show a `CircularProgressIndicator`.
  4. `webgl_web.dart:22` acquires a WebGL context on an off-screen canvas without calling `WEBGL_lose_context.loseContext()`, holding one of the browser's limited WebGL context slots until GC.
- **Failure scenario:** Open a line that has `TimetableSource.none` (listed in GTFS, past coverage, not in 2024–25 synthetic data): `LineDetails` ends with a bare `"STOPS"` heading and nothing below it. Or switch dates while `VehicleDetails` is open: the sheet flashes blank instead of a spinner.
- **Evidence:**
  ```dart
  // app/lib/src/sim/service_day.dart:242
  feedVersion: dataset == null ? null : (feed is Map<String, dynamic> ? '${feed['version']}' : '?'),
  ```
  ```dart
  // app/lib/src/ui/line_details.dart:192-198
  Text(mode == TransitMode.metro ? l.panelStationsList : l.panelStopsList, style: label),
  const SizedBox(height: 4),
  if (routes.isEmpty && (info?.hasTimetable ?? true))
    Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(l.lineNoTrips, ...)),
  ```
- **Fix:** Use `feed is Map<String, dynamic> && feed['version'] != null ? '${feed['version']}' : '?'`; hide the `"STOPS"` header when `!(info?.hasTimetable ?? true)`; show a `CircularProgressIndicator` in `VehicleDetails` when `day == null`; call `loseContext()` after probing WebGL.

---

#### 20. Test gaps: one test cannot fail on its claimed behaviour, and `accessibility_test.dart` covers fewer sizes/screens than documented
- **Severity:** Minor
- **Where:** `app/test/map_screen_test.dart:453-458`, `app/test/accessibility_test.dart:104-135`, `app/test/l10n_test.dart:48-59`, `docs/ARCHITECTURE.md:311`
- **What:**
  1. `map_screen_test.dart:453` is named `'a metro line: the others fade, its stations listed, named once in the notice'`, but runs against `fixtureGtfs()` which only contains `M1` (`all_routes: true` hides `M2`–`M5`). Its assertion `expect({for (final f in features(map.networks.last)) prop(f, 'l'): prop(f, 'o')}, {'M1': 1.0})` checks no other metro line and passes even if fading other metro lines is broken.
  2. `ARCHITECTURE.md:311` claims `accessibility_test.dart` checks Flutter's guidelines at three window sizes on every screen, but `accessibility_test.dart:104-109` only checks two sizes (`360×740` and `1280×800`, omitting landscape) and never checks `PlaceSearchDelegate`, `DatePickerDialog`, or `_NoMap`.
  3. `l10n_test.dart:48-59` verifies ADR 0006 wording only for `it['noticeAppEstimated']` and `en['noticeLineEstimated']`, not `en['noticeAppEstimated']` or `it['noticeLineEstimated']`.
- **Failure scenario:** Breaking `highlight == line.id ? 1.0 : 0.3` for metro lines in `metroLinesGeoJson` (when a metro line is highlighted) would still pass `map_screen_test.dart:453`.
- **Evidence:**
  ```dart
  // app/test/map_screen_test.dart:453-458
  testWidgets('a metro line: the others fade, its stations listed, named once in the notice', (tester) async {
    final gtfs = fixtureGtfs(editNetwork: coverageEnd('M1', '2026-10-05'));
    final map = await phone(tester, now: DateTime.utc(2026, 10, 6, 8), gtfs: GtfsLoad(gtfs, GtfsOrigin.cache));
    container(tester).read(shownLineProvider.notifier).show('M1');
    await settle(tester);
    expect({for (final f in features(map.networks.last)) prop(f, 'l'): prop(f, 'o')}, {'M1': 1.0});
  ```
- **Fix:** Add a second metro line (or test without GTFS) in the metro-line fading test so it asserts `M2`–`M5` have opacity `0.3`; add landscape, search, date picker, and no-WebGL checks to `accessibility_test.dart`; assert all four ADR 0006 notice strings in `l10n_test.dart`.

---

### Unverified Items

1. **`#simulation` fragment vs `go_router` redirect timing on the web (`app/lib/src/router.dart:30`, `app/lib/src/state/providers.dart:343-345`):** `startInSimulationProvider` reads `Uri.base` lazily on the first `MapScreen.build`. Because `go_router` redirects `/simulation` (from `#simulation`) to `/`, if `Router` reports the redirected URL to the browser history before `MapScreen.build` runs, `Uri.base.fragment` will already be `'/'` instead of `'simulation'`. Confirm by opening a release web build at `/#simulation` in a browser (and fix robustly by capturing the initial `Uri.base` in `main()` before `runApp`).
2. **`CameraUpdate.newLatLngBounds` padding units on Android (`app/lib/src/map/maplibre_transit_map.dart:359-373`):** `_onMapClick` multiplies 48 dp by `devicePixelRatio` on Android because `maplibre_gl` uses physical pixels on Android, whereas `fitBounds` passes logical `EdgeInsets` directly to `CameraUpdate.newLatLngBounds`. Confirm on an Android device (or by inspecting `maplibre_gl` 0.27.1's Android plugin) whether `newLatLngBounds` expects logical or physical pixels; if physical, line fits on high-DPI Android phones under-pad by ~2.5–3×.

---

### Checked and Found Sound

- **Milan CET/CEST wall-clock and EU DST transitions (`packages/transit_core/lib/src/calendar.dart:120-134`):** Spring-forward (01:59 CET -> 03:00 CEST) and fall-back (02:59 CEST -> 02:00 CET -> 03:00 CET) boundaries and `serviceDate` rollover at 03:00 local time are accurate.
- **ADR 0006 core coverage & hiding logic (`packages/transit_core/lib/src/gtfs.dart`, `schedule.dart`):** `feedStart`/`feedEnd`, `isValidOn`, `covers`, `all_routes` handling for hidden lines vs older datasets, and 53-bit JS-safe bitmasks/polyline decoding are sound.
- **Camera offset & area math (`app/lib/src/map/camera_math.dart`):** `lonPerPixel`, `zoomShowingArea`, `centreShowingAt` sign conventions, `uncovered`, and `fitPadding` proportional shrinking are mathematically correct.
- **`VehicleFeed` culling, thinning, and adaptive cadence (`app/lib/src/map/vehicle_feed.dart`):** Close-up culling of all vehicles (tracked excepted), stable thinning to `maxPoints`, single in-flight guard, and EMA-driven 10 Hz hysteresis work as specified.
- **Tap candidate matching (`app/lib/src/map/transit_map.dart:87-102`):** Nearest-by-haversine selection with vehicles winning ties over stations at the same coordinates is sound.
- **`PointerInterceptor` placement (`app/lib/src/ui/map_screen.dart:360-381`, `detail_sheet.dart:125`):** Covers panels, chips, sheets, and full-map cover whenever a dialog/dropdown/search/page route sits above `MapScreen`.
- **Android Back (`PopScope`) hierarchy (`app/lib/src/ui/map_screen.dart:332-343`):** Closes details first, then hides the shown line, then allows popping the app.
- **Reduced motion camera setting (`app/lib/src/map/maplibre_transit_map.dart:321-327`, `map_screen.dart:329`):** Propagates `MediaQuery.disableAnimationsOf(context)` to `moveCamera` vs `animateCamera`.
- **Spoken estimates (`app/lib/src/ui/departure_board.dart:25-26`):** `spokenEstimate` converts `~4 min` and `arr. ~14:32` cleanly in both languages without leaving `~` in semantics.
- **Untrusted GTFS colours and URL parameter allowlisting (`app/lib/src/map/geojson.dart`, `providers.dart:178-184`, `router.dart:30`):** GTFS `route.color` is ignored in favour of palette colours, `?lang=` is strictly allowlisted to `{'it', 'en'}`, and unknown routes redirect to `/`.
- **Interface copy punctuation (`app/lib/l10n/app_en.arb`, `app_it.arb`, `app/lib/src/ui/**`, `app/web/**`):** No em dashes, en dashes, middle dots, or ellipses remain in user-visible UI text; all four ADR 0006 notice strings match the ADR table word for word.
- **CI workflow and synthetic-asset sync (`.github/workflows/app.yml`, `app/tool/sync_synthetic_data.dart`):** Pins Flutter 3.47.7, enforces lockfile, checks asset parity with `js/data`, formatting, analysis, tests, web build, and arm64 APK build.
