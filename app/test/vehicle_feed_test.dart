import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/map/geojson.dart';
import 'package:milano_transit/src/map/vehicle_feed.dart';
import 'package:milano_transit/src/theme/noorda.dart';
import 'package:transit_core/transit_core.dart';

final _trip = Trip(
  id: 'T1',
  lineId: 'M1',
  mode: TransitMode.metro,
  from: 'A',
  to: 'B',
  stopIds: const ['a', 'b'],
  arrivals: Int32List.fromList([0, 100]),
  departures: Int32List.fromList([0, 100]),
);

final _tram = Trip(
  id: 'T2',
  lineId: '15',
  mode: TransitMode.tram,
  from: 'A',
  to: 'B',
  stopIds: const ['a', 'b'],
  arrivals: Int32List.fromList([0, 100]),
  departures: Int32List.fromList([0, 100]),
);

VehicleState _at(double lat, double lon, {Trip? trip}) => VehicleState(
  trip: trip ?? _trip,
  status: VehicleStatus.moving,
  stopIndex: 0,
  lat: lat,
  lon: lon,
  secondsToNext: 10,
  speed: 30,
  angle: 0,
  progress: 0.5,
  segmentProgress: 0.5,
);

/// A stopwatch the test moves by hand.
class _Watch implements Stopwatch {
  Duration now = Duration.zero;

