import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the bundled fonts and the Material icons, so goldens show real glyphs instead of the
/// test font's boxes.
Future<void> loadAppFonts() async {
  Future<ByteData> read(String file) async => ByteData.sublistView(await File('assets/fonts/$file').readAsBytes());
  await (FontLoader('Archivo')..addFont(read('Archivo-Variable.ttf'))).load();
  await (FontLoader('IBMPlexMono')
        ..addFont(read('IBMPlexMono-Regular.ttf'))
        ..addFont(read('IBMPlexMono-SemiBold.ttf')))
      .load();
  // flutter_tester runs from <flutter>/bin/cache/artifacts/engine/...: the SDK ships the icon font.
  final root = Platform.environment['FLUTTER_ROOT'] ?? Platform.resolvedExecutable.split('/bin/cache/').first;
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (!icons.existsSync()) throw StateError('Material icons font not found at ${icons.path}');
  await (FontLoader('MaterialIcons')..addFont(icons.readAsBytes().then(ByteData.sublistView))).load();
}
