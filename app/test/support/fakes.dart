import 'package:flutter/widgets.dart';
import 'package:milano_transit/src/map/geojson.dart';
import 'package:milano_transit/src/map/transit_map.dart';
import 'package:milano_transit/src/map/vehicle_feed.dart';

/// Stands in for the platform map in widget tests and records what the app sends it.
class FakeMap implements TransitMapController {
  final networks = <Json>[];
  final vehicles = <Json>[];

  /// Camera moves asked by the app: (lat, lon, zoom, offset).
  final focuses = <(double, double, double?, Offset)>[];

  /// Places ringed (null: cleared).
  final marks = <(double, double)?>[];

  /// Lines shown: (routes, stops); empty collections when cleared.
  final lines = <({Json routes, Json stops})>[];

  /// Camera fits asked by the app.
  final fits = <(GeoBounds, EdgeInsets)>[];

  /// For each focus and fit, in order: whether the camera was to fly (false: jump).
  final animated = <bool>[];

  @override
  Future<void> showLine({required Json routes, required Json stops}) async => lines.add((routes: routes, stops: stops));

  @override
  Future<void> fitBounds(GeoBounds bounds, {EdgeInsets padding = EdgeInsets.zero, bool animate = true}) async {
    fits.add((bounds, padding));
    animated.add(animate);
  }

  @override
  Future<void> showNetwork({required Json lines, required Json stations}) async => networks.add(lines);

  @override
  Future<void> setVehicles(Json collection) async => vehicles.add(collection);

  @override
  Future<void> focus(double lat, double lon, {double? zoom, Offset offset = Offset.zero, bool animate = true}) async {
    focuses.add((lat, lon, zoom, offset));
    animated.add(animate);
  }

  @override
  Future<void> markPlace(double? lat, double? lon) async => marks.add(lat == null || lon == null ? null : (lat, lon));

  /// False: the platform map never gets ready (no WebGL, or its style did not load).
  bool ready = true;

  /// Taps the map: what the platform map would report for a tap on [hit].
  void Function(MapHit hit)? tap;

  /// Reports a visible area, as the platform map does when the camera stops (or, `moving`,
  /// while it moves).
  void Function(GeoBounds bounds, {bool moving})? reportBounds;

  TransitMapBuilder get builder => ({required onReady, required onBounds, required onTap}) {
    tap = onTap;
    reportBounds = onBounds;
    return _FakeMapView(map: this, onReady: onReady, onBounds: onBounds);
  };
}

class _FakeMapView extends StatefulWidget {
  const _FakeMapView({required this.map, required this.onReady, required this.onBounds});

  final FakeMap map;
  final void Function(TransitMapController) onReady;
  final void Function(GeoBounds bounds, {bool moving}) onBounds;

  @override
  State<_FakeMapView> createState() => _FakeMapViewState();
}

class _FakeMapViewState extends State<_FakeMapView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.map.ready) return;
      widget.onReady(widget.map);
      widget.onBounds(const GeoBounds(south: 45.38, west: 9.04, north: 45.56, east: 9.32));
    });
  }

  @override
  Widget build(BuildContext context) => const ColoredBox(color: Color(0xFFE8E8E8));
}