  @override
  Duration get elapsed => now;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _milan = GeoBounds(south: 45.40, west: 9.10, north: 45.50, east: 9.30);
const _palette = noordaLight;

List<List<double>> _coordinates(Json collection) => [
  for (final f in collection['features'] as List<Json>) ((f['geometry'] as Json)['coordinates'] as List<double>),
];

void main() {
  test('above maxPoints, pushes only vehicles inside the visible area plus the margin', () {
    final pushed = <Json>[];
    final feed = VehicleFeed((c) async => pushed.add(c), margin: 0.2, maxPoints: 3)..bounds = _milan;
    // Margin: 0.02° of latitude, 0.04° of longitude.
    feed.frame([_at(45.45, 9.2), _at(45.515, 9.2), _at(45.53, 9.2), _at(45.45, 9.35)], _palette);
    expect(_coordinates(pushed.single), [
      [9.2, 45.45],
      [9.2, 45.515],
    ]);
  });

  test('up to maxPoints every vehicle is pushed: none missing while the map is dragged', () {
    final pushed = <Json>[];
    final feed = VehicleFeed((c) async => pushed.add(c), maxPoints: 4)..bounds = _milan;
    feed.frame([_at(45.45, 9.2), _at(45.515, 9.2), _at(45.53, 9.2), _at(45.45, 9.35)], _palette);
    expect((pushed.single['features'] as List<Json>).length, 4);
  });

  test('the tracked vehicle is always pushed, marked, even outside the area and beyond maxPoints', () {
    final pushed = <Json>[];
    final feed = VehicleFeed((c) async => pushed.add(c), maxPoints: 2)..bounds = _milan;
    final far = _at(45.9, 9.9, trip: _tram);
    feed.frame([_at(45.45, 9.2), _at(45.46, 9.2), _at(45.47, 9.2), far], _palette, tracked: 'T2');
    final features = [for (final f in pushed.single['features'] as List<Json>) f['properties'] as Json];
    expect(features.where((f) => f['t'] == 'T2').single['s'], isTrue);
    expect(features.where((f) => f['t'] == 'T1').every((f) => f['s'] == false), isTrue);
  });

  test('an update the map rejects is counted and does not block the next ones', () async {
    var calls = 0;
    final feed = VehicleFeed((_) async {
      if (++calls == 1) throw StateError('map gone');
    });
    feed.frame([_at(45.45, 9.2)], _palette);
    await Future<void>.delayed(Duration.zero);
    feed.frame([_at(45.45, 9.2)], _palette);
    await Future<void>.delayed(Duration.zero);
    expect((feed.pushed, feed.failed), (2, 1));
  });

  test('without bounds (before the first camera event) every vehicle is pushed', () {
    final pushed = <Json>[];
    VehicleFeed((c) async => pushed.add(c)).frame([_at(45.45, 9.2), _at(50, 10)], _palette);
    expect((pushed.single['features'] as List<Json>).length, 2);
  });

  test('vehicle features carry the theme colour (metro by line, surface by mode), line and trip', () {
    final json = vehiclesGeoJson([_at(45.45, 9.2), _at(45.46, 9.2, trip: _tram)], _palette);
    final [metro, tram] = [for (final f in json['features'] as List<Json>) f['properties'] as Json];
    expect(metro, {'c': '#E2231A', 'l': 'M1', 't': 'T1', 's': false, 'o': 1.0});
    expect(tram['c'], '#E07800');
    final dark = vehiclesGeoJson([_at(45.45, 9.2)], noordaDark)['features'] as List<Json>;
    expect((dark.single['properties'] as Json)['c'], '#E0261C');
  });

  test('at most maxPoints, evenly spread and stable', () {
    final items = List.generate(1200, (i) => i);
    final kept = VehicleFeed.thin(items, 500);
    expect(kept.length, 500);
    expect(kept.first, 0);
    expect(kept.last, greaterThan(1190));
    expect(VehicleFeed.thin(items, 500), kept);
    expect(VehicleFeed.thin([1, 2, 3], 500), [1, 2, 3]);
  });

  test('one update in flight: frames are skipped until it completes', () async {
    final pending = <Completer<void>>[];
    final feed = VehicleFeed((_) {
      final c = Completer<void>();
      pending.add(c);
      return c.future;
    });
    feed.frame([_at(45.45, 9.2)], _palette);
    feed.frame([_at(45.45, 9.2)], _palette);
    expect((feed.pushed, feed.skippedBusy), (1, 1));
    pending.single.complete();
    await Future<void>.delayed(Duration.zero);
    feed.frame([_at(45.45, 9.2)], _palette);
    expect(feed.pushed, 2);
  });

  test('slow updates drop the cadence to 10 Hz, fast ones bring it back to every frame', () async {
    final watch = _Watch();
    var cost = const Duration(milliseconds: 30);
    final feed = VehicleFeed((_) async => watch.now += cost, stopwatch: watch);
    Future<void> frame() async {
      feed.frame([_at(45.45, 9.2)], _palette);
      await Future<void>.delayed(Duration.zero);
    }

    await frame();
    expect(feed.interval, const Duration(milliseconds: 100));
    watch.now += const Duration(milliseconds: 20);
    await frame(); // 50 ms after the last update: too early
    expect(feed.pushed, 1);
    watch.now += const Duration(milliseconds: 60);
    cost = const Duration(milliseconds: 2);
    for (var i = 0; i < 12; i++) {
      await frame();
      watch.now += const Duration(milliseconds: 100);
    }
    expect(feed.averageUpdateMs, lessThan(10));
    expect(feed.interval, Duration.zero);
  });

  test('with a line shown, the other vehicles fade; the tracked one does not', () {
    List<Object?> opacity(Json json) => [
      for (final f in json['features'] as List<Json>) (f['properties'] as Json)['o'],
    ];
    final vehicles = [_at(45.45, 9.2), _at(45.46, 9.2, trip: _tram)];
    expect(opacity(vehiclesGeoJson(vehicles, _palette, highlight: '15')), [0.35, 1.0]);
    expect(opacity(vehiclesGeoJson(vehicles, _palette, highlight: '15', tracked: 'T1')), [1.0, 1.0]);
    expect(opacity(vehiclesGeoJson(vehicles, _palette)), [1.0, 1.0]);
  });

  group('nearby vehicles (every surface vehicle in a close view)', () {
    // About 2.2 × 3.1 km around the Duomo.
    const close = GeoBounds(south: 45.454, west: 9.17, north: 45.474, east: 9.21);

    test('area of the visible box', () {
      expect(close.areaKm2, closeTo(6.95, 0.01));
      expect(_milan.areaKm2, closeTo(173.9, 0.1));
      expect(nearbyMaxKm2, 20);
    });

    test('drawn inside a close view plus the margin, after the vehicles always shown', () {
      final pushed = <Json>[];
      final feed = VehicleFeed((c) async => pushed.add(c))..bounds = close;
      // Margin: 0.004° of latitude.
      feed.frame(
        [_at(45.465, 9.18)],
        _palette,
        nearby: [
          _at(45.46, 9.19, trip: _tram),
          _at(45.477, 9.19, trip: _tram),
          _at(45.49, 9.19, trip: _tram),
        ],
      );
      expect(_coordinates(pushed.single), [
        [9.18, 45.465],
        [9.19, 45.46],
        [9.19, 45.477],
      ]);
      expect(feed.nearbyLines, {'15'});
    });

    test('close up, the vehicles always shown are culled to the area too, except the tracked one', () {
      final pushed = <Json>[];
      final feed = VehicleFeed((c) async => pushed.add(c))..bounds = close;
      final far = Trip(
        id: 'T3',
        lineId: 'M2',
        mode: TransitMode.metro,
        from: 'A',
        to: 'B',
        stopIds: const ['a', 'b'],
        arrivals: Int32List.fromList([0, 100]),
        departures: Int32List.fromList([0, 100]),
      );
      feed.frame([_at(45.30, 9.0), _at(45.465, 9.18), _at(45.55, 9.3, trip: far)], _palette, tracked: 'T3');
      expect(_coordinates(pushed.single), [
        [9.18, 45.465],
        [9.3, 45.55],
      ]);
    });

    test('not drawn in a wider view, nor before the first camera event', () {
      for (final bounds in [_milan, null]) {
        final pushed = <Json>[];
        final feed = VehicleFeed((c) async => pushed.add(c))..bounds = bounds;
        feed.frame([_at(45.45, 9.2)], _palette, nearby: [_at(45.46, 9.19, trip: _tram)]);
        expect(_coordinates(pushed.single), [
          [9.2, 45.45],
        ], reason: '$bounds');
        expect(feed.nearbyLines, isEmpty);
      }
    });

    test('only in the points left: the vehicles always shown are not thinned for them', () {
      final pushed = <Json>[];
      final feed = VehicleFeed((c) async => pushed.add(c), maxPoints: 3)..bounds = close;
      feed.frame(
        [_at(45.46, 9.18), _at(45.465, 9.18)],
        _palette,
        nearby: [for (var i = 0; i < 4; i++) _at(45.46, 9.19 + i * 0.001, trip: _tram)],
      );
      expect(_coordinates(pushed.single), [
        [9.18, 45.46],
        [9.18, 45.465],
        [9.19, 45.46],
      ]);
    });
  });
}
