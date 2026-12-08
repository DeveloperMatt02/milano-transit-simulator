/// User choices kept between runs, under the Lite app's keys and values (`localStorage`
/// `mts.theme`, `mts.lang`). The platform stores are in preferences_store.dart (Android, iOS) and
/// preferences_store_web.dart.
library;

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
