# Architecture decision records

Short records of the decisions that shape the project: context, options considered, decision and consequences. A record is never rewritten once accepted; a later record supersedes it.

| # | Title | Status |
| --- | --- | --- |
| [0001](0001-flutter-multiplatform-app.md) | Flutter for the multiplatform app (web, Android, iOS) | Accepted · confirmed by the F2 spike |
| [0002](0002-gtfs-primary-data-source.md) | GTFS as primary data source, synthetic timetable as fallback | Accepted |
| [0003](0003-js-lite-deprecation.md) | Keep the JavaScript app as a deprecated "lite" version | Accepted |
| [0004](0004-gtfs-dataset-format-and-refresh.md) | GTFS dataset format, per-route fallback and refresh | Accepted · refines 0002 · fallback rule refined by 0006 |
| [0005](0005-map-library-maplibre-gl.md) | Map library: maplibre_gl | Accepted |
| [0006](0006-fallback-rule-per-line-and-day.md) | Fallback rule per line and day | Accepted · refines 0004 |
| [0007](0007-paths-between-stops.md) | Paths along streets and tunnels, by pair of stops | Accepted |
