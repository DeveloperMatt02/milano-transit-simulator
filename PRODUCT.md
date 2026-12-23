# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

- **Primary: people curious about Milan's public transport.** Residents, visitors, transit enthusiasts, and people looking at the project as a portfolio piece. They want to see the network move and explore it: a line, a station, a vehicle, the whole city at a given hour.
- **Secondary: commuters** checking the next departures from their stop. Departure boards must be correct and quick to reach, but they are not the centre of the app.

## Product Purpose

Milano Transit Simulator shows Milan's public transport network moving on a map: metro M1–M5, trams, trolleybuses and buses. Each vehicle is drawn where the timetable puts it, now or at a chosen time.

ATM publishes no real-time vehicle positions as open data, so the positions come from timetables:
- the planned GTFS timetable of the Comune di Milano;
- where that feed does not cover a line on a date, an estimated timetable computed from the open-data service levels (winter 2024–25).

Success means:
- the network is readable and alive at a glance;
- any line, stop or vehicle can be explored in a couple of taps;
- the user always knows whether times are official or estimated.

## Positioning

The whole network moving in one place, from the city's official planned timetable, with time travel to any hour and date at up to 60× speed.

It is not a journey planner and not live tracking, because no real-time data exists. It is an independent, open-source project with no backend and no API key.

## Operating Context

- **Use:** phones first (one hand, on the go), then tablets and desktop browsers. The author's test phone is a OnePlus Nord 4 (Android).
- **Distribution:**
  - Flutter app on the web (GitHub Pages, at `/`);
  - Android (APK/AAB signed in CI);
  - iOS (built in CI without a Mac; store distribution not planned yet).
- **Lite:** the JavaScript version stays as a deprecated "Lite" app at `/lite/`.
- **Data:** CI rebuilds the GTFS datasets twice a week. A release covers 4–5 weeks, and its coverage ends earlier for some lines (trams) than for others. The fallback rule and the wording of the "estimated times" notices are in [ADR 0006](docs/adr/0006-fallback-rule-per-line-and-day.md).

## Capabilities and Constraints

- **Feature parity with the Lite app (roadmap F4):**
  - map with lines and animated vehicles;
  - themes and IT/EN;
  - bottom sheets, departure boards, vehicle tracking, time travel (pause, up to 60×, a date with shortcuts instead of the Lite app's day type, preset scenarios);
  - search, settings, accessibility.
- **Beyond the Lite app:** lines and vehicles along streets and tunnels (ADR 0007).
- **Later (F6):** frequency heat-map, journey planner between two stops, suburban S lines if a usable feed exists, M5 Monza extension.
- **Technical constraints:**
  - Flutter 3.47.7 and `maplibre_gl` 0.27, with viewport culling for the whole network ([ADR 0005](docs/adr/0005-map-library-maplibre-gl.md));
  - all timetable and position logic lives in `packages/transit_core`, and the UI only shows its results;
  - positions are simulated from timetables and must never be presented as live.
- **Terminology:**

  | English | Italian | Meaning |
  | --- | --- | --- |
  | line | linea | |
  | stop | fermata | |
  | station | stazione | metro |
  | departure board | tabellone | |
  | estimated times | orari stimati | |
  | service day | giornata di servizio | 03:00 → 27:00 |

- **Visual styles (decided in F4):** Noorda light and dark from the Lite app, plus Automatic, which follows the system. Fiord stays in the Lite app only. Archivo and IBM Plex Mono are bundled (SIL OFL).

## Brand Commitments

- **Name:** Milano Transit Simulator.
- **Disclaimer, always reachable:** positions are simulated, not live; this is an independent project, not affiliated with ATM S.p.A.
- **Attribution:**
  - Comune di Milano open data and GTFS feed (CC BY 4.0, text in the dataset `meta.json`);
  - OpenStreetMap / OpenFreeMap for the base map.
- **Languages:** bilingual, Italian and English, switchable at runtime.
- **Line badges:** they use the lines' colours and must pass WCAG AA contrast.

## Evidence on Hand

- **Lite app:** the live demo (https://developermatt02.github.io/milano-transit-simulator/) and `docs/images/demo.gif`.
- **Performance:** with `maplibre_gl`, 300 vehicles at 60 fps on the OnePlus Nord 4 ([F2 benchmark](docs/benchmarks/f2-map-spike/README.md)).
- **Data:** real GTFS releases (e.g. release 423: 166 routes, ~122,000 trips in a 15-day window) and the open-data service levels.
- **Not on hand:** no user numbers, testimonials, reviews or usage metrics. Future work must not invent them.

## Product Principles

1. **Honest about the data.** Official and estimated times are always distinguishable, and nothing suggests live tracking.
2. **The map is the product.** The moving network is the first thing seen; panels and sheets serve exploration.
3. **One source of timetable truth.** The core computes; the UI shows.
4. **Smooth on a mid-range phone.** The whole network runs at 60 fps with culling, and heavy work stays off the UI thread.
5. **Same features on every platform.** The design follows each OS's conventions.

## Accessibility & Inclusion

The Lite app already meets these needs, and they carry over:
- WCAG AA contrast for text and line badges (unit-tested);
- keyboard navigation and visible focus on the web;
- reduced motion;
- touch targets of at least 44 pt / 48 dp;
- screen-reader labels;
- Italian and English.
