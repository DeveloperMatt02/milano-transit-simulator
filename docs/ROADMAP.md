# Roadmap

From a synthetic-timetable web app to a multiplatform app (web, Android, iOS) built on the city's real GTFS timetable.

Decisions: [ADR index](adr/README.md) · Starting point: [F0 baseline review](reviews/F0-baseline-review.md)

---

## Phases

| Phase | Goal | Where it runs / is tested | Status |
| --- | --- | --- | --- |
| **F0** Foundations | ADRs, roadmap, baseline review, engine benchmark, dev setup guide | Node + Python (here) | ✅ Done |
| **F1** GTFS data pipeline | `build_gtfs.py`: patterns + time profiles + calendars + simplified shapes; metro stops matched to the JS network stations (the 125 stations are a cross-check in the real-feed test); size budget test; fixture mini-GTFS tests; scheduled refresh workflow; deploy gated on tests; SRI on CDN resources | Python (here), workflow on GitHub | ✅ Done |
| **F2** Flutter + MapLibre spike (go/no-go) | Metro network + animated vehicles on web and Android against the criteria in ADR 0001 (300 must pass, 3,000 measured); compare `maplibre_gl` and `maplibre`; ADR 0005 with the numbers | GitHub Actions builds, author's OnePlus Nord 4 ([archived](benchmarks/f2-map-spike/README.md)) | ✅ Done — `maplibre_gl` ([ADR 0005](adr/0005-map-library-maplibre-gl.md)) |
| **F3** Dart core | `packages/transit_core`: time model, calendar, synthetic scheduler, GTFS model, simulation with time-bucket and stop indexes; **parity tests** against the JS engine on shared fixtures; engine time budget asserted in CI | `dart test` (PC + CI) | ✅ Approved 2026-12-05 ([review](reviews/F3-dart-core-review.md)) |
| **F4** Flutter app, feature parity | Install [Impeccable](https://impeccable.style/docs/) on the author's PC at the start of F4 for UI audits; map layers, themes, IT/EN, bottom sheets, departure boards, vehicle tracking, time travel, search, settings, accessibility; unit, widget and golden tests | PC + CI | 🚧 In progress (`f4-flutter-app`) |
| **F5** Distribution | Web on Pages (Flutter at `/`, Lite at `/lite/` with deprecation banner); Android APK/AAB signed in CI; iOS unsigned build on macOS runner | GitHub Actions | — |
| **F6** New features | ✅ Lines and vehicles along streets and tunnels, moved before F5 (`f6-real-paths`, [ADR 0007](adr/0007-paths-between-stops.md)); to do: frequency heat-map per segment and hour; journey planner between two stops (Connection Scan Algorithm); suburban S lines if a Trenord feed is usable; M5 Monza extension when it opens | PC + CI | — |
| **F7** Clean-up | README, ARCHITECTURE and TECHNICAL_DESIGN rewritten for the Flutter app; Lite removal date set | — | — |

Every phase ends with: tests green, an independent code review, docs updated, and the author's approval before the next phase starts. Each phase lives on its own branch (`f1-gtfs-pipeline`, …) and is merged by the author.

## Decisions log

| Date | Decision |
| --- | --- |
| 2026-10-10 | Flutter chosen for web, Android and iOS, gated by the F2 spike ([ADR 0001](adr/0001-flutter-multiplatform-app.md)) |
| 2026-10-10 | GTFS feed of the Comune di Milano verified and adopted as primary source, synthetic timetable as fallback ([ADR 0002](adr/0002-gtfs-primary-data-source.md)) |
| 2026-10-10 | JS app kept as deprecated "Lite" with a banner pointing to the Flutter app, removed later ([ADR 0003](adr/0003-js-lite-deprecation.md)) |
| 2026-10-10 | GTFS fallback per route and day, compact format v1, datasets rebuilt by CI and not committed, refresh twice a week ([ADR 0004](adr/0004-gtfs-dataset-format-and-refresh.md)) |
| 2026-10-11 | Map library `maplibre_gl` 0.27; both candidates passed 300 vehicles at 60 fps, `maplibre` 0.3.6 fails in R8 release builds; viewport culling required for the whole network; Flutter pinned to 3.47.7 ([ADR 0005](adr/0005-map-library-maplibre-gl.md)) |
| 2026-12-05 | Impeccable 4.10.0 installed for Claude Code (pinned, [DEV_SETUP](DEV_SETUP.md#impeccable-ui-design-and-audits-from-f4)); `/impeccable init` wrote [PRODUCT.md](../PRODUCT.md): curious people first, commuters second; design adapts to iOS and Android; which Lite styles carry over is decided during F4 |
| 2026-12-05 | F3 approved after the [independent review](reviews/F3-dart-core-review.md). Fallback rule per line and day decided: estimate what the feed does not cover, hide lines missing from a valid feed, coverage from the first date of the feed, partial nights accepted, notice wording with the 2024-25 vintage ([ADR 0006](adr/0006-fallback-rule-per-line-and-day.md)) |
| 2026-12-05 | Flutter app in [`app/`](../app/README.md), id `io.github.developermatt02.milanotransit`. On Android and iOS the GTFS datasets are downloaded from the site and saved, then used without network; with no saved copy every line shows estimated times. Packages at least two weeks old: Riverpod 3.5.0, and maplibre_gl 0.27.1 as in ADR 0005, although 0.28 is out. go_router, gen-l10n, `ThemeExtension` and the bundled fonts (ADR 0001) arrive with the F4 steps that need them ([ARCHITECTURE §12](ARCHITECTURE.md#12-flutter-app-f4-in-progress)) |
| 2026-12-05 | Themes of the Flutter app: Noorda light and dark from the Lite app, plus Automatic, which follows the system; Fiord stays in the Lite app only (author's decision). Archivo and IBM Plex Mono are bundled with the app (SIL OFL, about 0.9 MB) |
| 2026-12-05 | IT/EN in the Flutter app with gen-l10n: ARB files ported from `js/i18n.js` plus the app's own texts. Language from `?lang=`, then the system, falling back to English, as in the Lite app; the saved choice comes with settings. The generated classes are not committed |
| 2026-12-05 | Time travel in the Flutter app picks a date, not the Lite app's day type, because the official timetable is by date (author's decision). Shortcuts: Today, Tomorrow, Next Saturday, Next Sunday or holiday, plus a calendar. Dates the feed does not cover get estimated times with the notice |
| 2026-12-08 | Accessibility of the Flutter app after an Impeccable audit ([F4 accessibility audit](reviews/F4-accessibility-audit.md)). The Flutter app's interface copy uses no ellipses, middle dots or dashes as separators (author's request). Without WebGL a message replaces the map |
| 2026-12-08 | Adversarial review of F4 by Gemini through Antigravity, at the author's request ([report and dispositions](reviews/F4-gemini-adversarial-review.md)): 18 of 20 findings fixed, with tests except #10 (checked by hand in Chrome) and three small parts of #19, 2 deferred (open points below; #11 done on 2026-12-09, with the rest of #7); 3 claims and both unverified items were false. It does not replace the independent review that closes F4 unless the author decides so |
| 2026-12-08 | The switch that makes the clock follow the current time is labelled "Current time" / "Ora attuale". The Lite app's "Real time" / "Tempo reale" sat under "Simulated positions, not live" and read as live data, against PRODUCT principle 1 ([F4 review](reviews/F4-flutter-app-review.md) M2, author's decision). The Lite app keeps its label, which it shows only with `?simulation` |
| 2026-12-09 | The Lite app's interface sounds (`settings.sound`) are not ported to the Flutter app. Android and iOS apps seldom play sounds of their own, and PRODUCT principle 5 asks for each OS's conventions (author's decision). The ARB message `settingsSound` stays unused, as the other Lite messages of features not ported |
| 2026-12-09 | The Lite app's network statistics are ported to the end of the Flutter app's lines list (author's decision, [F4 review](reviews/F4-flutter-app-review.md) L4): vehicles running, scheduled trips, stations and stops, for the whole network whatever the filters. The Lite app shows the metro's figures in its metro view and one line's in its surface view; the Flutter app has one list, and its "All" filter would fit neither "Stations" nor "Stops" |
| 2026-12-09 | Offline start, as proposed (author's decision, F4 Gemini review #11): on Android and iOS the app builds the day from the saved GTFS copy at once and looks for a newer build meanwhile; when one arrives the day is built again from it. When OpenFreeMap's style has not loaded 10 s after the map was created, the map uses a plain style bundled with the app (F4 Gemini review #7). A failed download is tried again each time the app comes back to the foreground, until one brings a newer build or finds the one in use (author's decision, asked separately) |
| 2026-12-23 | F3 merged into `main` (PR #3). The author tried the F4 app on the OnePlus Nord 4 (CI build of `a7ccdf9`) and reports that everything works. Not covered: the start in airplane mode and the diagnostics figures |
| 2026-12-23 | iOS gets Apple's controls (switch, checkmark choices, date wheels, spinner), PRODUCT.md principle 5; Android and the web keep Material's, also in browsers on Apple devices. The time slider stays Material on iOS: Flutter's Cupertino slider does not let screen readers say the time. Checked on Flutter's test engine only, iOS is not built yet |
| 2026-12-23 | On the lines page the search, the filters and the notice scroll away with the list, so that large text on a small phone leaves it room. The other vehicles keep fading when a line is shown |
| 2026-12-23 | The app's icon: an M drawn as a route, a station at each end and a vehicle on its way, on near black (author's choice among four proposals). It replaces the Lite app's MI mark, which stays on the Lite app. Source `app/tool/icon.svg`, every size from `app/tool/make_icons.sh` |
| 2026-12-23 | Real paths before F5, at the author's request: vehicles and lines follow streets and tunnels, from the feed's shapes or from a copy in the app where the feed's are unusable, as all the surface shapes of release 426 are ([ADR 0007](adr/0007-paths-between-stops.md)). Every dataset file now carries `built_at`, and the app refuses files of two builds (F4 Gemini review #12) |
| 2026-12-06 | The Flutter app's real-time switch is always visible, and `?simulation` opens the app with real time off, so the Lite app's links keep working. go_router 18.1.4 adopted as planned in ADR 0001, with routes in the hash on the web (`#/settings`) so GitHub Pages needs no rewrite (author's decisions) |
| 2026-10-12 | Dart core in `packages/transit_core`: JS parity on recorded output, GTFS/synthetic composition per line and day, indexed engine, Milan time without a tz database; F2 spike archived in `docs/benchmarks/` |
| 2026-10-10 | Development on Fedora Linux without a Mac: iOS built in CI only. F2 compiled by GitHub Actions and tested on the author's OnePlus Nord 4; Flutter installed locally before F3 ([DEV_SETUP](DEV_SETUP.md)) |

## Open points

| Raised | Point | When to revisit |
| --- | --- | --- |
| 2026-10-10 | Scheduled GTFS refresh stops after 60 days without repository activity (GitHub rule for public repos): decide on a keep-alive or a reminder | Before F5 |
| 2026-12-05 | On the web, maplibre_gl loads maplibre-gl-js 6.4.1 from unpkg without SRI, while the Lite app has pinned its CDN resources with SRI since F1. Host it with the site or pin it with SRI. The Flutter web build also loads CanvasKit from `www.gstatic.com` and any fallback fonts from `fonts.gstatic.com`, Flutter's defaults (F4 review L6): `flutter build web --no-web-resources-cdn` hosts CanvasKit with the site; the fonts would need `fontFallbackBaseUrl` pointing at a copy | Before F5 |
| 2026-12-08 | The Lite app keeps its ellipses, middle dots and arrows in the copy; the Flutter app no longer has them | If the Lite app is touched again |
| 2026-12-08 | `activeVehicles` computes the whole network every frame before the map filters it (F4 Gemini review #9): measure on the OnePlus Nord 4 with the diagnostics line at a weekday peak, then filter by mode in the core if needed | After the phone test |
| 2026-12-08 | Index build time (F3 review L3, F4 review L3): `engine_benchmark.dart` has no budget for it and it has not been measured on the OnePlus Nord 4. On the web the day is built on the main thread at start-up and at each date change (about 1.2 s for metro ×20 on the development desktop). Read "day built in N ms" in the diagnostics on the phone, in the app and in its browser, then set the budget | After the phone test |
| 2026-12-09 | The start from the saved GTFS copy, the retry on resume and the plain base map have run only in tests, with a stand-in map: whether a style that fails never fires MapLibre's load callback, and whether Android takes a raw JSON style, is unproven. On the OnePlus Nord 4, start in airplane mode once after an online run and once after clearing the app's data, then turn the network on, switch to another app and back. A style slower than 10 s leaves the plain map until a theme change or a restart | Before F4 closes: not tried in the phone test of 2026-12-23 |
| 2026-12-23 | Apple's controls have never run on iOS, nor has the app: check them, VoiceOver included, on the first iOS build | F5, with the iOS build |
| 2026-12-07 | The datasets on Pages come from `main`'s F1 builder, which does not write `all_routes` (F3's does not either, F4's does): until F4 is merged, lines missing from the feed are estimated instead of hidden (ADR 0006): listed, and drawn close up with estimated vehicles (line 94 on release 426), and the real-data check "lines without data" fails on them | When F4 is merged |
| 2026-12-23 | Suburban S lines: Trenord publishes a GTFS feed on dati.lombardia.it (dataset 3z4k-mxz9, listed by the Mobility Database). Check its validity, its licence and whether the S lines can be told apart | Start of the S lines (F6) |
| 2026-12-05 | 4 October is a national holiday from 2026 (law 151 of 8 October 2025, in force since 1 January 2026, checked on 2026-12-23; [F3 review L5](reviews/F3-dart-core-review.md)). Add it to the calendar of the estimated timetable (Dart and JS together, parity), once ATM's timetable for the day confirms the holiday service | Before 2027-10-04 (2026-10-04 was a Sunday) |

## Known constraints

- The Claude workspace used for development cannot reach pub.dev, the Flutter SDK storage or the city's open-data portal. Python and JS work is tested there; Dart/Flutter builds and the real GTFS download run on the author's PC and on GitHub Actions.
- iOS distribution needs an Apple Developer account (not planned yet).
- GTFS releases expire within weeks (the one checked on 2026-10-10 ends on 19 Oct 2026). Until F1 ships, the app keeps using the synthetic timetable, so nothing breaks; after F1 the scheduled workflow and the synthetic fallback cover late releases.
