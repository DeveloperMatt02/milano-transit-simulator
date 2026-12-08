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
  external _WebGl? getContext(String contextId);
}

extension type _WebGl(JSObject _) implements JSObject {
  external _LoseContext? getExtension(String name);
}

extension type _LoseContext(JSObject _) implements JSObject {
  external void loseContext();
}

bool webGlAvailable() {
  try {
    final canvas = _document.createElement('canvas');
    final gl = canvas.getContext('webgl2') ?? canvas.getContext('webgl');
    // Browsers allow few WebGL contexts at once: the probe gives its own back at once instead
    // of holding it until it is collected (the map needs one).
    gl?.getExtension('WEBGL_lose_context')?.loseContext();
    return gl != null;
  } catch (_) {
    return false;
  }
}
