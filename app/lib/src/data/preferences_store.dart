/// Android and iOS: the choices in SharedPreferences. The web uses preferences_store_web.dart.
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'preferences.dart';

/// The platform store, read once at start-up.
Future<Preferences> openPreferences() => SharedPreferencesStore.open();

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
