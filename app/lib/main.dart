import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/data/preferences.dart';
import 'src/data/preferences_store.dart' if (dart.library.js_interop) 'src/data/preferences_store_web.dart';
import 'src/state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The bundled fonts are under the SIL Open Font License: list it with the other licences.
  LicenseRegistry.addLicense(() async* {
    for (final (family, file) in const [('Archivo', 'Archivo-OFL.txt'), ('IBM Plex Mono', 'IBMPlexMono-OFL.txt')]) {
      yield LicenseEntryWithLineBreaks([family], await rootBundle.loadString('assets/fonts/$file'));
    }
  });
  // Saved theme and language before the first frame (no flash of the default theme). Without a
  // store (private browsing, storage errors) the choices last for this run only.
  Preferences preferences;
  try {
    preferences = await openPreferences();
  } on Object {
    preferences = MemoryPreferences();
  }
  runApp(
    ProviderScope(overrides: [preferencesProvider.overrideWithValue(preferences)], child: const MilanoTransitApp()),
  );
}
