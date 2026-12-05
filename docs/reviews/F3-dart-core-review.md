# F3 · Dart core review

**Scope:** branch `f3-dart-core` against `main` (`origin/main...HEAD`): commit `6a02763` (the Dart core, parity tooling, real-feed smoke test, F2 spike archived) and the review fixes that follow it.
**Date:** 2026-12-05
**Method:** full read of `packages/transit_core` (library, tests, benchmark, tools), the `core.yml` workflow, the `build_gtfs.py` changes and the docs touched by F3; every suite run locally (Flutter 3.47.7 / Dart 3.13.5, Node 22, Python 3.15) and in CI; the real feed checked locally (release 423, window from 2026-10-09) and in CI (current release, window from 2026-12-04); the new board, mask and polyline tests checked by mutation (they fail when the fix they cover is removed, on the VM or compiled to JavaScript); the clock, line-id, `coverage_start` and headway tests were not mutation-checked.

**Independence.** An earlier session started fixing review findings and stopped before testing or committing them. This review covers those fixes and the rest of F3 from scratch; the same session that wrote this document completed and tested those fixes. The commits are small and listed per finding below, so they can be read on their own.

---

## 1. Health check

| Check | Result |
| --- | --- |
| `dart analyze --fatal-warnings` | no issues |
| `dart test` | 136 pass, 4 skipped (real-feed tests, need `GTFS_DIR`) |
| `dart test -p node test/js_numbers_test.dart` (new, also in CI) | 2 / 2 pass |
| `dart run benchmark/engine_benchmark.dart --check` | budgets met. Metro ×20 (59,160 trips): `activeVehicles` p95 0.87 ms (budget 6), `departures` p95 0.83 ms (budget 2). **`6a02763` failed this check in CI** (departures p95 2.61 ms) and locally (7.69 ms) |
| `make_golden.js --check`, `make_fixtures.py --check` | up to date |
| `npm test` | 45 / 45 pass |
| `python -m unittest discover -s tests/python` | 47 pass, 1 skipped (real feed); with `GTFS_REAL=1`, `test_gtfs` 35 / 35 |
| Real feed, local | release 423, `--start 2026-10-10`: 67 routes, 40,491 trips, 0.21 MB gzip; `real_gtfs_test` 4 / 4; benchmark on that day: 20,519 trips, 83 lines estimated, index build 116 ms |
| Real feed, CI | current release, window from 2026-12-04: 169 routes, 133,790 trips, 0.47 MB gzip; `real_gtfs_test` 4 / 4; 4 lines estimated on 2026-12-05 |
| `dart format --line-length 120` | 14 files would change (the CI step only reports it), see L4 |

## 2. Against the roadmap

F3 asks for the time model, calendar, synthetic scheduler, GTFS model, simulation with time-bucket and stop indexes, parity tests against the JS engine on shared fixtures and an engine time budget asserted in CI. All of these are in place. The parity approach holds: the JS engine writes golden data (trip hashes, positions, boards, Easter, day types, DST conversions), and the Dart side reproduces JS details that matter for identical output (`jsKeyOrder`, stable sorts, `jsRound`, floating-point grouping). Milan time without a tz database is correct around both DST changes (checked against the JS app in the golden data).

The time budget was the gap: it was asserted, but the branch head did not meet it.

## 3. Findings

Severity as in F0: **High** blocks the phase · **Medium** fix in the phase that touches the code · **Low** hygiene. Status: *fixed* (commit), *open* (needs a decision) or *F4* (deferred to the phase that uses it).

### H1 · Departure boards over the CI budget — fixed (`07dffa4`)

`departures()` visited every trip serving the place, so it grew with the number of trips of the day: p95 2.61 ms in CI and 7.69 ms locally against the 2 ms budget, so the *Dart core* workflow was red on `6a02763`. Visits are now stored per place in parallel `Int32List`s sorted by departure time; a binary search finds the first one still to come and the scan stops after `horizon + longest dwell`. Time-bucket candidates are merged instead of copied into a set and sorted; `countActive` filters by line before computing positions. New tests compare boards with the JS algorithm over the synthetic metro and four surface lines (dwells, early morning, small horizons), a dwell that straddles the horizon and a horizon close to 24 h.

### H2 · Shapes and service masks decoded wrongly on the web — fixed (`95d90d0`)

Compiled to JavaScript, Dart's `<<`, `>>`, `&` and `~` work on 32 bits (`~` gives an unsigned result). Confirmed by running the old code with `dart test -p node`:
- `decodePolyline` returned wrong points for every negative delta, i.e. almost every shape (any segment heading south or west);
- `(mask >> day) & 1` read the wrong day for window days ≥ 32. With today's 15-day window this was latent.

Both now use multiplication and division, exact up to 2^53. The window is capped at 52 days in the build, the CLI and the reader (L2). `test/js_numbers_test.dart` has no `dart:io`, and CI runs it compiled to JavaScript.

### M1 · Clock: new service day missed after a suspension; invalid speeds accepted — fixed (`bf5dab8`)

In real-time mode `tick()` reported a new day only when the time dropped by more than an hour (27:00 → 03:00). An app paused in the evening and resumed the next evening kept yesterday's timetable. `tick()` now compares the service date. `setSpeed` rejected nothing: `NaN` or `∞` would poison `simTime`. It now throws on zero, negative and non-finite values.

