# ADR 0006 · Fallback rule per line and day

**Status:** Accepted (2026-12-05, author's decision after the [F3 review](../reviews/F3-dart-core-review.md)). Refines point 1 of [ADR 0004](0004-gtfs-dataset-format-and-refresh.md) and closes its open point.

## Context

ADR 0004 took GTFS times for a route on a date when the date was in the dataset window and not after the route's `coverage_end`, otherwise the synthetic timetable "for now". The F3 review found four cases that rule handled badly:

- **Before a new release starts.** The window also holds the service day before the build day, shown between 00:00 and 03:00. When a release starts on the build day, that day has no trips: every line showed no service.
- **Routes with sparse service.** On release 423 the cemetery shuttles (171, 172, 174, 175, 176) and the holiday-only 903 have their first run 1–6 days after the release starts.
- **Lines that no longer exist.** 94 and 162 are in the 2024-25 open data behind the synthetic timetable but not in the feed. They were shown with estimated times.
- **Lines past their coverage.** The datasets listed only routes with trips in the window: on 2026-10-10, 67 of 166, because the trams had already ended. Those trams could not be told apart from lines missing from the feed.

## Options

| | Estimate what GTFS does not cover (A) | Hide what GTFS does not cover |
| --- | --- | --- |
| Feed expired or missing | estimated, notice | nothing on the map |
| Route past its `coverage_end` (trams: ~2 weeks per release) | estimated, notice on the line | line missing for weeks |
| Route not in a valid feed | **hidden** | hidden |

## Decision

Option A:

1. **Feed valid on the date** means the date is inside the window and between the first and the last date of the whole feed: the earliest `coverage_start` and the latest `coverage_end`.
2. **GTFS times** for a route when the feed lists it, the date is inside the window, on or after the **first date of the feed** and not after the route's `coverage_end`. No trips that day means no service.
   - A route with sparse service has "no service" before its first run, not estimates.
   - The per-route `coverage_start` is kept as information.
3. **Estimated times** (synthetic timetable) with a notice:
   - when the feed is not valid on the date (expired, date outside the window, dataset missing): every line, one notice for the whole app;
   - for a route of a valid feed past its `coverage_end`: a notice on that line.
4. **Not shown** when the feed is valid on the date and the line is not in it.
   - This needs datasets that list every route of the feed with its coverage, including routes without trips in the window (`all_routes: true` in `network.json`).
   - Older datasets keep the ADR 0004 behaviour: estimates for missing lines.
5. **Partial nights are accepted.** After a route's last covered day, night trips that the feed dates to the next day (before 03:00) are missing, and the synthetic trips are not added. This affects one night per release, for night lines only. With refreshes twice a week the end of the window is never reached.
6. **Notice wording.** The vintage comes from the open data (F0 finding M3):

   | Where | Italian | English |
   | --- | --- | --- |
   | Line (sheet, departure board) | Orari stimati: l'orario ufficiale ATM non copre questa linea oggi. Passaggi calcolati dalle frequenze dell'orario invernale 2024-25. | Estimated times: ATM's official timetable does not cover this line today. Departures are computed from the winter 2024-25 service levels. |
   | App (no valid feed) | Orari ufficiali non disponibili: tutte le linee mostrano orari stimati (frequenze dell'orario invernale 2024-25). | Official timetable not available: every line shows estimated times (winter 2024-25 service levels). |
   | Times on boards | `~4 min`, `~14:32` | same |

## Consequences

- `build_gtfs.py` writes every route of the feed (166 instead of 67 on 2026-10-10, still 0.21 MB gzip) and `all_routes: true`. Format v1 is unchanged for older readers.
- In the Dart core, `GtfsDataset.isValidOn`, `feedStart`, `feedEnd` and `listsAllRoutes` implement points 1–4. `DailySchedule.feedCoversDate` tells the UI which notice to show, and `estimatedLines` lists the lines with a per-line notice.
- A line can still have **no data** when it is past its coverage and has no synthetic timetable. On 2026-10-10 that was 96, 161, 169 and the neighbourhood buses (BdQ), which are newer than the 2024-25 open data. The UI shows them as "no timetable available today".
- The vintage in the notice must change if the open data behind the synthetic timetable is refreshed.
