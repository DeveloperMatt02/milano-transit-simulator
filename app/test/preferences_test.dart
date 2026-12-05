import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/data/preferences.dart';
import 'package:milano_transit/src/state/providers.dart';

ProviderContainer _container(MemoryPreferences prefs) =>
    ProviderContainer.test(overrides: [preferencesProvider.overrideWithValue(prefs)]);

void main() {
  test('saved choices are read with the Lite app values; nothing saved: Automatic and the system', () {
    expect(_container(MemoryPreferences()).read(themeModeProvider), ThemeMode.system);
    expect(_container(MemoryPreferences()).read(localeProvider), isNull);
    final saved = MemoryPreferences({'mts.theme': 'noorda-dark', 'mts.lang': 'it'});
    expect(_container(saved).read(themeModeProvider), ThemeMode.dark);
    expect(_container(saved).read(localeProvider), const Locale('it'));
  });

  test('unknown saved values are ignored (Fiord stays in the Lite app)', () {
    final saved = MemoryPreferences({'mts.theme': 'fiord', 'mts.lang': 'de'});
    expect(_container(saved).read(themeModeProvider), ThemeMode.system);
    expect(_container(saved).read(localeProvider), isNull);
  });

  test('choices are saved; the device language forgets the key', () async {
    final prefs = MemoryPreferences();
    final container = _container(prefs);
    container.read(themeModeProvider.notifier).set(ThemeMode.light);
    container.read(localeProvider.notifier).set(const Locale('en'));
    await Future<void>.delayed(Duration.zero);
    expect((prefs.get(Preferences.themeKey), prefs.get(Preferences.languageKey)), ('noorda-light', 'en'));
    container.read(localeProvider.notifier).set(null);
    await Future<void>.delayed(Duration.zero);
    expect(prefs.get(Preferences.languageKey), isNull);
  });
}
