import 'dart:convert';
import 'dart:io';

import 'package:milano_transit/src/data/files.dart';

/// Tests run from app/.
SyntheticFiles syntheticFiles() => SyntheticFiles(
  metroNetwork: File('assets/data/metro_network.json').readAsStringSync(),
  metroFrequencies: File('assets/data/metro_frequencies.json').readAsStringSync(),
  surfaceNetwork: File('assets/data/surface_network.json').readAsStringSync(),
  stopPaths: File('assets/data/stop_paths.json').readAsStringSync(),
);

/// The core's GTFS fixture (release "999", window 2026-10-05 + 7 days; tram 15 covered until
/// 2026-10-07, M1 until 2026-10-11; every route listed).
GtfsFiles fixtureGtfs({void Function(Map<String, dynamic> network)? editNetwork}) {
  String read(String name) => File('../packages/transit_core/test/fixtures/gtfs_mini/$name').readAsStringSync();
  final network = jsonDecode(read('network.json')) as Map<String, dynamic>;
  editNetwork?.call(network);
  return GtfsFiles(
    meta: read('meta.json'),
    network: jsonEncode(network),
    timetable: read('timetable.json'),
    shapes: read('shapes.json'),
  );
}

/// Moves the end of a route's coverage in a fixture network.
void Function(Map<String, dynamic>) coverageEnd(String route, String date) => (network) {
  for (final r in network['routes'] as List<dynamic>) {
    if ((r as Map<String, dynamic>)['name'] == route) r['coverage_end'] = date;
  }
};

/// [files] as another build of the dataset: every file carries its `built_at`.
GtfsFiles rebuiltAs(GtfsFiles files, String builtAt, {String? timetable}) {
  String stamp(String file) => file.replaceFirst('"built_at":"${files.builtAt}"', '"built_at":"$builtAt"');
  return GtfsFiles(
    meta: jsonEncode((jsonDecode(files.meta) as Map<String, dynamic>)..['built_at'] = builtAt),
    network: stamp(files.network),
    timetable: timetable ?? stamp(files.timetable),
    shapes: stamp(files.shapes),
  );
}
