// Copies the synthetic-timetable data of the Lite app (js/data/*.js) into the app's assets as
// JSON, so that js/data stays the single source of truth. CI runs it with --check.
//
//   dart run tool/sync_synthetic_data.dart [--check]      (from app/)
import 'dart:convert';
import 'dart:io';

import 'package:transit_core/transit_core.dart';

/// js/data file -> asset file (app/assets/data).
const files = {
  'metro-network.js': 'metro_network.json',
  'metro-frequencies.js': 'metro_frequencies.json',
  'surface-network.js': 'surface_network.json',
};

void main(List<String> args) {
  final check = args.contains('--check');
  final appDir = Platform.script.resolve('..');
  final stale = <String>[];
  for (final MapEntry(key: source, value: asset) in files.entries) {
    final text = File.fromUri(appDir.resolve('../js/data/$source')).readAsStringSync();
    // Same key order as the source file: the core relies on it for parity with the JS engine.
    final json = '${jsonEncode(decodeJsData(text))}\n';
    final out = File.fromUri(appDir.resolve('assets/data/$asset'));
    if (check) {
      if (!out.existsSync() || out.readAsStringSync() != json) stale.add(asset);
    } else {
      out.writeAsStringSync(json);
      stdout.writeln('${out.path}: ${(json.length / 1024).toStringAsFixed(0)} KB');
    }
  }
  if (stale.isNotEmpty) {
    stderr.writeln('Out of date with js/data: ${stale.join(', ')}. Run: dart run tool/sync_synthetic_data.dart');
    exitCode = 1;
  }
}
