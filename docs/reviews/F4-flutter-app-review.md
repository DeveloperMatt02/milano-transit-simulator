# F4 · Flutter app review

**Scope:** branch `f4-flutter-app` from its merge-base with `origin/f3-dart-core` (`7b41c41`) to `f5cc496`: 49 commits, mostly `app/` (the Flutter app, its tests, the `app.yml` workflow) plus the F4 changes to `packages/transit_core` (ADR 0006 rule, `LineRoutes`, `decodeJsData`, the manual-clock cap, formatting), `scripts/build_gtfs.py` (`all_routes`) and the docs.
**Date:** 2026-12-08
**Method:** every Dart file under `app/lib` and every library change in `packages/transit_core` read in full; the builder and its Python test, the workflow, the test support code (`FakeMap`, fonts, fixtures), the manifests and the docs read for the claims they make. The test files themselves were sampled, not read one by one. The Gemini review's dispositions table and the bodies of its findings #1, #2, #9, #11 and #19 were checked against the code at `f5cc496` (§4), and the accessibility audit's findings and follow-up table were read; neither review's findings are reported again unless a fix is incomplete. Every suite run locally (Flutter 3.47.7 / Dart 3.13, Node, Python 3) and the CI runs checked. Suspicions were settled with probes rather than by reading alone: a temporary widget test counting service-day builds (deleted afterwards), a timing script for `LineRoutes`, a release web build in a scratch folder (the `app/build/web` folder of the earlier session was left alone), and the sources of the pinned plugins in the pub cache (`maplibre_gl` 0.27.1, `shared_preferences_web` 2.4.3). Not done: tests were not mutation-checked, nothing ran on a phone, and no real GTFS feed was available locally (the 7 real-feed tests are skipped here; CI runs them).

**Independence.** This review was written by a separate session, started after the implementation, which did not write or fix any F4 code. It is the same model family as the implementing sessions, so it is independent of their reasoning but not of their model. Statements about behaviour in Chrome or on the web build below come from `STATO_transit.md` unless the method above says they were checked here.

---

## 1. Health check

| Check | Result |
| --- | --- |
| `flutter analyze` (app) | no issues |
| `flutter test` (app) | 158 pass |
| `dart format --line-length 120` (app `lib test tool`, core) | 0 files changed |
| `dart run tool/sync_synthetic_data.dart --check` | assets up to date with `js/data` |
| `dart analyze --fatal-warnings` (core) | no issues |
| `dart test` (core) | 155 pass, 7 skipped (real feed, need `GTFS_DIR`) |
| `dart test -p node test/js_numbers_test.dart` | 2 / 2 pass |
| `dart run benchmark/engine_benchmark.dart --check` | budgets met. Metro ×20 (59,160 trips): `activeVehicles` p95 0.99 ms (budget 6), `departures` p95 1.67 ms (budget 2; a second run without `--check` on this busy machine gave 2.23 ms, so the margin is thin here, while CI passes). Index build 1,156 ms for metro ×20 and 263 ms for the whole synthetic network (no budget, see L3). The F3 base `7b41c41`, run on the same machine from a `git archive` copy, gives 1,155 ms and 280 ms: the gap with F3's 654 ms is the machine, not F4 |
| `npm test` | 45 / 45 pass |
| `python -m unittest discover -s tests/python` | 48 run, OK, 1 skipped (real feed) |
| `flutter build web --release` (into a scratch folder) | builds, 43 MB |
| CI | *Flutter app* green on `a423c93` (last app change); *Dart core* green on `cb8325b`, which contains `6a31c0d` (last core change); *CI* green on the docs-only head `f5cc496` |

## 2. Against the roadmap

F4 asks for map layers, themes, IT/EN, bottom sheets, departure boards, vehicle tracking, time travel, search, settings and accessibility, with unit, widget and golden tests. All of these are in the app, behind clean seams: `transit_core` computes, the app shows (PRODUCT principle 3); the map sits behind `TransitMapController` with one adapter file importing `maplibre_gl` (ADR 0005); ADR 0005's culling, 500-point cap, one update in flight and adaptive cadence are in `VehicleFeed`, unit-tested. The F3 carry-overs: L4 is done (the core's format check is blocking and passes), L7 is done (time travel by date through `SimControlsNotifier` and `serviceDateProvider`), L3 is only partly done (L3 below).

