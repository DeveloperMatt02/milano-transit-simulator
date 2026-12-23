/// Download and cache of the GTFS datasets published with the site (ADR 0004: rebuilt by CI
/// twice a week). Decided with the author for Android and iOS: keep a copy and start from it,
/// look for a newer build at start-up, and without either use the estimated timetable.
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
  const GtfsLoad(this.files, this.origin, {this.error, this.saved});

  final GtfsFiles? files;
  final GtfsOrigin origin;

  /// Why the download failed (null when it succeeded or was not needed).
  final Object? error;

  /// The saved copy, when [files] were downloaded now: the day uses it if they cannot be used
  /// (F4 review L1).
  final GtfsFiles? saved;
}

/// Reads one published file (`meta.json`, ...) as text: the copy of [build] when given (the
/// data files), otherwise a fresh one that no cache in between may answer (`meta.json`).
typedef FetchText = Future<String> Function(String name, {String? build});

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
///
/// On the web the browser's HTTP cache applies, and Pages sends `max-age=600`: a cached
/// `meta.json` could hide a deploy, and a cached data file could belong to the build before. So
/// `meta.json` gets a query that is new each time, and the data files one that names the build.
FetchText httpFetcher(http.Client client, {Uri? base}) {
  final root = base ?? Uri.parse(gtfsBaseUrl);
  var asked = 0;
  return (name, {build}) async {
    final query = build == null ? {'t': '${DateTime.now().millisecondsSinceEpoch}.${asked++}'} : {'v': build};
    final response = await client.get(root.resolve(name).replace(queryParameters: query));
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

  /// The datasets of this run, as they become available (F4 Gemini review #11). With a saved
  /// copy: that copy at once, then the newer build if one is published, downloaded meanwhile.
  /// Without a saved copy: the download, waited for, since the only other timetable is the
  /// estimated one. A download that fails is tried again at the next event of [retries] (a
  /// broadcast stream: the app back in the foreground), until one brings a newer build or finds
  /// the one in use; events during a download are dropped. Never fails.
  Stream<GtfsLoad> loads({Stream<void> retries = const Stream.empty()}) async* {
    final saved = await _readSaved();
    if (saved == null) {
      final first = await _newest(null);
      yield first;
      if (first.error == null || !await _next(retries)) return;
    } else {
      yield GtfsLoad(saved, GtfsOrigin.cache);
    }
    while (true) {
      final attempt = await _newest(saved);
      if (attempt.origin == GtfsOrigin.network) {
        yield attempt;
        return;
      }
      if (attempt.error == null || !await _next(retries)) return; // the build in use, or no more retries
    }
  }

  /// Waits for the next event of [retries]; false when it has ended.
  static Future<bool> _next(Stream<void> retries) async {
    try {
      await retries.first;
      return true;
    } on StateError {
      return false;
    }
  }

  /// The newest dataset available, waiting for the download: downloaded when the published one
  /// differs from the saved copy, otherwise the saved copy; nothing when both fail.
  Future<GtfsLoad> load() async => _newest(await _readSaved());

  Future<GtfsFiles?> _readSaved() async {
    try {
      return await cache?.read();
    } on Object {
      return null; // an unreadable copy counts as no copy
    }
  }

  Future<GtfsLoad> _newest(GtfsFiles? saved) async {
    try {
      final fresh = await _download(skipIfBuiltAt: saved?.builtAt).timeout(timeout);
      return fresh == null ? GtfsLoad(saved, GtfsOrigin.cache) : GtfsLoad(fresh, GtfsOrigin.network, saved: saved);
    } on Object catch (error) {
      return saved == null
          ? GtfsLoad(null, GtfsOrigin.none, error: error)
          : GtfsLoad(saved, GtfsOrigin.cache, error: error);
    }
  }

  String? _savedBuiltAt;
  Future<void> _writes = Future.value();

  /// Saves a dataset that parsed correctly (called after a day was built from it). Each new date
  /// builds a day, so a build is saved once per run, and writes wait for each other: two at once
  /// would rename the same directories. A write that fails is tried again by the next call.
  Future<void> save(GtfsFiles files) {
    final cache = this.cache;
    if (cache == null || files.builtAt == _savedBuiltAt) return _writes;
    _savedBuiltAt = files.builtAt;
    final write = _writes.then((_) => cache.write(files));
    _writes = write.then(
      (_) {},
      onError: (Object _) {
        if (_savedBuiltAt == files.builtAt) _savedBuiltAt = null;
      },
    );
    return write;
  }

  /// Null when the published build is [skipIfBuiltAt]. meta.json is read before and after the
  /// other files: a deploy in between (twice a week) would mix two builds, so it retries once. So
  /// does a file of another build, which a cache of the site may still answer with (F4 Gemini
  /// review #12).
  Future<GtfsFiles?> _download({String? skipIfBuiltAt}) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final meta = await fetch('meta.json');
      final builtAt = GtfsFiles.builtAtOf(meta);
      if (builtAt == skipIfBuiltAt) return null;
      final [network, timetable, shapes] = await Future.wait([
        fetch('network.json', build: builtAt),
        fetch('timetable.json', build: builtAt),
        fetch('shapes.json', build: builtAt),
      ]);
      final mixed = [network, timetable, shapes].map(GtfsFiles.stampOf).nonNulls.any((stamp) => stamp != builtAt);
      if (!mixed && GtfsFiles.builtAtOf(await fetch('meta.json')) == builtAt) {
        return GtfsFiles(meta: meta, network: network, timetable: timetable, shapes: shapes);
      }
    }
    throw StateError('the published GTFS dataset changed during the download');
  }
}
