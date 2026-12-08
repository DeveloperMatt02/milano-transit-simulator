// The web store against a real localStorage: flutter test --platform chrome (CI runs it).
@TestOn('browser')
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/data/preferences.dart';
// The same choice of store as main.dart.
import 'package:milano_transit/src/data/preferences_store.dart'
    if (dart.library.js_interop) 'package:milano_transit/src/data/preferences_store_web.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:web/web.dart' as web;

void main() {
  final storage = web.window.localStorage;
  void clear() {
    for (final key in Preferences.keys) {
      storage.removeItem(key);
    }
  }

  setUp(clear);
  tearDown(clear);

  test('the Lite app\'s entries are read and written as plain strings (F4 review M1)', () async {
    // As js/themes.js and js/i18n.js leave them.
    storage
      ..setItem('mts.theme', 'noorda-dark')
      ..setItem('mts.lang', 'it');
    final container = ProviderContainer.test(
      overrides: [preferencesProvider.overrideWithValue(await openPreferences())],
    );
    expect(container.read(themeModeProvider), ThemeMode.dark);
    expect(container.read(localeProvider), const Locale('it'));

    container.read(themeModeProvider.notifier).set(ThemeMode.light);
    container.read(localeProvider.notifier).set(const Locale('en'));
    await Future<void>.delayed(Duration.zero);
    expect((storage.getItem('mts.theme'), storage.getItem('mts.lang')), ('noorda-light', 'en'));

    container.read(localeProvider.notifier).set(null);
    await Future<void>.delayed(Duration.zero);
    expect(storage.getItem('mts.lang'), isNull);
  });
}