Parity with the Lite app was checked on its texts: each of the 105 messages of `js/i18n.js` has an ARB counterpart, and of the 44 ARB messages (out of 142) the app never uses, all belong to Lite features replaced by a recorded decision (two views, day type, tabs, Fiord) or still listed as an open point (interface sounds), except one: the network statistics (L4).

The phase is not verified where it matters most for the product: nothing has run on the OnePlus Nord 4, iOS has never compiled, and ADR 0001's web criterion has never been measured (§5).

## 3. Findings

Severity as in F0 and F3: **High** blocks the phase · **Medium** fix in the phase that touches the code · **Low** hygiene · *nit*. Every finding is **open**: this review fixes nothing.

### M1 · On the web the saved theme and language clash with the Lite app's

`SharedPreferencesStore` (`app/lib/src/data/preferences.dart:31-47`) saves `mts.theme` and `mts.lang`, the Lite app's own keys, and ARCHITECTURE §12 (line 273) says the choices are saved "under the Lite app's keys and values". On the web the keys match but the values do not. `shared_preferences_web` 2.4.3 (pinned in `pubspec.lock`) has no prefix for the async API but writes every value as JSON (`lib/shared_preferences_web.dart:204`, `localStorage.setItem(key, _encodeValue(value))`) and reads a value that is not JSON as missing (`_decodeValue`, line 269, returns null on `FormatException`). The Lite app writes and reads the raw strings (`js/themes.js:62-66, 81`, `js/i18n.js:262-266, 296`, the pre-paint script in `index.html:18-19`).

Failure scenario, from F5 on, when Pages serves the Flutter app at `/` and the Lite app at `/lite/` from the same origin:
- a Lite user who chose Noorda dark has `mts.theme = noorda-dark`; the Flutter app cannot decode it and opens in Automatic, with the device language instead of the saved one;
- after a choice in the Flutter app, `mts.theme` holds `"noorda-dark"` with its quotes; the Lite app does not recognise it and falls back to Automatic, and `"it"` read as `"i` gives the browser's language. Each app resets the other's choice.

`preferences_test.dart` uses the in-memory store, so no test can see this. Fix before F5: read and write these two keys as raw strings on the web (a small `package:web` store behind the existing `Preferences` interface), or give the Flutter app its own keys and drop the claim.

### M2 · "Real time" switch right under "not live"

