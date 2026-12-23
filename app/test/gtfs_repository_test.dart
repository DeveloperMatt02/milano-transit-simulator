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

  /// The build each request named (null: asked fresh), by file.
  final builds = <String, List<String?>>{};

  Future<String> fetch(String name, {String? build}) async {
    requests.add(name);
    (builds[name] ??= []).add(build);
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

/// A cache whose writes take a while, to see whether two of them overlap.
class _SlowCache implements GtfsCache {
  final written = <String>[];
  var writing = 0;
  var mostAtOnce = 0;
  var failNext = false;

  @override
  Future<GtfsFiles?> read() async => null;

  @override
  Future<void> write(GtfsFiles files) async {
    writing++;
    mostAtOnce = writing > mostAtOnce ? writing : mostAtOnce;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    writing--;
    if (failNext) {
      failNext = false;
      throw const FileSystemException('disk full');
    }
    written.add(files.builtAt);
  }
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

  test('downloads a newer build than the saved one, and keeps the saved one at hand', () async {
    final site = _Site(_files('b2'));
    final load = await GtfsRepository(fetch: site.fetch, cache: _MemoryCache(_files('b1'))).load();
    expect((load.origin, load.files!.builtAt), (GtfsOrigin.network, 'b2'));
    expect(load.saved?.builtAt, 'b1'); // for a build that turns out unusable (F4 review L1)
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

  group('loads(): the saved copy at once, a newer build after it (F4 Gemini review #11)', () {
    List<(String?, GtfsOrigin, String?)> summary(List<GtfsLoad> loads) => [
      for (final load in loads) (load.files?.builtAt, load.origin, load.saved?.builtAt),
    ];

    test('the saved copy comes before the download answers', () async {
      final never = Completer<String>();
      final repository = GtfsRepository(fetch: (name, {build}) => never.future, cache: _MemoryCache(_files('b1')));
      final first = await repository.loads().first.timeout(const Duration(seconds: 1));
      expect((first.files?.builtAt, first.origin), ('b1', GtfsOrigin.cache));
    });

    test('then the newer build, with the saved copy at hand', () async {
      final site = _Site(_files('b2'));
      final loads = await GtfsRepository(fetch: site.fetch, cache: _MemoryCache(_files('b1'))).loads().toList();
      expect(summary(loads), [('b1', GtfsOrigin.cache, null), ('b2', GtfsOrigin.network, 'b1')]);
    });

    test('nothing more when the published build is the saved one, or the network fails', () async {
      for (final published in [_files('b1'), null]) {
        final repository = GtfsRepository(fetch: _Site(published).fetch, cache: _MemoryCache(_files('b1')));
        expect(summary(await repository.loads().toList()), [('b1', GtfsOrigin.cache, null)]);
      }
    });

    /// [repository]'s loads, listened to, and the number of downloads it has started.
    ({List<GtfsLoad> loads, Future<void> done}) listen(GtfsRepository repository, Stream<void> resumes) {
      final loads = <GtfsLoad>[];
      final done = Completer<void>();
      repository.loads(retries: resumes).listen(loads.add, onDone: done.complete);
      return (loads: loads, done: done.future);
    }

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

    test('a failed download is tried again at each resume, until one brings a newer build', () async {
      final site = _Site(null);
      final resumes = StreamController<void>.broadcast();
      addTearDown(resumes.close);
      final (:loads, :done) = listen(
        GtfsRepository(fetch: site.fetch, cache: _MemoryCache(_files('b1'))),
        resumes.stream,
      );
      int downloads() => site.requests.where((name) => name == 'meta.json').length;
      await settle();
      expect(summary(loads), [('b1', GtfsOrigin.cache, null)]);
      expect(downloads(), 1);

      resumes.add(null); // still offline
      await settle();
      expect(summary(loads), [('b1', GtfsOrigin.cache, null)]);
      expect(downloads(), 2);

      site.published = _files('b2');
      resumes.add(null);
      await done;
      expect(summary(loads), [('b1', GtfsOrigin.cache, null), ('b2', GtfsOrigin.network, 'b1')]);
      final after = site.requests.length;
      resumes.add(null);
      await settle();
      expect(site.requests, hasLength(after)); // nothing more to do
    });

    test('without a saved copy: no dataset, then the download at a resume', () async {
      final site = _Site(null);
      final resumes = StreamController<void>.broadcast();
      addTearDown(resumes.close);
      final (:loads, :done) = listen(GtfsRepository(fetch: site.fetch, cache: _MemoryCache()), resumes.stream);
      await settle();
      expect(summary(loads), [(null, GtfsOrigin.none, null)]);
      site.published = _files('b2');
      resumes.add(null);
      await done;
      expect(summary(loads), [(null, GtfsOrigin.none, null), ('b2', GtfsOrigin.network, null)]);
    });

    test('resumes during a download add no attempts; the build in use ends the retries', () async {
      var gate = Completer<void>()..complete(); // the first download answers at once
      var attempts = 0;
      var published = <GtfsFiles?>[null];
      Future<String> fetch(String name, {String? build}) async {
        if (name == 'meta.json' && build == null) attempts++;
        await gate.future;
        final files = published.last;
        if (files == null) throw const SocketException('offline');
        return files[name];
      }

      final resumes = StreamController<void>.broadcast();
      addTearDown(resumes.close);
      final (:loads, :done) = listen(GtfsRepository(fetch: fetch, cache: _MemoryCache(_files('b1'))), resumes.stream);
      await settle();
      expect(attempts, 1);

      gate = Completer<void>(); // the next download waits
      resumes.add(null);
      await settle();
      resumes
        ..add(null)
        ..add(null)
        ..add(null); // while it waits
      await settle();
      gate.complete();
      await settle();
      expect(attempts, 2);

      published = [_files('b1')]; // the build in use
      resumes.add(null);
      await done;
      expect(summary(loads), [('b1', GtfsOrigin.cache, null)]);
      expect(attempts, 3);
    });

    test('without a saved copy, one load once the download is over', () async {
      final online = await GtfsRepository(fetch: _Site(_files('b2')).fetch, cache: _MemoryCache()).loads().toList();
      expect(summary(online), [('b2', GtfsOrigin.network, null)]);
      final offline = await GtfsRepository(fetch: _Site(null).fetch, cache: _MemoryCache()).loads().toList();
      expect(summary(offline), [(null, GtfsOrigin.none, null)]);
      expect(offline.single.error, isA<SocketException>());
    });
  });

  group('a data file of another build, as a cache of the site may answer (F4 Gemini review #12)', () {
    String stamped(String builtAt) => '{"version":1,"built_at":"$builtAt","stops":[]}';
    GtfsFiles dataset(String builtAt, {String? network}) => GtfsFiles(
      meta: '{"version":1,"built_at":"$builtAt"}',
      network: network ?? stamped(builtAt),
      timetable: stamped(builtAt),
      shapes: stamped(builtAt),
    );

    test('is downloaded again', () async {
      final site = _Site(dataset('b2', network: stamped('b1')))
        ..next = dataset('b2')
        ..switchAfter = 4; // meta.json and the three files, then the site answers as it should
      final load = await GtfsRepository(fetch: site.fetch).load();
      expect(load.origin, GtfsOrigin.network);
      expect(GtfsFiles.stampOf(load.files!.network), 'b2');
      expect(site.builds['network.json'], hasLength(2));
    });

    test('is never used: the saved copy stays', () async {
      final site = _Site(dataset('b2', network: stamped('b1')));
      final load = await GtfsRepository(fetch: site.fetch, cache: _MemoryCache(dataset('b0'))).load();
      expect(load.origin, GtfsOrigin.cache);
      expect(load.files!.builtAt, 'b0');
      expect(load.error, isStateError);
    });

    test('files without a stamp, built before it was added, are accepted', () async {
      expect(GtfsFiles.stampOf('{"version":1,"window":{"built_at":"x"}}'), isNull);
      final load = await GtfsRepository(fetch: _Site(_files('b1')).fetch).load();
      expect(load.origin, GtfsOrigin.network);
    });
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

  test('meta.json is asked fresh each time and the data files by build, past any HTTP cache', () async {
    // F4 review (Gemini #12): on the web the browser cache applies (Pages sends max-age=600),
    // so the second meta.json could come from the cache and hide a deploy in between.
    final site = _Site(_files('b1'));
    await GtfsRepository(fetch: site.fetch).load();
    expect(site.builds, {
      'meta.json': [null, null],
      'network.json': ['b1'],
      'timetable.json': ['b1'],
      'shapes.json': ['b1'],
    });
  });

  test('a downloaded build is saved once, however many days are built, one write at a time', () async {
    // F4 review (Gemini #2): every new date built a day and saved the copy again, and two
    // writes at once renamed the same directories.
    final cache = _SlowCache();
    final repository = GtfsRepository(fetch: _Site(null).fetch, cache: cache);
    await Future.wait([repository.save(_files('b1')), repository.save(_files('b1')), repository.save(_files('b2'))]);
    await repository.save(_files('b2'));
    expect(cache.written, ['b1', 'b2']);
    expect(cache.mostAtOnce, 1);
  });

  test('a save that failed is tried again by the next day built', () async {
    final cache = _SlowCache()..failNext = true;
    final repository = GtfsRepository(fetch: _Site(null).fetch, cache: cache);
    await expectLater(repository.save(_files('b1')), throwsA(isA<FileSystemException>()));
    await repository.save(_files('b1'));
    expect(cache.written, ['b1']);
  });

  test('a download that hangs times out and falls back', () async {
    final never = Completer<String>();
    final repository = GtfsRepository(
      fetch: (_, {build}) => never.future,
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

  test('httpFetcher: meta.json never from a cache, data files keyed by their build', () async {
    final urls = <Uri>[];
    final client = MockClient((request) async {
      urls.add(request.url);
      return http.Response('{}', 200);
    });
    final fetch = httpFetcher(client, base: Uri.parse('https://example.org/site/data/gtfs/'));
    await fetch('meta.json');
    await fetch('meta.json');
    await fetch('timetable.json', build: '2026-12-08T03:00:00Z');
    expect(urls.map((u) => u.path), everyElement(startsWith('/site/data/gtfs/')));
    expect(urls[0].queryParameters.keys, ['t']);
    expect(urls[1].queryParameters['t'], isNot(urls[0].queryParameters['t']));
    expect(urls[2].queryParameters, {'v': '2026-12-08T03:00:00Z'});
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

  test('DirectoryGtfsCache: a write cut between its renames keeps the previous copy (F4 review L2)', () async {
    final root = await Directory.systemTemp.createTemp('gtfs_cache_test');
    addTearDown(() => root.delete(recursive: true));
    final cache = DirectoryGtfsCache(() async => Directory('${root.path}/gtfs'));
    await cache.write(_files('b1'));
    // The state the cut leaves: gtfs renamed to gtfs.old, gtfs.new not renamed yet. It is given a
    // short file, as a write cut earlier would leave it, to show it is never read.
    await Directory('${root.path}/gtfs').rename('${root.path}/gtfs.old');
    final fresh = await Directory('${root.path}/gtfs.new').create();
    for (final name in GtfsFiles.names) {
      await File('${fresh.path}/$name').writeAsString(name == 'shapes.json' ? 'sha' : _files('b2')[name]);
    }
    final saved = await cache.read();
    expect([saved?.builtAt, saved?.shapes], ['b1', 'shapes b1']);
    await cache.write(_files('b2'));
    expect((await cache.read())?.shapes, 'shapes b2');
    expect(root.listSync().map((e) => e.path.split('/').last), ['gtfs']);
  });

  test('DirectoryGtfsCache: a first write cut before its rename leaves no copy', () async {
    final root = await Directory.systemTemp.createTemp('gtfs_cache_test');
    addTearDown(() => root.delete(recursive: true));
    final fresh = await Directory('${root.path}/gtfs.new').create();
    for (final name in GtfsFiles.names) {
      await File('${fresh.path}/$name').writeAsString(_files('b1')[name]);
    }
    expect(await DirectoryGtfsCache(() async => Directory('${root.path}/gtfs')).read(), isNull);
  });
}
