/// The base map style, and a plain one bundled with the app for when OpenFreeMap cannot be
/// reached (F4 Gemini review #7): offline, the remote style never loads and the map would stay
/// empty, without the metro network or the vehicles drawn over it.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../theme/noorda.dart';

/// A style with only a background in the theme's colour. The app's own layers are lines and
/// circles, so it needs no glyphs, sprite or tiles.
String plainMapStyle(TransitPalette p) => jsonEncode({
  'version': 8,
  'name': 'plain',
  'sources': <String, Object>{},
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': cssHex(p.surface2)},
    },
  ],
});

/// Builds the map with [remote], or with [plain] when the map was created but [remote] had not
/// loaded [timeout] later. MapLibre may serve a remote style from its own cache without
/// network, so the app waits for the load instead of probing the network. A new [remote] (the
/// theme changed) is tried again.
class MapStyleFallback extends StatefulWidget {
  const MapStyleFallback({
    super.key,
    required this.remote,
    required this.plain,
    required this.builder,
    this.timeout = const Duration(seconds: 10),
  });

  final String remote;
  final String plain;
  final Duration timeout;

  /// The map for [style]: it calls [created] once the map exists and [loaded] once its style has
  /// loaded.
  final Widget Function(BuildContext context, String style, VoidCallback created, VoidCallback loaded) builder;

  @override
  State<MapStyleFallback> createState() => _MapStyleFallbackState();
}

class _MapStyleFallbackState extends State<MapStyleFallback> {
  /// The remote style that did not load in time.
  String? _failed;
  Timer? _timer;

  /// The style [_timer] waits for.
  String? _waitingFor;

  void _created(String style) {
    if (style != widget.remote) return; // the plain one, or a map replaced since
    _timer?.cancel();
    _waitingFor = style;
    _timer = Timer(widget.timeout, () {
      if (mounted) setState(() => _failed = style); // a new remote cancels the wait
    });
  }

  void _loaded(String style) {
    if (style != _waitingFor) return; // a replaced map loading late
    _timer?.cancel();
    _timer = _waitingFor = null;
  }

  @override
  void didUpdateWidget(MapStyleFallback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remote != widget.remote) {
      _timer?.cancel();
      _timer = _waitingFor = null; // the new map starts its own wait when created
      _failed = null; // and a style that failed before is tried again
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = _failed == widget.remote ? widget.plain : widget.remote;
    return widget.builder(context, style, () => _created(style), () => _loaded(style));
  }
}