The status panel shows "Simulated positions, not live" and, on the next line, a switch labelled "Real time", on by default (`app/lib/src/ui/status_panel.dart:171-187`; `app_en.arb:31, 502`; `app_it.arb:10, 116`: "Posizioni simulate, non in tempo reale", then "Tempo reale"). The switch means "the clock follows the current time", but next to the disclaimer it reads as "live: on", which is what PRODUCT principle 1 and the brand commitment rule out. The Lite app showed this switch only with `?simulation`; F4 made it always visible (author's decision), so every visitor now sees both lines together. The goldens show it (`test/goldens/line_light_it.png`). Neither the accessibility audit nor the Gemini review raised it. Decision for Matteo: a label that does not say "real time" or "live", for example "Current time" / "Ora attuale", or "Time travel" with the switch inverted.

### L1 · A fresh dataset that cannot be used hides a good saved copy (Android, iOS)

The Gemini #1 fix makes `buildServiceDay` fall back to estimated times when the GTFS files do not parse or compose (`app/lib/src/sim/service_day.dart:162-195`). On Android and iOS a good saved copy may exist, but `GtfsRepository.load()` returns only the fresh download when the published build differs (`app/lib/src/data/gtfs_repository.dart:81-96`), so the copy is never tried. Scenario: a broken build is published; every phone that downloads it shows estimated times for every line, on every start, for as long as that build stays published, while the previous good build sits in the cache. Fix: let `GtfsLoad` carry the saved copy too, and build the day from it when the fresh files give a `gtfsError`. Low because no such build has been seen; note that the Pages deploy is gated on the Python pipeline's tests, not on the Dart composer, so nothing stops one from being published.

### L2 · The cache swap is not crash-safe

`DirectoryGtfsCache.write` (`app/lib/src/data/gtfs_cache_io.dart:37-40`) renames `gtfs` to `gtfs.old`, then `gtfs.new` to `gtfs`. If the process dies between the two renames (the system kills the app in the background, the phone shuts down), `read()` (lines 19-25) finds no `gtfs` directory and reports no copy, although both `gtfs.old` and the complete `gtfs.new` are on disk; the next write deletes `gtfs.old`. An offline start in between gets estimated times. Gemini #2 was about two writes at once, which is fixed; this is a different window. Fix: in `read()`, fall back to `gtfs.new`, then `gtfs.old`, when `gtfs` is missing.

### L3 · F3 review L3 only partly closed

F3 asked for three things: the engine built off the UI thread, a measurement on the OnePlus Nord 4, and a budget for the index build in the benchmark. The first is done on Android and iOS (`compute`, tested in `service_day_test.dart:166`). There is no budget in `engine_benchmark.dart` (lines 22-24 hold only the query budgets), no phone measurement, and on the web the build runs on the main thread at start-up and at every date change. This desktop measured 263 ms for the whole synthetic network and 1,156 ms for metro ×20 (the same as the F3 base on this machine); F3 measured 116-156 ms for a real GTFS day. On a phone's browser that is likely a visible freeze each time a date is picked. ARCHITECTURE §12 (line 236) says the isolate "addresses F3 review L3": it should say "partly", and the budget should be added when the phone numbers exist.

### L4 · The Lite app's network statistics are not ported, and no decision says so

The Lite app's lines tab ends with "Network statistics": vehicles running, scheduled trips, stations or stops (`index.html:104-120`). The Flutter app has no counterpart (the figures appear only in the developer diagnostics, in English), and neither ROADMAP, ARCHITECTURE nor STATO records dropping it, unlike Fiord, the two views, the day type and the sounds. Decision for Matteo: port it (the lines page or the status panel; the engine already counts) or record that it is dropped.

### L5 · Template icons and colours

The web favicon, the PWA icons and the Android launcher icon are byte-identical to Flutter's template (the Flutter logo; compared with `packages/flutter_tools/templates`), and `app/web/manifest.json:6-7` keeps the template's `#0175C2` blue for the browser and splash colours. This belongs to F5, but the APK Matteo is about to install shows the Flutter logo on his home screen.

### L6 · More third-party loads on the web than the open point lists

The roadmap's open point covers maplibre-gl-js from unpkg without SRI. The release build also takes CanvasKit from `https://www.gstatic.com/flutter-canvaskit/` (the bootstrap uses the local copy only with `useLocalCanvasKit`) and any fallback fonts from `https://fonts.gstatic.com/s/` (`fontFallbackBaseUrl` not set), both Flutter defaults, checked in the built `flutter_bootstrap.js` and `main.dart.js`. Add them to the same open point: `flutter build web --no-web-resources-cdn` hosts CanvasKit with the site.

### Nits

- **N1 · "~" on official frequencies.** The frequency box reads "every ~5 min" for every line (`app_en.arb:333`, `app_it.arb:82`, used in `line_details.dart:128-134`), GTFS lines included, while ADR 0006 gives "~" the meaning "estimated time" on boards and vehicles. Screen readers already get "about every 5 min". Suggest "every 5 min" (it is an average), keeping "~" for estimated times only.
- **N2 · An ellipsis can still appear.** Board destinations use `maxLines: 3, overflow: TextOverflow.ellipsis` (`app/lib/src/ui/departure_board.dart:88-89`): with large text a long destination ends in "…", against the no-ellipsis rule for the interface. `TextOverflow.fade`, or no line limit, avoids it.
- **N3 · DEV_SETUP says CI builds iOS.** `docs/DEV_SETUP.md:99` ("CI builds the iOS app on a GitHub-hosted macOS runner") dates from F0; `app.yml` has no iOS job and iOS has never compiled.

## 4. Checked and found sound

What this review probed, traced in the code or checked in a plugin's source:
- **Background build.** The isolate path is exercised by `service_day_test.dart:166` (same trips and vehicles as the synchronous build), so the result of `buildServiceDay` is sendable.
- **One build per date.** A temporary widget test counted builder calls: one per date at start-up, at the 03:00 rollover and after a time-travel date change. The frame loop reading the new date before the status panel subscribes does not cause a second build.
- **`LineRoutes` cost.** 0.9-7.8 ms per line (M1 the dearest) on a synthetic weekday of 25,657 trips, cached per day: fine on the UI thread.
- **Taps and padding on Android.** In `maplibre_gl` 0.27.1, `onMapClick` reports `toScreenLocation` pixels (physical) and `queryRenderedFeatures` takes the rectangle as is, so the app's 48 dp × device pixel ratio is right; camera padding is converted with `Convert.toPixels(density)`. No app layer is interactive, so the plugin always sends `map#onMapClick`.
- **ADR 0006 in the core and the builder.** `isValidOn`, `covers` (feed-wide start, per-route end), the hide rule for lines missing from a feed that lists all routes, and `all_routes` in `build_gtfs.py` (with its Python test) implement points 1-4. In the app the notices appear in the status panel (metro, shown line, close-up and tracked lines), station boards, vehicle and line details and the lines list.
- **Gemini fixes, read in the code against the dispositions table:** #2 (one save per build, queued), #4 (headway inside the stretch of service), #5 (picker range), #8 (slider end at 02:59:30), #12 (query per request and per build), #13 (dark `onPrimary`), #14 (manual step capped at 1 s), #15 (picks by identity), #16 (keyed scroll views) are correct; #1 is correct but incomplete on mobile (L1).
- **Interface copy.** No em or en dashes, middle dots, ellipses (`…` or `...`), spaced hyphens or arrows in the ARB messages, the web files or the Dart string literals (N2 is a rendering overflow, not copy).
- **Android release permissions.** `INTERNET` is in the main manifest, so the release APK can download the datasets and the tiles.

## 5. Not verified

- **Android on a device.** The APK is built by CI and has never run: map start-up under R8, taps on moving vehicles, the bottom sheet, the 20 km² close-up threshold, frame times and the diagnostics figures at a weekday peak (Gemini #9 is deferred to this measurement).
- **iOS.** Never compiled (no CI job).
- **ADR 0001's web criterion.** 300 vehicles with p95 frame time ≤ 16.7 ms in desktop Chrome has never been measured: F2 skipped the web, and F4's checks ran in headless Chrome with software rendering. Close up the app now pushes up to 500 points per frame on the web.
- **Gemini #10** (stale results after a theme switch) has no automated test; it was checked by hand in Chrome by the implementing session.
- **Tests were not mutation-checked** in this review.

## 6. Verdict

F4 delivers the roadmap's feature list with a clear structure and a broad test suite (158 app tests, 155 core tests), and every suite is green locally and in CI. No finding blocks the phase as code. It should not be called closed until the phone has run it, and these are decisions for Matteo:
- **M2:** the wording of the "Real time" switch.
- **L4:** port the network statistics or record that they are dropped.
- **Open points dated "before F4 closes":** the interface sounds, and the offline start (Gemini #11).
- **Already pending:** PRODUCT principle 5 on iOS, the fading of other vehicles when a line is shown, the dark switch thumb.

M1 must be fixed before F5 puts both apps on one origin. L1, L2, L3 (docs and budget) and L5, L6 are small and can go with the next F4 commit or with F5.

## 7. Dispositions

After reading the review, Matteo asked for M1 and the low findings to be fixed ("Sì, correggi", 2026-12-08). The session that wrote this review also wrote the fixes, so **nobody independent had reviewed them** when this section was written; section 8 records the check made afterwards. Sections 1 to 6 stay as they were written. All the fixes are in commit `e9388c9`. M2 and the nits were not part of that request. Matteo decided them afterwards (the last rows).

| Finding | Disposition | Test |
| --- | --- | --- |
| M1 | **Fixed.** On the web, `app/lib/src/data/preferences_store_web.dart` reads and writes `mts.theme` and `mts.lang` as plain `localStorage` strings. It uses `package:web` 1.1.2, which was already in the lock and is now a direct dependency. Android and iOS keep `shared_preferences` (`preferences_store.dart`); `main.dart` picks one with a conditional import. Storage errors are ignored, as in the Lite app. ARCHITECTURE §12 was updated. | `app/test/preferences_web_test.dart` runs in Chrome (`flutter test --platform chrome`, a new step in `app.yml`). It checks that the Lite app's values are read, that choices are written without quotes, and that the device language removes the key. With `shared_preferences_web` in place of the new store the test fails as described in M1: Noorda dark is read as Automatic. |
| L1 | **Fixed.** When a newer build is downloaded, `GtfsLoad.saved` carries the saved copy, and `buildServiceDay` tries it if the new files do not parse or compose. The new files' error stays in the diagnostics, followed by "(the saved copy is used)". The provider saves a download only when the day was built from it (`ServiceDay.gtfsBuiltAt`), so a broken build never replaces the good copy. This has a cost even when nothing fails: after each new download, the text of the old copy stays in memory for the whole run and is sent to the isolate with every day build. Reading the cache only after a failure would avoid that, if the files turn out to be large. | `service_day_test.dart` covers the builder and the providers; `gtfs_repository_test.dart` covers `saved`. With the old save condition (`day.gtfsLoaded`) the provider test fails, because the broken build is written. |
| L2 | **Fixed, but not as section 3 suggests.** `gtfs.new` is never read. A write cut while it is being filled can leave a short file there, and on a first run there is no `gtfs.old`. `read()` would take that file for a copy, and the app would keep it, because its `built_at` matches the published one. Instead, `read()` and `write()` first put `gtfs.old` back when `gtfs` is missing, which is the only state a cut between the two renames can leave. | `gtfs_repository_test.dart` sets up the cut state with a short file in `gtfs.new` and gets the previous copy back; a cut during a first write leaves no copy. Without the recovery the first test fails. |
| L3 | **Docs.** ARCHITECTURE §12 now says the isolate addresses part of F3 review L3. A ROADMAP open point holds the index-build budget and the phone measurement. No budget was set from desktop figures. | None |
| L4 | **Recorded** as an open point for Matteo to port the statistics or drop them, due before F4 closes. Then **ported**, by Matteo's choice (2026-12-09), in the commit that changes this row: the lines list ends with the four figures for the whole network, whatever the filters, under the Lite app's labels, with thousands grouped for the language. | `map_screen_test.dart` scrolls to the figures and checks them against the service day; `accessibility_test.dart` checks them at text ×2, each read with its label. Without the grouping or the merged semantics the tests fail. |
| L5 | **Replaced, as a placeholder.** The web favicon and PWA icons, the Android launcher icons and the iOS icons now use the Lite app's favicon mark: white MI on #E2231A, redrawn at each of the template's sizes. The iOS icons and the maskable web icons fill the whole square, because the system crops them. Android 8 and later also gets an adaptive icon. The manifest colours and a `theme-color` meta use the Lite app's white. A ROADMAP open point keeps the choice of a final mark for Matteo. | None. The Android resources are compiled only by CI's APK job. |
| L6 | **Recorded.** CanvasKit from `www.gstatic.com`, the fallback fonts from `fonts.gstatic.com` and `--no-web-resources-cdn` were added to the unpkg open point. The build flags were not changed. | None |
| M2 | **Fixed by Matteo's choice** ("Ora attuale"), in the commit that adds this row. The switch now reads "Current time" / "Ora attuale"; the ARB key stays `headerRealtime`, after the Lite app's `header.realtime`. The decision is in the ROADMAP decisions log. The Lite app keeps "Tempo reale", which it shows only with `?simulation`. | The eight goldens that show the switch were regenerated. In each one the only pixels that differ fall in an area of about 80 × 11 px where the label is. |
| N1 | **Fixed** after Matteo's "Sì, correggili", in the commit that adds this row. The frequency box reads "every 5 min" / "ogni 5 min", without the ~, and screen readers read the same text. The "~" now marks estimated times only. | `map_screen_test.dart` expects "every N min". In the two line goldens the only change is the frequency, in an area of 58 × 13 px. |
| N2 | **Fixed** in the same commit. Board destinations have no line limit, so they never end in "…". | A new test in `accessibility_test.dart` opens a station board at text ×2 and finds no text cut short with an ellipsis. With the old line limit back it finds 15. |
| N3 | **Fixed** in the same commit. DEV_SETUP now says iOS has never been compiled, and describes the CI job as a plan. | None |

Checks after the fixes, run locally in `app/`:
- the synthetic assets are in sync, formatting is clean and `flutter analyze` finds no issues;
- `flutter test` passes 162 tests: the 158 counted above and 4 new ones. The browser test is skipped on the VM;
- the browser test passes in Chrome;
- the web release build succeeds.

Not checked:
- the APK, since the adaptive icon compiles only in CI;
- any device.

## 8. Independent check of the fixes and of the 2026-12-09 work

Written on 2026-12-09 by the session that coordinates F4, after Matteo's "continua" and "La review, tu dopo". That session wrote none of the commits below, but it wrote earlier F4 code, the Gemini review fixes among it, in some of the same files (`gtfs_repository.dart`, `service_day.dart`, `map_screen.dart`). It checks two ranges:
- `e9388c9..199cb8f`: the fixes in section 7;
- `8dd9967..a7ccdf9`: the work on Matteo's decisions of 2026-12-09: the sounds left out, the network statistics (L4), the start from the saved GTFS copy, the plain base map and the retry on resume (Gemini review #7 and #11).

The code of both ranges was read in full, and so were the tests of the first range; of the second, the tests named below. Tests and mutation checks ran on copies exported with `git archive`, outside the checkout the sessions share.

**No defects found.** Two points, not fixed, for Matteo:
- **Low: the plain style is passed as a JSON string.** maplibre_gl 0.27.1 documents that this works on every platform, and adds "Not recommended for production. Use a file." (its styles page). If the phone test in airplane mode shows a blank map, writing the style to a file in the support directory is the documented alternative.
- **Nit: the browser test does not use `main.dart`'s choice of store.** `preferences_web_test.dart` repeats the conditional import instead, so if `main.dart` went back to `shared_preferences` on the web the test would still pass. One library holding the conditional export, imported by both, would close it.

| Item | Checked how |
| --- | --- |
| L1 | Read with the providers, and with the status panel and settings, which take the release from the day. With the old save condition (`day.gtfsLoaded`), "the saved copy is not overwritten by the build that could not be used" fails. |
| L2 | `write()` traced at each point where it can be cut: while `gtfs.new` fills, after `gtfs.old` is deleted, between the two renames, after the second. Only the cut between the renames leaves `gtfs` missing, and the recovery handles it. Without the recovery in `read()`, "a write cut between its renames keeps the previous copy" fails. |
| M1 | The Lite app's `fiord` theme is read as Automatic and never written back, so the Lite app keeps it. Not mutation-checked here (the row above reports one). |
| L5 | At xxxhdpi the Android foreground mark reaches 89 px from the centre, inside the 132 px safe radius of the adaptive icon. The 15 iOS icons have no alpha channel. |
| M2, N1 | Compared with `06d3539`, the eight goldens that show the switch differ in an 80 × 10 px area at the label (`fec0887`), and the two line goldens also in a 58 × 13 px area at the frequency (`199cb8f`), as the rows above say. |
| N2, L4 | Tests read; not mutation-checked here. No golden shows the statistics box. |
| Start from the saved copy | With `loads()` waiting for the download, four tests fail, among them "the day comes from the saved copy without waiting for the download". "A newer build: the day is built again from it, and it is saved" passes only if a provider watching `gtfsLoadProvider.future` is rebuilt when the stream emits again, as Riverpod 3 documents. Every screen reads the day with `.value`, which keeps the previous day while the next one is built, so no screen falls back to a loading state; "a newer dataset replaces the day of the same date" checks the end state only. |
| Plain base map | Without `_failed = null` on a new style, "a style that failed is tried again after a theme change and back" fails; without the timer cancelled on load, "a style that loads stays" fails. |
| Retry on resume | Without the retry, "a failed download is tried again at each resume, until one brings a newer build" and "resumes during a download add no attempts; the build in use ends the retries" fail. With `onResume` not wired, "offline at start without a saved copy: the official timetable once the app is back" fails; that test sends the resume through the `flutter/lifecycle` channel, as the engine does. |

Runs on the exported copies:
- `199cb8f`: `flutter analyze` finds no issues, 163 tests pass, the browser test passes;
- `b833b8e`: formatting and analysis clean, 179 tests, the browser test;
- `a7ccdf9`: formatting and analysis clean, 183 tests, the browser test.

CI is green on all three, APK included.

Not verified here: any device, so neither the two airplane-mode starts nor a resume after a failed download; the plain map in a browser with WebGL; iOS.

F4 still needs the phone test with the ROADMAP checklist, Matteo's remaining decisions (the final icon mark, PRODUCT principle 5 before iOS is built, the fading of other vehicles when a line is shown, the 113 dp lines list at text ×2) and his approval.