### M2 · Night lines under two ids — fixed (`8ec6cc8`)

The open-data CSVs behind `js/data/surface-network.js` number night lines with AMAT's internal ids (`115`, `124`–`127`, `151`–`154`), the GTFS feed with the public names (`N15`, `N24`–`N27`, `NM1`–`NM4`). The composer listed both, and after its GTFS coverage `N25` had no data instead of the synthetic estimate. `canonicalLineId` maps them, checked against the termini in the feed's `routes.txt`, and synthetic trips carry the public id. In the same commit, `composer.places()` adds GTFS places first, so a stop in both sources gets the coordinates of the current feed. Residual risk: the map is fixed, and checked for collisions on release 423 only; if a future feed gives a day line one of the AMAT numbers (124–127, 151–154), `compose(lines: [...])` would redirect it to the night line. The real-feed test could assert that no route name is an alias key.

### M3 · No service at all before a fresh feed starts — fixed (`95d90d0`), rule still open

The window includes the service day before the build day, which the app shows between 00:00 and 03:00. When a new release starts on the build day, that day has no trips, and the old rule (`date ≤ coverage_end`) made GTFS authoritative: every line would show no service. Routes now carry `coverage_start` and are covered on `coverage_start ≤ date ≤ coverage_end`. The field is optional, so older datasets still load.

Side effect, **open**: on release 423, six routes with sparse service (cemetery shuttles 171, 172, 174, 175, 176 and the holiday-only 903) start 1–6 days after the feed. Before their first run they now fall back to estimates, where "no service" would be correct. A feed-wide lower bound (the first date of the release) would avoid this. This belongs to the open fallback-rule decision (ADR 0004).

### L1 · Non-positive headways would hang the scheduler — fixed (`bb46a53`)

`surfaceDepartures` and the metro generator advance by the headway until the last run, so a zero would loop forever on the UI thread. The generators clamp headways and today's data has none. The reader now rejects them.

### L2 · Window length unchecked — fixed (`95d90d0`)

Masks longer than 53 bits lose precision in JSON. The window is now limited to 1–52 days in `build()`, in `--days` (≤ 51 plus the previous service day) and in `GtfsDataset.fromJson`.

### L3 · Index build cost grew with H1 — F4

Sorting the per-place visits makes the engine constructor slower: 240 → 654 ms for 59,160 trips, 89 → 157–207 ms for a whole-network synthetic day, 116–156 ms for a real GTFS day (desktop and CI). It runs once per service day, but on a phone it may take about half a second. For F4: build the engine off the UI thread (isolate) on start-up and day change, measure on the OnePlus Nord 4, and add a budget for it to the benchmark. A packed integer sort key would cut the cost if needed.

### L4 · Formatting not enforced — F4

`dart format --line-length 120` would change 219 lines in 14 files, some untouched since `6a02763`. The CI step only reports it. Recommendation: one formatting commit at the start of F4, then make the step blocking.

### L5 · 4 October as a national holiday — open (to verify)

Italy restored 4 October (St Francis) as a national holiday from 2026, as far as the reviewer knows. The calendar (Dart and JS, kept in parity) does not include it. 2026-10-04 is a Sunday, so nothing changes before 2027-10-04 (a Monday), and only for the synthetic fallback. To verify: the law, and whether ATM runs the holiday timetable that day. The search was not possible from the review session.

### L6 · Lines that no longer exist shown as estimated — open

Lines 94 and 162 are in the synthetic data (winter 2024–25) but not in the feed (checked on release 423). With a valid feed loaded, the current rule still shows them with estimated times. This belongs to the fallback-rule decision.

The datasets cannot tell these lines apart from lines past their coverage yet: `network.routes` only lists routes with trips in the window (release 423: 67 routes on 2026-10-10, when the trams had already ended, against 166 in a full-network window). Hiding "routes missing from the dataset" would therefore hide every tram on such a day. A hide rule needs `build_gtfs.py` to list every route of the feed with its coverage bounds, including routes with no trips in the window.

### L7 · Manual time has no date — F4

In manual mode the clock wraps at 27:00 but carries no service date, so time travel replays the same day type. The JS Lite app behaves the same way. F4 time travel needs a date in the clock or the composer (e.g. "tomorrow 08:00" with Saturday's timetable).

## 4. What to keep

- Golden data written by the JS engine and checked in CI (`--check`), so a change in `js/` cannot silently break parity.
- Brute-force equivalence tests for every index (vehicles, boards) at many times and bucket sizes, plus the real-feed smoke test on every push.
- Columnar `Int32List` storage and shared pattern place lists: whole-network GTFS days in about 20,000 trips with small memory.
- Milan wall clock with the EU rule instead of a tz database: no platform dependency, tested around both DST changes.

## 5. Verdict

F3 meets its roadmap goal once the fixes above are in: all suites are green locally and in CI, and the time budget is met. Before merging, the open items are decisions, not defects:
- **M3, L6:** the fallback rule (lower bound per feed or per route; lines missing from a valid feed).
- **L5:** the 4 October holiday, to verify.

L3, L4 and L7 move to F4.
