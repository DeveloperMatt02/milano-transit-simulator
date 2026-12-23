#!/usr/bin/env python3
"""Paths along the streets and tunnels between consecutive stops, from the GTFS shapes.

A GTFS shape is the whole run of a route. The app needs the piece between one stop and the next,
to move a vehicle along it: ``stop_paths`` cuts every shape at its stops. A path belongs to a pair
of places (``"11490>11492"``, metro stations by their app id), so routes share it, and so do the
estimated timetable and later releases of the feed.

A shape that misses its stops is left out. Release 426 (December 2026) has every surface shape
collapsed to one point about 5,000 km away; the app then uses the copy it carries, written by::

    python3 scripts/build_gtfs.py --start 2026-09-15 --days 35 --out /tmp/gtfs   # a good release
    python3 scripts/stop_paths.py /tmp/gtfs app/assets/data/stop_paths.json
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from collections import Counter, defaultdict
from pathlib import Path

from polyline import decode_polyline, encode_polyline

FORMAT_VERSION = 1
REACH_M = 80.0  # a stop farther than this from the shape does not belong to it
SLACK_M = 25.0  # how much worse than the nearest point another passage of the shape may be
EXCESS_WEIGHT = 0.05  # cost of a metre of detour, against a metre between a stop and the shape

_METRES_PER_DEGREE = 111_195.0
_COS_LAT = math.cos(math.radians(45.46))  # Milan

Point = tuple[float, float]


def _to_metres(lat: float, lon: float) -> Point:
    return lon * _METRES_PER_DEGREE * _COS_LAT, lat * _METRES_PER_DEGREE


def _to_degrees(point: Point) -> Point:
    return point[1] / _METRES_PER_DEGREE, point[0] / _METRES_PER_DEGREE / _COS_LAT


def _lengths(line: list[Point]) -> list[float]:
    """Distance from the start of the line to each of its points."""
    out = [0.0]
    for a, b in zip(line, line[1:]):
        out.append(out[-1] + math.dist(a, b))
    return out


def _passages(line: list[Point], along: list[float], stop: Point) -> list[tuple[float, float]]:
    """Where the line comes closest to the stop, one entry per passage: (distance, position)."""
    nearest = []
    for i, ((ax, ay), (bx, by)) in enumerate(zip(line, line[1:])):
        dx, dy = bx - ax, by - ay
        squared = dx * dx + dy * dy
        t = 0.0 if squared == 0 else max(0.0, min(1.0, ((stop[0] - ax) * dx + (stop[1] - ay) * dy) / squared))
        nearest.append((math.hypot(stop[0] - ax - t * dx, stop[1] - ay - t * dy), along[i] + t * math.sqrt(squared)))
    last = len(nearest) - 1
    local = [
        p for i, p in enumerate(nearest)
        if (i == 0 or p[0] <= nearest[i - 1][0]) and (i == last or p[0] <= nearest[i + 1][0])
    ]
    limit = min(REACH_M, max(min(p[0] for p in local) + SLACK_M, 40.0))
    return [p for p in local if p[0] <= limit]


def match_stops(line: list[Point], stops: list[Point]) -> list[float] | None:
    """Position of each stop along the line, never going back; None when the line misses them.

    Where the line passes a stop twice (out and back on one street, a loop) the passages chosen
    are the ones that together stay close to the stops without needless detours.
    """
    if len(line) < 2 or not stops:
        return None
    along = _lengths(line)
    steps: list[tuple[list[tuple[float, float]], list[int]]] = []
    costs: list[float] = []
    for k, stop in enumerate(stops):
        passages = _passages(line, along, stop)
        if not passages:
            return None
        if k == 0:
            costs, previous = [distance for distance, _ in passages], [-1] * len(passages)
        else:
            straight = math.dist(stops[k - 1], stop)
            before = steps[-1][0]
            new_costs, previous = [], []
            for distance, position in passages:
                best, best_i = math.inf, -1
                for i, (_, start) in enumerate(before):
                    if start > position + 1e-6:
                        continue
                    cost = costs[i] + distance + EXCESS_WEIGHT * max(0.0, position - start - straight)
                    if cost < best:
                        best, best_i = cost, i
                new_costs.append(best)
                previous.append(best_i)
            costs = new_costs
        if min(costs) == math.inf:
            return None
        steps.append((passages, previous))
    i = min(range(len(costs)), key=costs.__getitem__)
    positions = []
    for passages, previous in reversed(steps):
        positions.append(passages[i][1])
        i = previous[i]
    return positions[::-1]


def _piece(line: list[Point], along: list[float], start: float, end: float) -> list[Point]:
    """The line between two positions, with its own points in between."""

    def at(position: float) -> Point:
        i = next((i for i in range(1, len(along)) if position <= along[i]), len(along) - 1)
        length = along[i] - along[i - 1]
        t = 0.0 if length == 0 else min(1.0, (position - along[i - 1]) / length)
        (ax, ay), (bx, by) = line[i - 1], line[i]
        return ax + t * (bx - ax), ay + t * (by - ay)

    # Half a metre from the ends: closer points would repeat them after rounding.
    inner = [p for p, position in zip(line, along) if start + 0.5 < position < end - 0.5]
    return [at(start), *inner, at(end)]


def stop_paths(network: dict, shapes: list[str]) -> tuple[dict[str, str], list[int]]:
    """Paths by pair of consecutive places, and the patterns whose shape does not fit them.

    When routes go from one stop to the next by different streets, the path most patterns
    follow is kept.
    """
    variants: dict[str, Counter[str]] = defaultdict(Counter)
    unmatched = []
    for index, pattern in enumerate(network["patterns"]):
        stops = [network["stops"][i] for i in pattern["stops"]]
        shape = pattern["shape"]
        line = [] if shape is None else [_to_metres(*point) for point in decode_polyline(shapes[shape])]
        positions = match_stops(line, [_to_metres(s["lat"], s["lon"]) for s in stops])
        if positions is None:
            unmatched.append(index)
            continue
        along = _lengths(line)
        places = [s["station"] or s["id"] for s in stops]
        for a, b, start, end in zip(places, places[1:], positions, positions[1:]):
            if a != b:
                piece = _piece(line, along, start, end)
                variants[f"{a}>{b}"][encode_polyline([_to_degrees(point) for point in piece])] += 1
    paths = {pair: min(found, key=lambda path: (-found[path], path)) for pair, found in sorted(variants.items())}
    return paths, unmatched


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Writes the paths of a dataset as the copy the app carries.")
    parser.add_argument("dataset", type=Path, help="directory written by build_gtfs.py")
    parser.add_argument("out", type=Path, help="output file")
    args = parser.parse_args(argv)
    documents = {name: json.loads((args.dataset / f"{name}.json").read_text(encoding="utf-8"))
                 for name in ("network", "shapes", "meta")}
    paths, unmatched = stop_paths(documents["network"], documents["shapes"]["shapes"])
    if unmatched:
        print(f"{len(unmatched)} of {len(documents['network']['patterns'])} patterns have a shape that misses "
              "their stops: use a release with good shapes", file=sys.stderr)
        return 1
    document = {
        "version": FORMAT_VERSION,
        "source": f"GTFS release {documents['meta']['feed']['version']}. {documents['meta']['attribution']}",
        "precision": 5,
        "paths": paths,
    }
    args.out.write_text(json.dumps(document, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{args.out}: {len(paths)} paths, {args.out.stat().st_size / 1024:.0f} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
