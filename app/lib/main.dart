import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';

void main() {
  // The bundled fonts are under the SIL Open Font License: list it with the other licences.
  LicenseRegistry.addLicense(() async* {
    for (final (family, file) in const [('Archivo', 'Archivo-OFL.txt'), ('IBM Plex Mono', 'IBMPlexMono-OFL.txt')]) {
      yield LicenseEntryWithLineBreaks([family], await rootBundle.loadString('assets/fonts/$file'));
    }
  });
  runApp(const ProviderScope(child: MilanoTransitApp()));
}
