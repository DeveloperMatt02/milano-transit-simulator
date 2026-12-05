import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milano_transit/src/data/files.dart';
import 'package:milano_transit/src/data/gtfs_cache_io.dart';
import 'package:milano_transit/src/data/gtfs_repository.dart';

GtfsFiles _files(String builtAt) => GtfsFiles(
  meta: '{"version":1,"built_at":"$builtAt"}',
  network: 'network $builtAt',
  timetable: 'timetable $builtAt',
  shapes: 'shapes $builtAt',
);

/// The published site: serves [published], optionally switching build after [switchAfter] reads.
class _Site {
  _Site(this.published);

  GtfsFiles? published;
  GtfsFiles? next;
  int? switchAfter;
  final requests = <String>[];

  Future<String> fetch(String name) async {
    requests.add(name);
    if (switchAfter != null && requests.length > switchAfter!) published = next;
    final files = published;
    if (files == null) throw const SocketException('offline');
    return files[name];
  }
}

class _MemoryCache implements GtfsCache {
  _MemoryCache([this.saved]);

  GtfsFiles? saved;
  bool broken = false;

  @override
  Future<GtfsFiles?> read() async => broken ? throw const FileSystemException('corrupt') : saved;

  @override
  Future<void> write(GtfsFiles files) async => saved = files;
}

void main() {
  test('downloads the published dataset when there is no saved copy', () async {
    final site = _Site(_files('b2'));
    final load = await GtfsRepository(fetch: site.fetch, cache: _MemoryCache()).load();
    expect(load.origin, GtfsOrigin.network);
    expect(load.files!.builtAt, 'b2');
    expect(load.files!.timetable, 'timetable b2');
    expect(load.error, isNull);
  });

  test('keeps the saved copy without downloading it again when the build is the same', () async {
    final site = _Site(_files('b1'));
    final load = await GtfsRepository(fetch: site.fetch, cache: _MemoryCache(_files('b1'))).load();
    expect(load.origin, GtfsOrigin.cache);
    expect(load.error, isNull);
    expect(site.requests, ['meta.json']);
  });

  test('downloads a newer build than the saved one', () async {
    final site = _Site(_files('b2'));
    final load = await GtfsRepository(fetch: site.fetch, cache: _MemoryCache(_files('b1'))).load();
    expect((load.origin, load.files!.builtAt), (GtfsOrigin.network, 'b2'));
  });

  test('offline: the saved copy, with the error', () async {
    final load = await GtfsRepository(fetch: _Site(null).fetch, cache: _MemoryCache(_files('b1'))).load();
    expect((load.origin, load.files!.builtAt), (GtfsOrigin.cache, 'b1'));
    expect(load.error, isA<SocketException>());
  });

  test('offline without a saved copy: nothing (estimated timetable)', () async {
    final load = await GtfsRepository(fetch: _Site(null).fetch, cache: _MemoryCache()).load();
    expect((load.origin, load.files), (GtfsOrigin.none, null));
    expect(load.error, isNotNull);
  });

  test('an unreadable saved copy counts as none', () async {
    final load = await GtfsRepository(
      fetch: _Site(null).fetch,
      cache: _MemoryCache(_files('b1'))..broken = true,
    ).load();
    expect(load.origin, GtfsOrigin.none);
  });

  test('a deploy during the download is retried, so the files are of one build', () async {
    final site = _Site(_files('b1'))
      ..next = _files('b2')
      ..switchAfter = 2; // meta and network of b1, then b2
    final load = await GtfsRepository(fetch: site.fetch).load();
    expect(load.origin, GtfsOrigin.network);
    final files = load.files!;
    expect(
      [files.builtAt, files.network, files.timetable, files.shapes],
      ['b2', 'network b2', 'timetable b2', 'shapes b2'],
    );
  });

  test('a download that hangs times out and falls back', () async {
    final never = Completer<String>();
    final repository = GtfsRepository(
      fetch: (_) => never.future,
      cache: _MemoryCache(_files('b1')),
      timeout: const Duration(milliseconds: 10),
    );
    final load = await repository.load();
    expect(load.origin, GtfsOrigin.cache);
    expect(load.error, isA<TimeoutException>());
  });

  test('httpFetcher: UTF-8 bodies, HTTP errors raised', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/site/data/gtfs/meta.json') {
        // No charset in the headers: package:http alone would decode Latin-1 ("LibertÃ ").
        return http.Response.bytes(utf8.encode('{"n":"Libertà"}'), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response('missing', 404);
    });
    final fetch = httpFetcher(client, base: Uri.parse('https://example.org/site/data/gtfs/'));
    expect(await fetch('meta.json'), '{"n":"Libertà"}');
    await expectLater(fetch('network.json'), throwsA(isA<http.ClientException>()));
  });

  test('DirectoryGtfsCache: round trip, and a new copy replaces the old one', () async {
    final root = await Directory.systemTemp.createTemp('gtfs_cache_test');
    addTearDown(() => root.delete(recursive: true));
    final cache = DirectoryGtfsCache(() async => Directory('${root.path}/gtfs'));
    expect(await cache.read(), isNull);
    await cache.write(_files('b1'));
    await cache.write(_files('b2'));
    final saved = await cache.read();
    expect([saved!.builtAt, saved.shapes], ['b2', 'shapes b2']);
    expect(root.listSync().map((e) => e.path.split('/').last), ['gtfs']);
  });
}
