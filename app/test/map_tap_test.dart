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
  });
}
