# Milano Transit Simulator · Flutter app

The multiplatform app (web, Android, iOS) of roadmap phase F4. All timetable and position logic is in [`packages/transit_core`](../packages/transit_core/README.md); the app loads the data, runs the clock and draws the results.

| | |
| --- | --- |
| Application id (Android, iOS) | `io.github.developermatt02.milanotransit` |
| Flutter | 3.47.7 (pinned, [ADR 0005](../docs/adr/0005-map-library-maplibre-gl.md)) |
| Map | `maplibre_gl` 0.27.1 |
| State | Riverpod 3 |

## Data

- **GTFS timetable:** downloaded at start-up from the datasets published with the site, `GTFS_BASE_URL`, which defaults to GitHub Pages. On Android and iOS the last dataset that loaded is kept and used without network.
- **Synthetic timetable** (fallback, ADR 0006): `assets/data/*.json`, copied from the Lite app's `js/data/*.js` by `tool/sync_synthetic_data.dart`. Do not edit them by hand; CI fails when they are out of date.

- **Fonts:** Archivo (variable) and IBM Plex Mono, from github.com/google/fonts under the SIL Open Font License (`assets/fonts/*-OFL.txt`, also listed in the app's licences).

## Code

| Folder | |
| --- | --- |
| `lib/src/data` | asset files, GTFS download and saved copy |
| `lib/src/sim` | `buildServiceDay`: timetable, engine and metro geometry of a date (isolate on mobile) |
| `lib/src/state` | Riverpod providers |
| `lib/src/map` | `TransitMapController` and its maplibre_gl adapter, GeoJSON, `VehicleFeed` (culling, cadence) |
| `lib/src/theme` | Noorda light and dark (`TransitPalette`), contrast helpers |
| `lib/src/ui` | map screen (frame loop) and status panel |

Design notes: [ARCHITECTURE §12](../docs/ARCHITECTURE.md#12-flutter-app-f4-in-progress).

## Commands

From this folder (setup in [docs/DEV_SETUP.md](../docs/DEV_SETUP.md)):

```bash
flutter pub get
dart run tool/sync_synthetic_data.dart   # after js/data changes (--check in CI)
dart format --line-length 120 lib test tool
flutter analyze
flutter test
flutter run -d chrome                    # web; Android builds come from CI (Flutter app workflow)
```
