import 'dart:async';
import 'dart:math' show Point, max;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../theme/noorda.dart';
import 'camera_math.dart';
import 'geojson.dart';
import 'map_style.dart';
import 'transit_map.dart';
import 'vehicle_feed.dart';

const _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

/// [TransitMapController] on maplibre_gl 0.27 (ADR 0005). The base map style and the paint
/// colours follow the theme: a theme change recreates the map where the camera was, and so does
/// the switch to a plain style when OpenFreeMap's does not load ([MapStyleFallback]).
class MapLibreTransitMap extends StatefulWidget {
  const MapLibreTransitMap({super.key, required this.onReady, required this.onBounds, required this.onTap});

  final void Function(TransitMapController controller) onReady;
  final void Function(GeoBounds bounds, {bool moving}) onBounds;
  final void Function(MapHit hit) onTap;

  @override
  State<MapLibreTransitMap> createState() => _MapLibreTransitMapState();
}

class _MapLibreTransitMapState extends State<MapLibreTransitMap> implements TransitMapController {
  MapLibreMapController? _map;
  bool _layersAdded = false;
  CameraPosition _camera = const CameraPosition(target: LatLng(milanLat, milanLon), zoom: 11.5);

  /// While the camera moves, the visible area is reported at most every [_moveReportEvery].
  static const _moveReportEvery = Duration(milliseconds: 250);
  final Stopwatch _sinceMoveReport = Stopwatch();
  bool _reporting = false;
  late TransitPalette _palette;

