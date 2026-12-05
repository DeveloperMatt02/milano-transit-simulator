// Integer arithmetic that differs between the Dart VM and the web: on the web Dart ints are
// JavaScript numbers and the bitwise operators (`<<`, `>>`, `&`, `~`) work on 32 bits.
//
// No dart:io here, so CI also runs this file compiled to JavaScript:
//   dart test -p node test/js_numbers_test.dart
import 'package:test/test.dart';
import 'package:transit_core/transit_core.dart';

/// A one-trip dataset whose window has the maximum length and a service running on window
/// days 0, 34 and 51 (mask 2^51 + 2^34 + 1, above 32 bits).
GtfsDataset _dataset() => GtfsDataset.fromJson(
      network: {
        'version': 1,
        'stops': [
          {'id': 'S1', 'name': 'One', 'lat': 45.46, 'lon': 9.18, 'station': null},
          {'id': 'S2', 'name': 'Two', 'lat': 45.47, 'lon': 9.19, 'station': null},
        ],
        'stations': <Object>[],
        'routes': [
          {'id': 'BX', 'name': 'X', 'long_name': '', 'mode': 'BUS', 'color': null, 'coverage_end': null},
        ],
        'patterns': [
          {
            'route': 0,
            'headsign': 'Two',
            'stops': [0, 1],
            'shape': null,
          },
        ],
      },
      timetable: {
        'version': 1,
        'profiles': [
          {
            'pattern': 0,
            'arrivals': [0, 300],
            'dwells': null,
          },
        ],
        'window': {'start': '2026-09-01', 'days': GtfsDataset.maxWindowDays},
        'services': [2251816993554433], // 2^51 + 2^34 + 1
        'trips': {
          'start': [36000],
          'profile': [0],
          'service': [0],
        },
      },
    );

void main() {
  test('service masks are read exactly up to bit 51', () {
    final dataset = _dataset();
    final start = dataset.windowStart;
    final running = [
      for (var d = 0; d < dataset.windowDays; d++)
        if (dataset.tripsOnServiceDate(start.addDays(d), routes: {'X'}).isNotEmpty) d,
    ];
    expect(running, [0, 34, 51]);
  });

  test('polylines with negative deltas and precision 6', () {
    expect(decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@'), [
      (38.5, -120.2),
      (40.7, -120.95),
      (43.252, -126.453),
    ]);
    expect(decodePolyline('ub|uuA{d|oP_oJ|fYtaf@ayl@', precision: 6), [
      (45.464123, 9.189982),
      (45.470011, 9.176543),
      (45.45, 9.2),
    ]);
  });
}
