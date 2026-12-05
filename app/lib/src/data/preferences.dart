/// User choices kept between runs (Lite app: localStorage `mts.theme`, `mts.lang`).
library;

import 'package:shared_preferences/shared_preferences.dart';

abstract interface class Preferences {
  static const themeKey = 'mts.theme';
  static const languageKey = 'mts.lang';
  static const keys = {themeKey, languageKey};

  String? get(String key);

  /// Saves [value], or forgets the key when it is null.
  Future<void> set(String key, String? value);
}

/// For tests and before the platform store is ready.
class MemoryPreferences implements Preferences {
  MemoryPreferences([Map<String, String>? values]) : _values = {...?values};

  final Map<String, String> _values;

  @override
  String? get(String key) => _values[key];

  @override
  Future<void> set(String key, String? value) async => value == null ? _values.remove(key) : _values[key] = value;
}

/// The platform store (SharedPreferences, localStorage on the web), read once at start-up.
class SharedPreferencesStore implements Preferences {
  SharedPreferencesStore._(this._prefs);

  final SharedPreferencesWithCache _prefs;

  static Future<SharedPreferencesStore> open() async => SharedPreferencesStore._(
    await SharedPreferencesWithCache.create(
      cacheOptions: const SharedPreferencesWithCacheOptions(allowList: Preferences.keys),
    ),
  );

  @override
  String? get(String key) => _prefs.getString(key);

  @override
  Future<void> set(String key, String? value) => value == null ? _prefs.remove(key) : _prefs.setString(key, value);
}