  @override
  Widget build(BuildContext context) {
    _palette = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    // OpenFreeMap's style, or a plain one when it does not load (offline): the map is created
    // again, where the camera was, and gets the app's layers as after a theme switch.
    return MapStyleFallback(
      remote: _palette.mapStyle,
      plain: plainMapStyle(_palette),
      builder: (context, style, created, loaded) => MapLibreMap(
        key: ValueKey(style),
        styleString: style,
        initialCameraPosition: _camera,
        minMaxZoomPreference: const MinMaxZoomPreference(9, 18),
        compassEnabled: false,
        rotateGesturesEnabled: false,
        tiltGesturesEnabled: false,
        trackCameraPosition: true,
        onMapCreated: (controller) {
          _map = controller;
          _layersAdded = false;
          created();
        },
        onStyleLoadedCallback: () {
          loaded();
          unawaited(_onStyleLoaded());
        },
        onCameraMove: _onCameraMove,
        onCameraIdle: _onCameraIdle,
        onMapClick: _onMapClick,
      ),
    );
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null) return;
    // A style (re)load drops our sources and layers: add them again with this theme's colours.
    _layersAdded = false;
    // A theme switch builds a new map (and controller) while this one may still be adding its
    // layers; the screen may close too. A stale load must not mark the new map ready.
    bool stale() => !mounted || !identical(_map, map);
    try {
      await _addLayers(map, _palette);
    } on Object {
      if (stale()) return;
      rethrow;
    }
    if (stale()) return;
    _layersAdded = true;
    widget.onReady(this);
    await _reportBounds();
  }

  /// The app's sources and layers, empty until the screen pushes data.
  static Future<void> _addLayers(MapLibreMapController map, TransitPalette p) async {
    await map.addGeoJsonSource('metro-lines', _empty);
    await map.addGeoJsonSource('metro-stations', _empty);
    await map.addGeoJsonSource('line-routes', _empty);
    await map.addGeoJsonSource('line-stops', _empty);
    await map.addGeoJsonSource('selected-place', _empty);
    await map.addGeoJsonSource('vehicles', _empty);
    await map.addLineLayer(
      'metro-lines',
      'metro-lines',
      const LineLayerProperties(
        lineColor: ['get', 'c'],
        lineWidth: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          10,
          2.5,
          15,
          7,
        ],
        lineOpacity: ['get', 'o'],
        lineCap: 'round',
        lineJoin: 'round',
      ),
      enableInteraction: false,
    );
    await map.addCircleLayer(
      'metro-stations',
      'metro-stations',
      CircleLayerProperties(
        circleColor: cssHex(p.stationCore),
        circleRadius: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          11,
          [
            'case',
            ['get', 'x'],
            3,
            2,
          ],
          15,
          [
            'case',
            ['get', 'x'],
            7,
            5,
          ],
        ],
        circleStrokeColor: ['get', 'c'],
        circleStrokeWidth: [
          'case',
          ['get', 'x'],
          2,
          1.5,
        ],
      ),
      minzoom: 11,
      enableInteraction: false,
    );
    // The line shown from the lines list, above the metro network: its routes, then its stops
    // (tappable, as metro stations).
    await map.addLineLayer(
      'line-routes',
      'line-routes',
      const LineLayerProperties(
        lineColor: ['get', 'c'],
        lineWidth: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          10,
          3,
          15,
          8,
        ],
        lineCap: 'round',
        lineJoin: 'round',
      ),
      enableInteraction: false,
    );
    await map.addCircleLayer(
      'line-stops',
      'line-stops',
      CircleLayerProperties(
        circleColor: cssHex(p.stationCore),
        circleRadius: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          11,
          2,
          15,
          5,
        ],
        circleStrokeColor: ['get', 'c'],
        circleStrokeWidth: 1.5,
      ),
      minzoom: 11,
      enableInteraction: false,
    );
    await map.addCircleLayer(
      'selected-place',
      'selected-place',
      CircleLayerProperties(
        circleColor: 'rgba(0, 0, 0, 0)',
        circleRadius: 13,
        circleStrokeColor: cssHex(p.accent),
        circleStrokeWidth: 3,
      ),
      enableInteraction: false,
    );
    await map.addCircleLayer(
      'vehicles',
      'vehicles',
      CircleLayerProperties(
        circleColor: ['get', 'c'],
        circleOpacity: ['get', 'o'],
        circleStrokeOpacity: ['get', 'o'],
        // The tracked vehicle (`s`) is drawn larger, with a ring in the text colour.
        circleRadius: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          10,
          [
            'case',
            ['get', 's'],
            7,
            3.5,
          ],
          15,
          [
            'case',
            ['get', 's'],
            11,
            7,
          ],
        ],
        circleStrokeColor: [
          'case',
          ['get', 's'],
          cssHex(p.fg),
          cssHex(p.vehicleRing),
        ],
        circleStrokeWidth: [
          'case',
          ['get', 's'],
          3,
          1.5,
        ],
      ),
      enableInteraction: false,
    );
  }

  /// Stations are a few pixels wide: a tap counts within a 48 dp square around the finger
  /// (Material's minimum target). Android reports and queries in physical pixels, the web and
  /// iOS in logical ones.
  Future<void> _onMapClick(Point<double> point, LatLng at) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final side = 48 * (android ? MediaQuery.devicePixelRatioOf(context) : 1.0);
    final rect = Rect.fromCenter(center: Offset(point.x, point.y), width: side, height: side);
    final List<dynamic> features;
    try {
      features = await map.queryRenderedFeaturesInRect(rect, const ['vehicles', 'line-stops', 'metro-stations'], null);
    } on Object {
      if (mounted && identical(_map, map)) widget.onTap(const NothingHit());
      return;
    }
    if (!mounted || !identical(_map, map)) return; // closed, or a new map, while asking
    // Vehicles carry their trip in `t`, stations and stops their place in `id` (geojson.dart).
    final places = <String>[];
    final trips = <String>[];
    for (final feature in features) {
      final properties = feature is Map ? feature['properties'] : null;
      if (properties is! Map) continue;
      if (properties['t'] case final String trip) {
        trips.add(trip);
      } else if (properties['id'] case final String place) {
        places.add(place);
      }
    }
    widget.onTap(
      places.isEmpty && trips.isEmpty
          ? const NothingHit()
          : FeatureHit(placeIds: places, tripIds: trips, lat: at.latitude, lon: at.longitude),
    );
  }

  void _onCameraMove(CameraPosition _) {
    if (_reporting || (_sinceMoveReport.isRunning && _sinceMoveReport.elapsed < _moveReportEvery)) return;
    _sinceMoveReport
      ..reset()
      ..start();
    unawaited(_reportBounds(moving: true));
  }

  Future<void> _onCameraIdle() async {
    final camera = _map?.cameraPosition;
    if (camera != null) _camera = camera;
    _sinceMoveReport
      ..stop()
      ..reset();
    await _reportBounds();
  }

  Future<void> _reportBounds({bool moving = false}) async {
    final map = _map;
    if (map == null) return;
    _reporting = true;
    try {
      final region = await map.getVisibleRegion();
      if (!mounted || !identical(_map, map)) return; // closed, or a new map, while asking
      widget.onBounds(
        GeoBounds(
          south: region.southwest.latitude,
          west: region.southwest.longitude,
          north: region.northeast.latitude,
          east: region.northeast.longitude,
        ),
        moving: moving,
      );
    } on Object {
      // Called without waiting while the camera moves: an error here would go unhandled. The
      // area is reported again when the camera stops.
    } finally {
      _reporting = false;
    }
  }

  @override
  Future<void> showNetwork({required Json lines, required Json stations}) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    await map.setGeoJsonSource('metro-lines', lines);
    await map.setGeoJsonSource('metro-stations', stations);
  }

  @override
  Future<void> focus(double lat, double lon, {double? zoom, Offset offset = Offset.zero, bool animate = true}) async {
    final map = _map;
    if (map == null) return;
    final current = map.cameraPosition?.zoom ?? _camera.zoom;
    final z = zoom == null ? current : max(zoom, current);
    final (centreLat, centreLon) = centreShowingAt(lat, lon, z, offset);
    await _move(map, CameraUpdate.newLatLngZoom(LatLng(centreLat, centreLon), z), animate: animate);
  }

  /// A 600 ms flight, or a jump under reduced motion.
  static Future<void> _move(MapLibreMapController map, CameraUpdate update, {required bool animate}) async {
    if (animate) {
      await map.animateCamera(update, duration: const Duration(milliseconds: 600));
    } else {
      await map.moveCamera(update);
    }
  }

  @override
  Future<void> markPlace(double? lat, double? lon) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    await map.setGeoJsonSource(
      'selected-place',
      lat == null || lon == null
          ? _empty
          : featureCollection([
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [lon, lat],
                },
                'properties': <String, Object>{},
              },
            ]),
    );
  }

  @override
  Future<void> showLine({required Json routes, required Json stops}) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    await map.setGeoJsonSource('line-routes', routes);
    await map.setGeoJsonSource('line-stops', stops);
  }

  @override
  Future<void> fitBounds(GeoBounds bounds, {EdgeInsets padding = EdgeInsets.zero, bool animate = true}) async {
    final map = _map;
    if (map == null) return;
    await _move(
      map,
      CameraUpdate.newLatLngBounds(
        LatLngBounds(southwest: LatLng(bounds.south, bounds.west), northeast: LatLng(bounds.north, bounds.east)),
        left: padding.left,
        top: padding.top,
        right: padding.right,
        bottom: padding.bottom,
      ),
      animate: animate,
    );
  }

  @override
  Future<void> setVehicles(Json vehicles) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    await map.setGeoJsonSource('vehicles', vehicles);
  }
}
