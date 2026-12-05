import 'dart:io';

import 'package:flutter/services.dart';

/// Loads the bundled fonts, so goldens show real glyphs instead of the test font's boxes.
Future<void> loadAppFonts() async {
  Future<ByteData> read(String file) async => ByteData.sublistView(await File('assets/fonts/$file').readAsBytes());
  await (FontLoader('Archivo')..addFont(read('Archivo-Variable.ttf'))).load();
  await (FontLoader('IBMPlexMono')
        ..addFont(read('IBMPlexMono-Regular.ttf'))
        ..addFont(read('IBMPlexMono-SemiBold.ttf')))
      .load();
}
