/// The web: the choices in `localStorage` as plain strings, written and read as the Lite app does,
/// so that from F5, with both apps on one origin, each keeps the other's choice. shared_preferences
/// would store them as JSON (`"it"`), which the Lite app does not read (F4 review M1).
library;

import 'package:web/web.dart' as web;

import 'preferences.dart';

/// Throws when the browser blocks storage: main() then keeps the choices for this run only.
Future<Preferences> openPreferences() async => LocalStoragePreferences(web.window.localStorage);

class LocalStoragePreferences implements Preferences {
  LocalStoragePreferences(this._storage);

  final web.Storage _storage;

  @override
  String? get(String key) {
    try {
      return _storage.getItem(key);
    } on Object {
      return null;
    }
  }

  /// A full or blocked storage keeps the choice for this run only, as in the Lite app.
  @override
  Future<void> set(String key, String? value) async {
    try {
      if (value == null) {
        _storage.removeItem(key);
      } else {
        _storage.setItem(key, value);
      }
    } on Object {
      // storage unavailable
    }
  }
}
