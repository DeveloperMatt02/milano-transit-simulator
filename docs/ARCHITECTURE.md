# Architecture

**Project:** Milano Transit Simulator
**Type:** static single-page web application + offline Python data pipeline

---

## Table of contents

1. [System overview](#1-system-overview)
2. [Runtime modules](#2-runtime-modules)
3. [Data flow](#3-data-flow)
4. [Application state](#4-application-state)
5. [Rendering loop](#5-rendering-loop)
6. [Map layer](#6-map-layer)
7. [Internationalisation](#7-internationalisation)
   - [Themes and responsive layout](#themes-and-responsive-layout)
8. [Data pipeline](#8-data-pipeline)
9. [Testing and CI/CD](#9-testing-and-cicd)
10. [Design decisions](#10-design-decisions)
11. [Dart core for the Flutter app](#11-dart-core-for-the-flutter-app)
12. [Flutter app (F4, in progress)](#12-flutter-app-f4-in-progress)

---

## 1. System overview

The application has two independent halves:

| Half | Runs | Technology | Output |
| --- | --- | --- | --- |
| **Data pipeline** | Offline, on demand | Python 3, standard library only | `js/data/*.js` (committed) |
| **Web app** | In the browser | Vanilla JS, Leaflet, MapLibre GL, CSS | Interactive map |

There is no server: GitHub Pages serves the static files and the browser does all the work. The datasets are plain JavaScript files that declare a global constant (`const METRO_NETWORK = {...}`), so the page also works when opened directly from disk (`file://`), where `fetch()` of local JSON would be blocked by the browser.

```mermaid
graph TD
    subgraph browser [Browser]
        HTML[index.html] --> U[utils.js]
        HTML --> I[i18n.js]
        HTML --> AU[audio.js]
        HTML --> TH[themes.js]
        HTML --> SH[sheet.js]
        TH --> MAP
        SH --> APP
        HTML --> D[(data/*.js)]
        D --> S[scheduler.js<br/>TransitScheduler]
        S --> SIM[simulation-engine.js<br/>TransitSimulation]
        SIM --> APP[app.js<br/>controller]
        MAP[map-engine.js<br/>TransitMap] --> APP
        I --> APP
        AU --> APP
        U --> S
        U --> SIM
    end
    CDN[unpkg: Leaflet 1.9.4, MapLibre GL 5, maplibre-gl-leaflet] --> MAP
    TILES[OpenFreeMap vector tiles] --> MAP
```

## 2. Runtime modules

Scripts are loaded in dependency order with classic `<script>` tags (no bundler). Each module is wrapped in an IIFE and exposes a single global (`window.TransitScheduler`, …); when loaded by Node.js the same file exports it through `module.exports`, which is how the test-suite imports it.

| File | Global | Responsibility |
| --- | --- | --- |
| `js/utils.js` | `TransitUtils` | Haversine distance, bearing, `HH:MM` parsing, service-day time conversion, Italian holiday calendar and day type, HTML escaping, safe `localStorage` wrapper |
| `js/i18n.js` | `I18N` | Italian/English dictionaries, `t(key, params)` with plural forms, `data-i18n*` attribute binding, language persistence |
| `js/audio.js` | `UiSounds` | Short synthesised UI sounds (Web Audio API), can be muted |
| `js/themes.js` | `ThemeManager` | Theme preference (auto / Noorda light / Noorda dark / Fiord), system dark-mode tracking, base map style and line colours per theme |
| `js/sheet.js` | `BottomSheet` | Draggable bottom sheet with snap points (peek, half, full) and swipe-to-close, active only on phones |
| `js/scheduler.js` | `TransitScheduler` | Converts service levels into stop-by-stop trips for the metro and surface lines; caches surface schedules |
| `js/simulation-engine.js` | `TransitSimulation` | Simulation clock (real-time or manual, speed, wrap-around), vehicle state solver, departure boards |
| `js/map-engine.js` | `TransitMap` | Leaflet map, OpenFreeMap base map through MapLibre GL (raster fallback), metro network, selected surface line, vehicle markers, selection highlight, panel-aware camera |
| `js/app.js` | – | Controller: state, rendering loop, panels, search, view switching, time controls, theme/sound/language toggles |

## 3. Data flow

```mermaid
sequenceDiagram
    participant App as app.js
    participant Sch as TransitScheduler
    participant Sim as TransitSimulation
    participant Map as TransitMap
    App->>Sch: generateMetroSchedule(dayType)
    Sch-->>App: trips[] (sorted by start time)
    App->>Sim: new TransitSimulation(network, trips)
    loop every animation frame
        App->>Sim: tick()
        App->>Sim: getActiveVehicles()
        Sim-->>App: vehicles[] (lat, lon, status, next stop…)
        App->>Map: updateVehicles(vehicles)
        opt every 250 ms
            App->>App: refreshUi() – clock, counts, lists, open panel
        end
    end
```

* **Metro:** the full-day timetable (≈3,000 trips on a weekday) is generated once at start-up and again only when the day type changes (at 03:00 in real-time mode, or when the user picks a different day in simulation mode).
* **Surface:** the timetable of a line is generated lazily when the line is selected or when a departure board needs it, and cached per `(line, day type)`. Vehicle counts for the line list use a cheaper path that only needs departure times and the route duration, so the 142-row list never builds full timetables.

## 4. Application state

`app.js` keeps a single state object:

```js
{
  view: "metro" | "surface",
  dayType: "L" | "S" | "F",          // weekday, Saturday, Sunday/holiday
  panel: null | { type: "line" | "station" | "vehicle", id },
  trackedTripId, highlightedLineId, surfaceLineId,
  surfaceFilter: "ALL" | "TRAM" | "FILOBUS" | "BUS",
  surfaceQuery, vehicles, lastUiRefresh
}
```

The simulation owns the time state (`simTime`, `isRealTime`, `isPlaying`, `speed`). User preferences (language, theme, sound) are stored in `localStorage` through a wrapper that silently degrades when storage is unavailable.

## 5. Rendering loop

A naïve implementation that rebuilds every panel on every animation frame destroys and recreates DOM nodes 60 times per second: hover states flicker and clicks get lost when the element under the pointer is replaced between `mousedown` and `mouseup`. The loop is therefore split:

| Work | Frequency | Technique |
| --- | --- | --- |
| Clock tick, vehicle positions, map markers | every frame (`requestAnimationFrame`) | markers are moved with `setLatLng`; the icon is rebuilt only when status, tracking or heading changes |
| Clock text, statistics, line counts, lists, open panel | every 250 ms | `setHtml()` writes `innerHTML` only when the markup actually changed |
| Panel skeleton | when the panel opens or the language changes | live values are patched into `[data-live]` slots |

All list interactions use **event delegation** on stable containers (`#lines-container`, `#active-vehicles-list`, `#right-panel-content`), so re-rendering a list never detaches its click handlers.

## 6. Map layer

The base map is an OpenFreeMap vector style (Positron, Dark or Fiord, depending on the theme) rendered by MapLibre GL inside Leaflet's tile pane through the `maplibre-gl-leaflet` adapter. If WebGL is missing, or the style does not load within a few seconds, the map switches to raster OpenStreetMap tiles (darkened with a CSS filter for the dark themes).

On top of it, `TransitMap` owns three Leaflet layer groups:

* `metroLayer` – polylines for every path of every line plus station markers (interchanges drawn in white);
* `surfaceLayer` – the currently selected surface line (routes and stops), cleared when another line is selected;
* `vehicleLayer` – vehicle markers keyed by trip id.

Line colours, weights and filters come from the active theme; switching theme redraws the network and rebuilds the vehicle icons. Attribution (OpenFreeMap, OpenMapTiles, OpenStreetMap, Comune di Milano) is always visible, and the bottom-right controls slide aside when the detail panel or the timeline is open. `focusOn()` accepts the area covered by the floating panels and offsets the map centre accordingly, so the selected station or vehicle is centred in the *visible* part of the map on both desktop and mobile.

## 7. Internationalisation

* Static markup declares keys with `data-i18n`, `data-i18n-placeholder`, `data-i18n-title` and `data-i18n-aria-label`.
* Dynamic markup calls `t("key", { param })`; plural entries are objects `{ one, other }`.
* The language is chosen from `?lang=`, then the saved preference, then `navigator.language`, falling back to English.
* On change, `I18N.apply()` re-translates the static markup and `app.js` re-renders the dynamic parts.
* Station and stop names are proper nouns and are never translated.

A test (`tests/js/i18n.test.js`) checks that both dictionaries have the same keys and that every key used in `index.html` and `app.js` exists.

### Themes and responsive layout

* **Themes.** Interface colours, fonts, radii and marker styles are CSS custom properties defined per `[data-theme]` in `css/style.css`. A tiny inline script in `index.html` applies the saved theme before the first paint; `ThemeManager` then keeps it in sync with the settings panel and, in *Automatic* mode, with `prefers-color-scheme`.
* **Desktop (> 1024 px).** Header, left sidebar with four tabs (lines, stations, vehicles, settings), right detail panel and, in simulation mode, a timeline between them.
* **Tablet (701–1024 px).** Same structure with narrower panels; opening a station or vehicle collapses the sidebar so the map stays visible.
* **Phone (≤ 700 px).** Compact two-row header, a bottom tab bar, and both panels become bottom sheets. The sidebar sheet snaps to half or full height; the detail sheet also has a *peek* height so the map stays visible while a departure board is open. Dragging a sheet below its lowest snap closes it. The camera offsets the map centre by the height of the open sheet.

## 8. Data pipeline

```text
scripts/
├── common.py                   # paths, HH:MM helpers, service-day conversion, JS writer
├── download_open_data.py       # CSVs from dati.comune.milano.it + stations from Overpass -> data/raw/
├── build_metro_network.py      # line topology (hand-written) + OSM coordinates -> metro-network.js
├── build_metro_frequencies.py  # tpl_metroorari.csv -> metro-frequencies.js
└── build_surface_network.py    # tpl_fermate/sequenza/orari.csv -> surface-network.js
```

Raw files are git-ignored; generated files are committed so that the site needs no build step. The surface dataset is written as compact JSON (≈0.7 MB instead of 1.3 MB). See [TECHNICAL_DESIGN.md](TECHNICAL_DESIGN.md#2-datasets) for the schemas.

## 9. Testing and CI/CD

| Suite | Runner | Covers |
| --- | --- | --- |
| `tests/js/network.test.js` | `node:test` | Dataset integrity: stations referenced by paths exist, coordinates inside Milan, branch junctions, inter-station distances, frequency ranges, surface stops |
| `tests/js/scheduler.test.js` | `node:test` | Time bands, headways, monotonic stop times, service window, branch alternation, day types, surface caching and counting |
| `tests/js/simulation.test.js` | `node:test` | After-midnight service, interpolation, clock wrap-around, departure boards |
| `tests/js/utils.test.js` | `node:test` | Geo helpers, time conversion, Easter and holidays, escaping |
| `tests/js/i18n.test.js` | `node:test` | Dictionary parity and key coverage |
| `tests/js/themes.test.js` | `node:test` | Theme resolution, OpenFreeMap styles, WCAG AA contrast of every line badge |
| `tests/python/test_pipeline.py` | `unittest` | Time normalisation, frequency aggregation, 24-hour and night routes, network builder |
| `tests/python/test_gtfs.py` | `unittest` | GTFS pipeline on a mini feed with the real feed's quirks; opt-in smoke test on the real feed |
| `packages/transit_core/test/` | `dart test` | Dart core: parity with the JS engine, GTFS fixture, schedule composition, engine indexes, clock; opt-in real-feed test |

GitHub Actions runs the JS and Python suites on every push and pull request (`.github/workflows/ci.yml`), deploys the site to GitHub Pages after the tests on every push to `main` and twice a week with fresh GTFS data (`.github/workflows/pages.yml`), and checks the Dart core — golden data up to date, analysis, tests, benchmark budgets, smoke test on the real feed (`.github/workflows/core.yml`).

## 10. Design decisions

| Decision | Rationale |
| --- | --- |
| Vector base map from OpenFreeMap | Open data, no API key or account, no usage fees; styles that match each theme |
| No framework, no bundler | The UI is small; zero build keeps the project easy to run (double-click `index.html`) and to host |
| Data as JS globals instead of JSON | Works from `file://` without a local server |
| Stateless vehicle positions | Position is a pure function of `(trip, time)`: scrubbing the timeline or running at 60× needs no incremental state and cannot drift |
| Service-day time (03:00 → 27:00) | Late-night trips stay on the same timeline as the rest of the day instead of vanishing at midnight |
| Deterministic timetable | The same input always gives the same trains, which keeps the app testable |

## 11. Dart core for the Flutter app

From roadmap phase F3 the engine also exists as a pure Dart package, [`packages/transit_core`](../packages/transit_core/README.md), which the Flutter app (F4) will use. It is a port of `utils.js`, `scheduler.js` and the engine part of `simulation-engine.js`, plus what the Lite app does not have:

```mermaid
graph LR
    G[(data/gtfs/*.json<br/>build_gtfs.py)] --> D(GtfsDataset)
    J[(js/data/*.js)] --> S(SyntheticScheduler)
    D --> C(ScheduleComposer<br/>GTFS or synthetic,<br/>line by line, day by day)
    S --> C
    C --> E(TransitEngine<br/>time buckets, per-place index)
    K(SimulationClock<br/>Milan CET/CEST) --> E
```

* **ScheduleComposer** applies ADR 0004 and ADR 0006: a line uses GTFS times on a service day when the dataset covers it, otherwise the synthetic timetable, except a line missing from a valid feed, which is not shown. `estimatedLines` feeds the per-line "estimated times" notice; `feedCoversDate` is false when the whole timetable is estimated.
* **TransitEngine** returns the same vehicles and boards as the JS engine (parity tests on recorded JS output) but visits only the trips of one 5-minute bucket per frame and only the trips serving a place per board.
* **Milan time** is computed with the EU summer-time rule, so the app needs no time-zone database on any platform.

## 12. Flutter app (F4, in progress)

[`app/`](../app/README.md) is the Flutter app for web, Android and iOS. It loads the data, runs the clock and draws what `transit_core` computes.

```mermaid
graph LR
    A[(assets/data/*.json<br/>copied from js/data)] --> B(buildServiceDay<br/>isolate on mobile)
    P[(GitHub Pages<br/>data/gtfs/*.json)] --> R(GtfsRepository<br/>download + saved copy)
    R --> B
    B --> D(ServiceDay<br/>schedule, engine, metro geometry)
    K(SimulationClock) --> L(frame loop<br/>Ticker)
    D --> L
    L --> F(VehicleFeed<br/>culling, one update in flight)
    F --> M(TransitMapController<br/>maplibre_gl)
    L --> S(status panel, ~4 Hz)
```

* **Data.** The synthetic timetable ships with the app: `tool/sync_synthetic_data.dart` copies `js/data/*.js` as JSON assets, and CI fails when the copies are stale. The GTFS datasets are downloaded from the site at start-up. On Android and iOS the last dataset that built a day is saved in the support directory (once per build and run, one write at a time). The app starts from that copy at once and looks for a newer build meanwhile: when one arrives, the day is built again from it, and the map keeps the old day until the new one is ready; when the download fails, finds the same build or brings one that cannot be used, the copy stays (`GtfsRepository.loads`, F4 Gemini review #11, F4 review L1). Without a saved copy, which is always the case on the web, the app waits for the download, up to 20 s, and then uses the estimated timetable. A failed download is tried again each time the app comes back to the foreground (`AppLifecycleListener.onResume`; on the web also when its window is focused again), until one brings a newer build or finds the one in use; a resume during a download adds no attempt (the author's decision). The new copy is written next to the old one and swapped in by two renames; a write cut between them is undone at the next read or write, which puts the previous copy back (F4 review L2). `meta.json` is read before and after the other three files, so one load never mixes two builds; on the web, where the browser's HTTP cache applies (Pages sends `max-age=600`), `meta.json` is asked with a query that is new each time and the data files with one naming their build. Pages' CDN ignores the query, so a deploy reaching its caches unevenly could still mix builds for a moment (F4 Gemini review, #12). Without any dataset every line uses the estimated timetable, with the app-wide notice of ADR 0006.
* **Service day.** `buildServiceDay` parses the files, composes the day line by line (ADR 0006; a dataset that does not parse or cannot be composed is replaced by the saved copy when it was just downloaded, otherwise by estimated times, with its error in the diagnostics, and is not saved), builds the engine indexes and the metro geometry, using the coordinates the engine uses so vehicles stay on the drawn lines. On Android and iOS it runs in a background isolate, which addresses part of F3 review L3; the result returns without a copy. The web has no isolates, so there it runs on the main thread. The index build has no budget in the benchmark and has not been measured on the phone yet (F4 review L3, open point in the ROADMAP). It runs at start-up, when the service date changes, and when a newer dataset arrives after the start from the saved copy.
* **State (Riverpod 3).** Providers hold the files, the GTFS load, the clock, the service date (a `CivilDate`, so time travel can change the date: F3 review L7) and one service day per date. Vehicle positions are not provider state: a `Ticker` advances the clock every frame and pushes the positions straight to the map. The widgets that show the time rebuild about four times a second, like the Lite app's 250 ms UI refresh.
* **Map.** The app sees the map through `TransitMapController` (`showNetwork`, `setVehicles`, `showLine`, `focus`, `fitBounds`, `markPlace`). The maplibre_gl 0.27 adapter is the only file that imports the library, and widget tests use a fake. On the web (and on iOS) the map is a platform view under Flutter's drawing, so clicks, drags and the wheel over a panel would reach it too: a date picker's OK opened the station underneath, and dragging the time slider panned the map. The status panel, the shown line's chip, the time travel bar and the details sit on a `PointerInterceptor` (pointer_interceptor 0.10.1+3, Flutter's own package), and so does the whole map while a dialog, a menu or another page is above it. `VehicleFeed` applies ADR 0005 in plain Dart:
  - viewport culling with a 20 % margin, only above 500 vehicles: the map reports the visible area when the camera stops and about four times a second while it moves, so below that every vehicle is pushed and none goes missing during a drag;
  - at most 500 points, thinned evenly;
  - every surface vehicle when the visible area is at most 20 km² (`nearbyMaxKm2`, the author's choice of 2026-12-08). Close up, every vehicle is culled to that area plus the margin, the tracked one excepted: the metro and the line shown first, the other surface vehicles in the points left. On the real feed (release 426) the busiest 20 km² view at the weekday peak, 08:10 with 1,222 vehicles running, holds 434 vehicles with the margin, metro included; 25 km² already reaches 505, and the whole city's metro (145 trains) plus the area's surface vehicles would reach 510. 20 km² is about zoom 12.9 on a phone (a view of about 3 × 6.6 km) and 14.1 on a 1920×1080 screen. Farther out the map shows the metro and the line shown, as the Lite app's two views did;
  - with a line shown, the vehicles of the other lines fade (opacity 0.35), as the metro lines do;
  - one update in flight;
  - every frame while updates fit the frame budget, 10 Hz otherwise.
* **Themes.** Noorda light and dark (`lib/src/theme/noorda.dart`) carry the Lite app's colours in a `ThemeExtension`, `TransitPalette`:
  - the OpenFreeMap style (Positron, Dark);
  - metro colours by line and surface colours by mode;
  - station, interchange and vehicle rings;
  - panel, text, clock and notice colours.

  The map and the vehicles take their colours from the palette, not from the data. A theme change pushes the network again in the new colours and recreates the map, keeping the camera where it was, because the base style changes.

  When OpenFreeMap's style has not loaded 10 s after the map was created (no network, or OpenFreeMap down), the map is created again with a plain style built from the palette, a background only: the app's layers are lines and circles, so they need no glyphs, sprite or tiles (`lib/src/map/map_style.dart`, F4 Gemini review #7). MapLibre may serve the style from its own cache without network, so the app waits for the load instead of probing the network. A theme change tries OpenFreeMap again. `--dart-define=MAP_STYLE_BASE_URL=` points the styles elsewhere, for instance at an address that does not answer. Automatic is `ThemeMode.system`; the choice and its persistence arrive with the settings step. Contrast checks are ported from the Lite app's `themes.test.js`: badge text, panel text, clock and notices all meet WCAG AA.
* **Languages (gen-l10n).** `lib/l10n/app_en.arb` and `app_it.arb` were ported from the Lite app's `js/i18n.js` (115 messages, with the ADR 0006 notices word for word) and are now the source of the app's texts. The generated classes are not committed: `flutter pub get` writes them. The language comes from `?lang=` on the web, then the system language, falling back to English, as in the Lite app. The saved choice arrives with the settings step. Dates use `intl` (`mer 9 dic 2026`). A test keeps the two files in step: same messages, same placeholders, plural forms complete.
* **Details and departure boards.** A tap on the map is matched to the vehicles and metro stations drawn within 48 dp of the finger (Material's minimum target; Android reports and queries in physical pixels, the web and iOS in logical ones). The closest is picked with the engine's coordinates; a vehicle wins over a station at the same place. The selection is provider state (`selectionProvider`).
  - From 840 dp of width the details open in a 380 dp side panel, as on the Lite app's desktop, and the status panel and the time travel bar keep to its left; below it, in a bottom sheet (half height, up to nearly full; dragging it down closes it; its end stays above the system bar). Other details open at their top. Back closes them before leaving the app.
  - The board shows the next 16 departures at the clock's pace, as the Lite app does: wait (`In banchina`, `In arrivo`, `N min`) and arrival. Times of estimated lines carry `~` (ADR 0006), and a line past its coverage gets the per-line notice.
* **Vehicle tracking.** The details of a vehicle follow the Lite app:
  - destination, segment speed and arrival at the terminus;
  - progress towards the next stop, or the stop where it waits;
  - the next 8 stops, with `~` on estimated times.

  The vehicle is drawn larger, with a ring, and `VehicleFeed` always pushes it, culled or thinned or not. The camera zooms to 14 on it (closer on a large screen, so that the view stays within 20 km² and the other surface vehicles stay drawn; never farther than it already is), then recentres whenever it leaves the area the panels leave free where the camera last came to rest, never while the user drags (`camera_math.dart`: MapLibre's 512-pixel tiles, covered edges computed when needed). The details close when its trip ends, with or without a map. A vehicle of a line with estimated times shows the ADR 0006 line notice.
* **Time travel.** The status panel has the "Current time" switch ("Ora attuale"; the Lite app's "Real time", renamed because under "not live" it read as live data: F4 review M2). Off, a bar offers the Lite app's controls:
  - play and pause;
  - speeds from 1× to 60×;
  - a slider over the service day (03:00 → 03:00, 30 s steps, the last at 02:59:30);
  - the scenarios, with icons instead of the Lite app's emoji, which would download a colour emoji font on the web.

  The day is a date, by the author's decision, because the official timetable is by date: Today, Tomorrow, Next Saturday, Next Sunday or holiday, or a calendar (a week back, 60 days ahead, widened to the date shown when the clock carried it past either end). Dates outside the feed get the estimated timetable and its notice. `SimControlsNotifier` drives `SimulationClock` and `serviceDateProvider`, which addresses F3 review L7; back to real time restores Milan's time and today's service date. In manual mode a tick takes at most 1 s of wall time, so the simulation pauses while the map is under another page or the app is in the background.
* **Search.** The search button in the status panel looks up every station and stop with a trip on the service date: metro stations and, from the GTFS feed, surface stops (`placeLines`, computed with the day).
  - Matching ignores case, accents and punctuation; every word of the query must start a word of the name. Metro stations come first, then names that start with the query.
  - A result opens its departure board; the board works for any place, with badges of the lines that serve it. The camera moves there (zoom 15, in the area the details leave free), also when the same place is picked again after the map moved, and a ring marks the place, because the map draws surface stops only for the line shown.
* **Settings.** The settings button in the status panel opens a page.
  - Visual style (Automatic, Noorda light, Noorda dark) and language (device, Italiano, English), as in the Lite app. The choices are saved under the Lite app's keys and values (`mts.theme`, `mts.lang`) through the small `Preferences` interface: with `shared_preferences` on Android and iOS, and on the web as plain `localStorage` strings, as the Lite app writes them. shared_preferences_web would store JSON (`"it"`), which the Lite app does not read, and from F5 both apps share an origin (F4 review M1). Tests replace the store with an in-memory one; a browser test, run by CI in Chrome, checks the web store against `localStorage`.
  - They are read before the first frame, so the saved theme shows at once; `?lang=` still wins over the saved language.
  - An "About" section carries the brand commitments of PRODUCT.md: simulated positions, not live; independent project, not affiliated with ATM S.p.A.; the GTFS release and the attribution from the dataset's `meta.json`; the source of the estimated times; the base map attribution; the source code; the licences page, bundled fonts included.
  - The Lite app's interface sounds are not ported, by the author's decision: Android and iOS apps seldom play sounds of their own (PRODUCT principle 5, ROADMAP 2026-12-09).
* **Lines.** The lines button in the status panel opens the lines list at `/lines`, the Lite app's lines tab in one list:
  - metro first, then the other lines with numbers by value (`2` before `15`) and the rest in natural order (`N3` before `N25`);
  - filters by kind (all, metro, tram, trolleybus, bus) and a search on the line number, which scroll away with the list;
  - for each line its kind, the vehicles running at the time the map shows, and in service or not running;
  - "estimated times" on a line past its coverage under a valid feed, and the app-wide notice when the feed is not valid (ADR 0006);
  - at the end, the Lite app's network statistics, for the whole network whatever the filters: vehicles running at the time the map shows, trips scheduled on the service date, metro stations, and surface stops with a trip that day (F4 review L4).

  `ServiceDay.lines` comes from the day's sources: lines missing from a valid feed are hidden, and a line the feed lists with no timetable on the date is listed as such. Choosing a line draws it on the map, fits the camera to it and opens its details:
  - vehicles running and current frequency, termini;
  - the vehicles running, each opening and following its vehicle (the Lite app's vehicles tab, and the way to a vehicle for keyboards and screen readers, which cannot use the map);
  - the stops of its main direction (each opens its board);
  - the ADR 0006 notice when it is estimated.

  `LineRoutes` in `transit_core` reads all of this from the day's trips, because a GTFS line has no paths or service levels:
  - the distinct stop sequences, split into two directions by their ends;
  - the major ones, with at least 15 % of their direction's trips, which leaves out short turns and depot runs. Real release 426 has 12 for M1 and 17 for M2;
  - the stops of the main direction, its branches included;
  - the frequency, from the passes at a stop halfway along the busiest sequence: trips in the same direction only, all branches counted, only the stretch of service the time is in, and none outside service or in a gap of more than two hours.

  The line is drawn along its streets or tunnels. The metro network fades, and the line's stops can be tapped like metro stations.

  The line shown on the map (`shownLineProvider`) is kept apart from the details: a stop's board can be open while the line stays. A chip under the status panel reopens the line's details or hides it, and so does back once the details are closed. The map always shows the metro's vehicles, those of the line shown, and the tracked one even after its line is hidden; the other surface vehicles when the view is close (Map, above).

  The line survives a theme change and a new date; a date whose feed hides it clears it.
* **Routes (go_router 18.1.4, ADR 0001).** The map is at `/`, the lines list at `/lines` and the settings at `/settings`. On the web the routes live in the hash (`#/settings`, Flutter's default URL strategy), so GitHub Pages needs no rewrite and the page's own query is never touched by navigation. That query keeps the Lite app's links working: `?lang=it|en`, and `?simulation` (or `#simulation`), which opens the app with real time off. Unknown locations redirect to the map. The "Current time" switch is always visible, by the author's decision, where the Lite app shows its "Real time" switch only with `?simulation`.
* **Diagnostics.** Tapping the status panel shows the build time of the day and the map update figures, for measuring on a phone.
* **Notices (ADR 0006).** The status panel shows the official timetable with its release, the app-wide notice when the feed is not valid, and the names of the lines on the map with estimated times under a valid feed: the metro's, the line shown, those of the surface vehicles drawn because the view is close, and the tracked vehicle's. Lines missing from a valid feed are neither listed, nor drawn, nor animated.
* **Paths ([ADR 0007](adr/0007-paths-between-stops.md)).** `StopPaths` gives the way from one stop to the next: the dataset's first, then the copy in `assets/data/stop_paths.json`, otherwise a straight line. `TransitEngine` moves vehicles along it, `routePoints` draws the lines with it, and `ServiceDay.positionsOf` puts stations on their lines (two dots at Loreto), for the map, the ring of the selected place and the taps.
* **Apple's controls on iOS.** `app/lib/src/ui/adaptive.dart` picks them in the iOS app only: the switch, checkmarks for a choice, wheels in a sheet for the date, the spinner. Flutter's `.adaptive` constructors would also change the web app in browsers on Apple devices. The time slider stays Material: `CupertinoSlider` has no text for screen readers other than a percentage.
* **Accessibility.** The audit and its findings are in [docs/reviews/F4-accessibility-audit.md](reviews/F4-accessibility-audit.md); `app/test/accessibility_test.dart` keeps them.
  - The status panel and the time travel bar never overlap. On a phone they stand in one column: the panel up to half the height, the bar below, each scrolling when large text makes it taller. On a phone held sideways (at least 720 × less than 560 dp) they stand side by side. The camera measures the panels instead of assuming their size.
  - Text scales with the system up to 200%: the clock and over-wide chips shrink to fit rather than break or fade; board rows and the line chip wrap.
  - Screen readers: estimated times are spoken as "about 4 min" (`spokenEstimate`), not "tilde"; the map has a label naming where else lines, stops and vehicles are; decorative copies (the slider's "03:00", line badges beside "Line 90") are left out; the status panel's diagnostics tap is not offered. Flutter sets the web page's `lang` from the app's language.
  - Keyboard: the details take the focus when they open, and Escape closes them; icon buttons and chips get a 2 px ring in the focus blue (`chipFocusRing`), the rest a stronger focus tint, as the Lite app's `:focus-visible` outline.
  - Reduced motion (Remove animations, Reduce Motion, `prefers-reduced-motion`): the camera jumps instead of flying.
  - Without WebGL (web only, checked once at start, the probe's context given back) a message replaces the map; Flutter falls back to drawing on the CPU, and lines, boards and search keep working.
  - Interface copy: no ellipses, middle dots or dashes as separators (author's request, 2026-12-08). Space, commas or layout instead.
  - Tests check Flutter's tap-target (48 dp, 44 pt), label and text-contrast guidelines on the map, details, lines and settings, in both themes and languages, at three window sizes (phone upright and sideways, desktop) and text up to 200%, and the date picker's labels and contrast (its 43 dp day cells are Material's). The search page and the no-WebGL screen are outside that loop. Contrast is measured with the test font, whose solid glyphs give the colours the app sets; text on the accent in Material widgets is checked in the theme test.
* **So far:** metro lines, stations and vehicles; Noorda light and dark; Italian and English; station details with the departure board; vehicle tracking; time travel; search, surface stops included; settings and about; the lines list with line details, and the line shown on the map with its stops and vehicles; every surface vehicle close up; accessibility. The diagnostics line stays in English.
