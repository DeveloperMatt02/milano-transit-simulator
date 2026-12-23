# ADR 0007 · Paths along streets and tunnels, by pair of stops

**Status:** Accepted (2026-12-23). The author asked for real paths before F5; they were planned for F6.

## Context

Vehicles went in a straight line from stop to stop, on the surface and in the metro, and the lines were drawn the same way. The GTFS feed has the shape of every route, and `shapes.json` already published them, unused.

Checked on 2026-12-23:

- **Release 423 (September):** all 802 patterns have a shape that passes by their stops (median 6 m, at most 64 m on the surface), and no piece of it would need more than 80 km/h in the time the timetable gives.
- **Release 426 (December, current):** the metro shapes are good, and every surface shape is collapsed to one point about 5,000 km from Milan (0.0004° N, 4.4887° W). The numbers fit coordinates that were projected twice before publication. Nothing in the pipeline had noticed.
- The estimated timetable (ADR 0006) has no shapes at all, but its stops have the same ids as the feed's.

## Decision

1. **Geometry belongs to a pair of consecutive stops**, not to a route. `scripts/stop_paths.py` matches the stops of each pattern to its shape, in order, and cuts it there. When routes go between two stops by different streets (20 pairs differ by more than 30 m), the path most patterns follow is kept.
2. **A shape more than 80 m from one of its stops is left out**, with a warning in `meta.json`.
3. **Two sources, in this order:** `paths` in the dataset's `shapes.json`, then a copy the app carries (`app/assets/data/stop_paths.json`, from release 423). The copy covers 100 % of the metro, about 99 % of the surface pairs of release 426 and 96 % of the estimated timetable's. It also serves offline and with estimated times.
4. **A straight line where neither knows the way**, or where a path ends more than 300 m from its stop.
5. **Stations are drawn on their lines.** One that serves two lines whose platforms are more than 25 m apart has a dot for each; both open the same board.

## Consequences

- The speed shown for a vehicle is along its path, so it is a little higher than before.
- `activeVehicles` costs about 0.1 ms more per frame for the whole network on the development desktop; the app grows by 255 KB (140 KB compressed).
- Without paths the core gives the same results as the JS engine, so the parity tests still hold. The Lite app keeps straight lines.
- Until F4 and this work are merged, the datasets on Pages have no `paths`: the app uses its copy.
- The copy ages: new stops and lasting diversions go straight, unless the dataset has good shapes. Renew it from a good release with the command in [DEV_SETUP](../DEV_SETUP.md#paths-between-stops).
