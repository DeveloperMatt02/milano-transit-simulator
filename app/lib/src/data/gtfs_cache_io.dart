import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'files.dart';
import 'gtfs_repository.dart';

/// Android and iOS: the dataset in the app's support directory.
GtfsCache? createGtfsCache() =>
    DirectoryGtfsCache(() async => Directory('${(await getApplicationSupportDirectory()).path}/gtfs'));

/// The four files in one directory. A new copy is written next to it and swapped in by renames.
class DirectoryGtfsCache implements GtfsCache {
  DirectoryGtfsCache(this._directory);

  final Future<Directory> Function() _directory;

  /// A write cut between its two renames (the app killed, the phone switched off) leaves no
  /// directory and the previous copy in `.old`: put it back (F4 review L2). `.new` is never read,
  /// because a write cut while filling it can leave a file short.
  static Future<void> _recover(Directory dir) async {
    final old = Directory('${dir.path}.old');
    if (!await dir.exists() && await old.exists()) await old.rename(dir.path);
  }

  @override
  Future<GtfsFiles?> read() async {
    final dir = await _directory();
    await _recover(dir);
    final files = [for (final name in GtfsFiles.names) File('${dir.path}/$name')];
    if (!(await Future.wait(files.map((f) => f.exists()))).every((e) => e)) return null;
    final [meta, network, timetable, shapes] = await Future.wait(files.map((f) => f.readAsString()));
    return GtfsFiles(meta: meta, network: network, timetable: timetable, shapes: shapes);
  }

  @override
  Future<void> write(GtfsFiles files) async {
    final dir = await _directory();
    await _recover(dir);
    final fresh = Directory('${dir.path}.new');
    final old = Directory('${dir.path}.old');
    if (await fresh.exists()) await fresh.delete(recursive: true);
    await fresh.create(recursive: true);
    for (final name in GtfsFiles.names) {
      await File('${fresh.path}/$name').writeAsString(files[name], flush: true);
    }
    if (await old.exists()) await old.delete(recursive: true);
    if (await dir.exists()) await dir.rename(old.path);
    await fresh.rename(dir.path);
    if (await old.exists()) await old.delete(recursive: true);
  }
}
