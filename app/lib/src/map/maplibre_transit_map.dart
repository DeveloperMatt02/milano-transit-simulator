import 'package:flutter/widgets.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

import 'geojson.dart';
import 'transit_map.dart';
import 'vehicle_feed.dart';

/// OpenFreeMap Positron, the base map of the Lite app's light theme (themes come later in F4).
const _baseStyle = 'https://tiles.openfreemap.org/styles/positron';

const _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

/// [TransitMapController] on maplibre_gl 0.27 (ADR 0005).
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

  @override
  Widget build(BuildContext context) => MapLibreMap(
    styleString: _baseStyle,
    initialCameraPosition: const CameraPosition(target: LatLng(milanLat, milanLon), zoom: 11.5),
    minMaxZoomPreference: const MinMaxZoomPreference(9, 18),
    compassEnabled: false,
    rotateGesturesEnabled: false,
    tiltGesturesEnabled: false,
    trackCameraPosition: true,
    onMapCreated: (controller) => _map = controller,
    onStyleLoadedCallback: _onStyleLoaded,
    onCameraIdle: _reportBounds,
  );

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null) return;
    // A style reload drops our sources and layers: add them again.
    _layersAdded = false;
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
      const CircleLayerProperties(
        circleColor: '#FFFFFF',
        circleRadius: [
          Expressions.interpolate,
          ['linear'],
          [Expressions.zoom],
          11,
          2,
          15,
          5,
        ],
        circleStrokeColor: '#3A3A3A',
        circleStrokeWidth: 1.2,
      ),
      minzoom: 11,
      enableInteraction: false,
    );
    await map.addCircleLayer(
      'vehicles',
      'vehicles',
      const CircleLayerProperties(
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
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 1.5,
      ),
      enableInteraction: false,
    );
    _layersAdded = true;
    if (!mounted) return;
    widget.onReady(this);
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
