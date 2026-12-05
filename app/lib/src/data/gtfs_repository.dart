/// Download and cache of the GTFS datasets published with the site (ADR 0004: rebuilt by CI
/// twice a week). Decided with the author for Android and iOS: download at start-up, keep a
/// copy, and use it (or the estimated timetable) without network.
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'files.dart';

/// Where the GTFS timetable of this run comes from.
enum GtfsOrigin {
  /// Downloaded now.
  network,

  /// The saved copy: still current, or the network failed ([GtfsLoad.error]).
  cache,

  /// No dataset: every line uses the estimated timetable.
  none,
}

class GtfsLoad {
  const GtfsLoad(this.files, this.origin, {this.error});

  final GtfsFiles? files;
  final GtfsOrigin origin;

  /// Why the download failed (null when it succeeded or was not needed).
  final Object? error;
}

/// Reads one published file (`meta.json`, ...) as text.
typedef FetchText = Future<String> Function(String name);

/// The saved copy of the last dataset that loaded correctly.
abstract interface class GtfsCache {
  Future<GtfsFiles?> read();

  /// Replaces the saved copy in one step: a reader never sees files of two builds.
  Future<void> write(GtfsFiles files);
}

/// Published datasets (GitHub Pages, CORS open). Override with
/// `--dart-define=GTFS_BASE_URL=.../` (trailing slash).
const gtfsBaseUrl = String.fromEnvironment(
  'GTFS_BASE_URL',
  defaultValue: 'https://developermatt02.github.io/milano-transit-simulator/data/gtfs/',
);

/// [FetchText] over HTTP. Bodies are decoded as UTF-8 whatever the headers say.
FetchText httpFetcher(http.Client client, {Uri? base}) {
  final root = base ?? Uri.parse(gtfsBaseUrl);
  return (name) async {
    final response = await client.get(root.resolve(name));
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', response.request?.url);
    }
    return utf8.decode(response.bodyBytes);
  };
}

class GtfsRepository {
  GtfsRepository({required this.fetch, this.cache, this.timeout = const Duration(seconds: 20)});

  final FetchText fetch;
  final GtfsCache? cache;
  final Duration timeout;

  /// The newest dataset available: downloaded when the published one differs from the saved
  /// copy, otherwise the saved copy; nothing when both fail.
  Future<GtfsLoad> load() async {
    GtfsFiles? saved;
    try {
      saved = await cache?.read();
    } on Object {
      saved = null; // an unreadable copy counts as no copy
    }
    try {
      final fresh = await _download(skipIfBuiltAt: saved?.builtAt).timeout(timeout);
      return fresh == null ? GtfsLoad(saved, GtfsOrigin.cache) : GtfsLoad(fresh, GtfsOrigin.network);
    } on Object catch (error) {
      return saved == null
          ? GtfsLoad(null, GtfsOrigin.none, error: error)
          : GtfsLoad(saved, GtfsOrigin.cache, error: error);
    }
  }

  /// Saves a dataset that parsed correctly (called after the day was built from it).
  Future<void> save(GtfsFiles files) async => cache?.write(files);

  /// Null when the published build is [skipIfBuiltAt]. meta.json is read before and after the
  /// other files: a deploy in between (twice a week) would mix two builds, so it retries once.
  Future<GtfsFiles?> _download({String? skipIfBuiltAt}) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final meta = await fetch('meta.json');
      final builtAt = GtfsFiles.builtAtOf(meta);
      if (builtAt == skipIfBuiltAt) return null;
      final [network, timetable, shapes] = await Future.wait([
        fetch('network.json'),
        fetch('timetable.json'),
        fetch('shapes.json'),
      ]);
      if (GtfsFiles.builtAtOf(await fetch('meta.json')) == builtAt) {
        return GtfsFiles(meta: meta, network: network, timetable: timetable, shapes: shapes);
      }
    }
    throw StateError('the published GTFS dataset changed during the download');
  }
}
