import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import '../theme/noorda.dart';
import 'geojson.dart';
import 'transit_map.dart';
import 'vehicle_feed.dart';

const _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

/// [TransitMapController] on maplibre_gl 0.27 (ADR 0005). The base map style and the paint
/// colours follow the theme: a theme change recreates the map where the camera was.
class MapLibreTransitMap extends StatefulWidget {
  const MapLibreTransitMap({super.key, required this.onReady, required this.onBounds});

  final void Function(TransitMapController controller) onReady;
  final void Function(GeoBounds bounds) onBounds;

  @override
  State<MapLibreTransitMap> createState() => _MapLibreTransitMapState();
}

class _MapLibreTransitMapState extends State<MapLibreTransitMap> implements TransitMapController {
  MapLibreMapController? _map;
  bool _layersAdded = false;
  CameraPosition _camera = const CameraPosition(target: LatLng(milanLat, milanLon), zoom: 11.5);
  late TransitPalette _palette;

  @override
  Widget build(BuildContext context) {
    _palette = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    return MapLibreMap(
      key: ValueKey(_palette.mapStyle),
      styleString: _palette.mapStyle,
      initialCameraPosition: _camera,
      minMaxZoomPreference: const MinMaxZoomPreference(9, 18),
      compassEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      trackCameraPosition: true,
      onMapCreated: (controller) {
        _map = controller;
        _layersAdded = false;
      },
      onStyleLoadedCallback: _onStyleLoaded,
      onCameraIdle: _onCameraIdle,
    );
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null) return;
    // A style (re)load drops our sources and layers: add them again with this theme's colours.
    _layersAdded = false;
    final p = _palette;
    await map.addGeoJsonSource('metro-lines', _empty);
    await map.addGeoJsonSource('metro-stations', _empty);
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
    await map.addCircleLayer(
      'vehicles',
      'vehicles',
      CircleLayerProperties(
        circleColor: ['get', 'c'],
        circleRadius: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          10,
          3.5,
          15,
          7,
        ],
        circleStrokeColor: cssHex(p.vehicleRing),
        circleStrokeWidth: 1.5,
      ),
      enableInteraction: false,
    );
    _layersAdded = true;
    if (!mounted) return;
    widget.onReady(this);
    await _reportBounds();
  }

  Future<void> _onCameraIdle() async {
    final camera = _map?.cameraPosition;
    if (camera != null) _camera = camera;
    await _reportBounds();
  }

  Future<void> _reportBounds() async {
    final map = _map;
    if (map == null) return;
    final region = await map.getVisibleRegion();
    widget.onBounds(
      GeoBounds(
        south: region.southwest.latitude,
        west: region.southwest.longitude,
        north: region.northeast.latitude,
        east: region.northeast.longitude,
      ),
    );
  }

  @override
  Future<void> showNetwork({required Json lines, required Json stations}) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    await map.setGeoJsonSource('metro-lines', lines);
    await map.setGeoJsonSource('metro-stations', stations);
  }

  @override
  Future<void> setVehicles(Json vehicles) async {
    final map = _map;
    if (map == null || !_layersAdded) return;
    await map.setGeoJsonSource('vehicles', vehicles);
  }
}
