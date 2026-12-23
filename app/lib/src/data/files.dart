/// Raw data files of the app, kept as text so they can be handed to a background isolate.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

/// The data bundled with the app: the synthetic timetable's (copied from js/data by
/// tool/sync_synthetic_data.dart) and the paths between stops (scripts/stop_paths.py).
class SyntheticFiles {
  const SyntheticFiles({
    required this.metroNetwork,
    required this.metroFrequencies,
    required this.surfaceNetwork,
    required this.stopPaths,
  });

  final String metroNetwork;
  final String metroFrequencies;
  final String surfaceNetwork;

  /// Paths along the streets and tunnels, for the timetables and the releases of the feed that
  /// have none.
  final String stopPaths;

  static Future<SyntheticFiles> load(AssetBundle bundle) async {
    final [metroNetwork, metroFrequencies, surfaceNetwork, stopPaths] = await Future.wait([
      for (final name in const ['metro_network', 'metro_frequencies', 'surface_network', 'stop_paths'])
        bundle.loadString('assets/data/$name.json', cache: false),
    ]);
    return SyntheticFiles(
      metroNetwork: metroNetwork,
      metroFrequencies: metroFrequencies,
      surfaceNetwork: surfaceNetwork,
      stopPaths: stopPaths,
    );
  }
}

/// The four files of one GTFS dataset build (scripts/build_gtfs.py, format v1).
class GtfsFiles {
  GtfsFiles({required this.meta, required this.network, required this.timetable, required this.shapes})
    : builtAt = builtAtOf(meta);

  /// File names, as published next to the site (`data/gtfs/`) and in the cache.
  static const names = ['meta.json', 'network.json', 'timetable.json', 'shapes.json'];

  final String meta;
  final String network;
  final String timetable;
  final String shapes;

  /// Build time written by build_gtfs.py: identifies the dataset.
  final String builtAt;

  String operator [](String name) => switch (name) {
    'meta.json' => meta,
    'network.json' => network,
    'timetable.json' => timetable,
    'shapes.json' => shapes,
    _ => throw ArgumentError.value(name, 'name'),
  };

  static final _stamp = RegExp(r'^\{"version":\d+,"built_at":"([^"]*)"');

  /// `built_at` at the start of a data file, without parsing it; null in datasets built before it
  /// was added.
  static String? stampOf(String file) => _stamp.firstMatch(file)?.group(1);

  /// `built_at` of a meta.json; [FormatException] when it is not a dataset's meta.
  static String builtAtOf(String meta) {
    final decoded = jsonDecode(meta);
    if (decoded is Map<String, dynamic> && decoded['built_at'] is String) return decoded['built_at'] as String;
    throw const FormatException('meta.json without built_at');
  }
}
