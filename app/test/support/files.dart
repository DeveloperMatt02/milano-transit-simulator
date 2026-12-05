import 'dart:io';

import 'package:milano_transit/src/data/files.dart';

/// Tests run from app/.
SyntheticFiles syntheticFiles() => SyntheticFiles(
  metroNetwork: File('assets/data/metro_network.json').readAsStringSync(),
  metroFrequencies: File('assets/data/metro_frequencies.json').readAsStringSync(),
  surfaceNetwork: File('assets/data/surface_network.json').readAsStringSync(),
);

/// The core's GTFS fixture (release "999", window 2026-10-05 + 7 days; tram 15 covered until
/// 2026-10-07, M1 until 2026-10-11; every route listed).
GtfsFiles fixtureGtfs() {
  String read(String name) => File('../packages/transit_core/test/fixtures/gtfs_mini/$name').readAsStringSync();
  return GtfsFiles(
    meta: read('meta.json'),
    network: read('network.json'),
    timetable: read('timetable.json'),
    shapes: read('shapes.json'),
  );
}
