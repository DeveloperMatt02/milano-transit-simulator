import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/map/camera_math.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/map/vehicle_feed.dart';

void main() {
  const cordusio = (id: 'cordusio', vehicle: false, lat: 45.4655, lon: 9.1862);
  const duomo = (id: 'duomo', vehicle: false, lat: 45.4646, lon: 9.1895);
  const train = (id: 'T1', vehicle: true, lat: 45.4646, lon: 9.1895);

  test('a tap picks the candidate closest to the finger, not the first one found', () {
    expect(nearestCandidate([cordusio, duomo], 45.4647, 9.1890), duomo);
    expect(nearestCandidate([cordusio, duomo], 45.4656, 9.1865), cordusio);
  });

  test('a vehicle wins over a station at the same place; without a position, vehicles first', () {
    expect(nearestCandidate([duomo, train], 45.4647, 9.1890), train);
    expect(nearestCandidate([cordusio, train], null, null), train);
    expect(nearestCandidate([cordusio, duomo], null, null), cordusio);
    expect(nearestCandidate(const [], 45.46, 9.19), isNull);
  });

  group('camera', () {
    test('the zoom that shows 20 km²: about 12.9 on a phone, 14.1 on a large screen', () {
      expect(zoomShowingArea(const Size(412, 892), 20, lat: milanLat), closeTo(12.86, 0.01));
      expect(zoomShowingArea(const Size(1920, 1080), 20, lat: milanLat), closeTo(14.11, 0.01));
      // Four times the area: one zoom level less.
      expect(
        zoomShowingArea(const Size(412, 892), 80, lat: milanLat),
        closeTo(zoomShowingArea(const Size(412, 892), 20, lat: milanLat) - 1, 1e-9),
      );
    });

    test('no offset: the point is the centre; an offset up puts the centre south of it', () {
      expect(centreShowingAt(45.46, 9.19, 14, Offset.zero), (45.46, 9.19));
      final (lat, lon) = centreShowingAt(45.46, 9.19, 14, const Offset(-100, -200));
      expect(lat, lessThan(45.46));
      expect(lon, greaterThan(9.19));
      // 512-pixel tiles: at zoom 14, 100 px are 360 / (512 * 2^14) * 100 degrees of longitude.
      expect(lon - 9.19, closeTo(100 * 360 / (512 * 16384), 1e-12));
    });

    test('the area the panels leave free, and its centre', () {
      const bounds = GeoBounds(south: 45.0, west: 9.0, north: 46.0, east: 10.0);
      final free = uncovered(bounds, const Size(400, 800), const EdgeInsets.only(top: 80, bottom: 400));
      expect([free.south, free.west, free.north, free.east], [45.5, 9.0, 45.9, 10.0]);
      expect(uncoveredCentreOffset(const EdgeInsets.only(top: 80, bottom: 400)), const Offset(0, -160));
      expect(uncoveredCentreOffset(const EdgeInsets.only(right: 404)), const Offset(-202, 0));
    });

    test('fit padding leaves room to fit into', () {
      const panels = EdgeInsets.fromLTRB(32, 282, 436, 312); // phone sideways, time travel open
      expect(fitPadding(panels, const Size(1280, 800)), panels); // fits as it is
      final shrunk = fitPadding(panels, const Size(892, 412));
      expect(shrunk.vertical, closeTo(412 - 120, 1e-9));
      expect(shrunk.top / shrunk.bottom, closeTo(282 / 312, 1e-9));
      expect(shrunk.horizontal, 468); // 892 - 468 leaves more than 120
      expect(fitPadding(EdgeInsets.zero, const Size(100, 100)), EdgeInsets.zero);
    });
  });
}
