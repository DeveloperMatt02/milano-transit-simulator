/// Whether this browser can create a WebGL context, which MapLibre GL JS needs for the map.
/// Without one (WebGL turned off, a blocklisted GPU, some privacy settings) the app shows a
/// message instead of the map.
library;

import 'dart:js_interop';

@JS('document')
external _Document get _document;

extension type _Document(JSObject _) implements JSObject {
  external _Canvas createElement(String tag);
}

extension type _Canvas(JSObject _) implements JSObject {
  external JSObject? getContext(String contextId);
}

bool webGlAvailable() {
  try {
    final canvas = _document.createElement('canvas');
    return canvas.getContext('webgl2') != null || canvas.getContext('webgl') != null;
  } catch (_) {
    return false;
  }
}
