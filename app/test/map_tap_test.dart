import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:transit_core/transit_core.dart';

void main() {
  const places = {
    'cordusio': Place(id: 'cordusio', name: 'Cordusio', lat: 45.4655, lon: 9.1862),
    'duomo': Place(id: 'duomo', name: 'Duomo', lat: 45.4646, lon: 9.1895),
  };
  final ids = ['cordusio', 'unknown', 'duomo'];

  test('a tap picks the station closest to the finger, not the first one found', () {
    expect(nearestPlaceId(ids, (id) => places[id], 45.4647, 9.1890), 'duomo');
    expect(nearestPlaceId(ids, (id) => places[id], 45.4656, 9.1865), 'cordusio');
  });

  test('without a position the first known station; none known: null', () {
    expect(nearestPlaceId(ids, (id) => places[id], null, null), 'cordusio');
    expect(nearestPlaceId(['unknown'], (id) => places[id], 45.46, 9.19), isNull);
  });
}
