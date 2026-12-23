"""Paths between consecutive stops (scripts/stop_paths.py)."""

import json
import math
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "scripts"))

import stop_paths as s  # noqa: E402
from polyline import decode_polyline, encode_polyline  # noqa: E402

LAT, LON = 45.46, 9.19


def at(east, north):
    """A point some metres from the centre of the tests, as (lat, lon)."""
    x, y = s._to_metres(LAT, LON)
    return s._to_degrees((x + east, y + north))


def network(*patterns, stations=()):
    """Patterns as lists of (id, east, north) stops, each with its own shape."""
    ids = {}
    stops, out = [], []
    for i, pattern in enumerate(patterns):
        for name, east, north in pattern:
            if name not in ids:
                ids[name] = len(stops)
                lat, lon = at(east, north)
                stops.append({"id": name, "lat": lat, "lon": lon, "station": name.lower() if name in stations else None})
        out.append({"route": 0, "headsign": "", "stops": [ids[name] for name, _, _ in pattern], "shape": i})
    return {"stops": stops, "patterns": out}


def shape(*points):
    return encode_polyline([at(*point) for point in points])


def metres(path):
    """A path back in metres from the centre of the tests, rounded to 2 m."""
    x0, y0 = s._to_metres(LAT, LON)
    return [(round((x - x0) / 2) * 2, round((y - y0) / 2) * 2) for x, y in (s._to_metres(*p) for p in decode_polyline(path))]


class StopPaths(unittest.TestCase):
    def test_follows_the_street_corner(self):
        # Two stops on two sides of a corner, both 6 m from the street.
        net = network([("A", 0, 6), ("B", 306, 200)])
        paths, unmatched = s.stop_paths(net, [shape((-100, 0), (300, 0), (300, 400))])
        self.assertEqual(unmatched, [])
        self.assertEqual(metres(paths["A>B"]), [(0, 0), (300, 0), (300, 200)])

    def test_out_and_back_on_the_same_street(self):
        # A, C, D on the way out and E, F on the way back: each on its own passage.
        net = network([("A", 0, 5), ("C", 400, 5), ("D", 1000, 5), ("E", 600, -5), ("F", 100, -5)])
        paths, _ = s.stop_paths(net, [shape((0, 0), (1000, 0), (0, 0.5))])
        self.assertEqual(metres(paths["A>C"]), [(0, 0), (400, 0)])
        self.assertEqual(metres(paths["D>E"]), [(1000, 0), (600, 0)])
        self.assertEqual(metres(paths["E>F"]), [(600, 0), (100, 0)])

    def test_loop_back_to_the_first_stop(self):
        net = network([("A", 0, 0), ("B", 500, 0), ("C", 500, 500), ("D", 0, 500), ("A", 0, 0)])
        paths, _ = s.stop_paths(net, [shape((0, 0), (500, 0), (500, 500), (0, 500), (0, 0))])
        self.assertEqual(metres(paths["D>A"]), [(0, 500), (0, 0)])
        self.assertEqual(set(paths), {"A>B", "B>C", "C>D", "D>A"})

    def test_a_shape_that_misses_its_stops_is_left_out(self):
        good = [("A", 0, 0), ("B", 500, 0)]
        far = [("C", 0, 900), ("D", 500, 900)]
        # As release 426: every point in the same place, off the coast of Africa.
        collapsed = encode_polyline([(0.00041, -4.48865), (0.00041, -4.48865)])
        paths, unmatched = s.stop_paths(network(good, far, good), [shape((0, 0), (500, 0))] * 2 + [collapsed])
        self.assertEqual(unmatched, [1, 2])
        self.assertEqual(set(paths), {"A>B"})

    def test_a_shape_that_runs_backwards_or_is_missing(self):
        net = network([("A", 0, 0), ("B", 500, 0)], [("C", 0, 0), ("D", 500, 0)])
        net["patterns"][1]["shape"] = None
        paths, unmatched = s.stop_paths(net, [shape((500, 0), (0, 0))])
        self.assertEqual((paths, unmatched), ({}, [0, 1]))

    def test_metro_platforms_use_their_station(self):
        net = network([("LORETO", 0, 0), ("LIMA", 700, 0)], stations=("LORETO", "LIMA"))
        paths, _ = s.stop_paths(net, [shape((0, 0), (700, 0))])
        self.assertEqual(set(paths), {"loreto>lima"})

    def test_the_path_most_patterns_follow_wins(self):
        stops = [("A", 0, 0), ("B", 500, 0)]
        detour, straight = shape((0, 0), (250, 200), (500, 0)), shape((0, 0), (500, 0))
        paths, _ = s.stop_paths(network(stops, stops, stops), [detour, straight, straight])
        self.assertEqual(metres(paths["A>B"]), [(0, 0), (500, 0)])


class CommandLine(unittest.TestCase):
    def write(self, tmp, shapes):
        net = network([("A", 0, 0), ("B", 500, 0)])
        meta = {"feed": {"version": "423"}, "attribution": "Comune di Milano, CC BY"}
        for name, document in (("network", net), ("shapes", {"shapes": shapes}), ("meta", meta)):
            (Path(tmp) / f"{name}.json").write_text(json.dumps(document), encoding="utf-8")

    def test_writes_the_copy_the_app_carries(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, [shape((0, 0), (500, 0))])
            out = Path(tmp) / "stop_paths.json"
            self.assertEqual(s.main([tmp, str(out)]), 0)
            document = json.loads(out.read_text(encoding="utf-8"))
        self.assertEqual((document["version"], document["precision"]), (1, 5))
        self.assertIn("423", document["source"])
        self.assertEqual(set(document["paths"]), {"A>B"})

    def test_refuses_a_release_with_bad_shapes(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.write(tmp, [encode_polyline([(0.0, -4.5), (0.0, -4.5)])])
            out = Path(tmp) / "stop_paths.json"
            self.assertEqual(s.main([tmp, str(out)]), 1)
            self.assertFalse(out.exists())


class BundledCopy(unittest.TestCase):
    def test_every_path_is_in_milan_and_ends_near_its_metro_stations(self):
        document = json.loads((REPO / "app/assets/data/stop_paths.json").read_text(encoding="utf-8"))
        stations = json.loads((REPO / "app/assets/data/metro_network.json").read_text(encoding="utf-8"))["stations"]
        self.assertGreater(len(document["paths"]), 6000)
        for pair, path in document["paths"].items():
            points = decode_polyline(path)
            self.assertGreaterEqual(len(points), 2, pair)
            self.assertTrue(all(45.2 < lat < 45.8 and 8.8 < lon < 9.6 for lat, lon in points), pair)
            for place, point in zip(pair.split(">"), (points[0], points[-1])):
                if place in stations:
                    station = s._to_metres(stations[place]["lat"], stations[place]["lon"])
                    self.assertLess(math.dist(station, s._to_metres(*point)), 250, pair)


if __name__ == "__main__":
    unittest.main()
