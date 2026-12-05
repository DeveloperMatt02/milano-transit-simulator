import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/sim/place_search.dart';
import 'package:transit_core/transit_core.dart';

PlaceMatch _p(String id, String name, {bool metro = false}) => PlaceMatch(
  place: Place(id: id, name: name, lat: 45.46, lon: 9.19),
  lines: const ['M1'],
  metro: metro,
);

void main() {
  test('folding: lower case, no accents, punctuation as spaces', () {
    expect(foldForSearch('P.za Libertà'), 'p za liberta');
    expect(foldForSearch("Sant'Ambrogio  M2"), 'sant ambrogio m2');
    expect(foldForSearch('  ...  '), '');
  });

  final index = PlaceIndex([
    _p('s1', 'Via Cadorna'),
    _p('m1', 'Cadorna', metro: true),
    _p('s2', 'P.le Cadorna'),
    _p('s3', 'Corso Buenos Aires'),
    _p('m2', 'San Babila', metro: true),
  ]);

  test('metro stations first, then names starting with the query, then alphabetical', () {
    expect(index.search('cadorna').map((m) => m.place.id), ['m1', 's2', 's1']);
    expect(index.search('CADO').first.place.id, 'm1');
  });

  test('every word must start a word of the name; empty queries find nothing', () {
    expect(index.search('s babila').map((m) => m.place.id), ['m2']);
    expect(index.search('buenos corso').map((m) => m.place.id), ['s3']);
    expect(index.search('dorna'), isEmpty);
    expect(index.search('  '), isEmpty);
  });
}
