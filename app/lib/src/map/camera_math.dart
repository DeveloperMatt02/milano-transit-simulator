/// Camera arithmetic for following a vehicle under the panels (pure Dart, unit-tested).
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart' show EdgeInsets, Offset, Size;

import 'vehicle_feed.dart';

/// Degrees of longitude per logical pixel at [zoom] (MapLibre's 512-pixel tiles).
double lonPerPixel(double zoom) => 360 / (512 * math.pow(2, zoom));

/// The map centre that puts ([lat], [lon]) at [offset] pixels from the centre of the map view
/// (positive x to the right, positive y downwards), at [zoom]. Small offsets: the latitude scale
/// is taken at [lat].
(double, double) centreShowingAt(double lat, double lon, double zoom, Offset offset) {
  final dLon = lonPerPixel(zoom);
  final dLat = dLon * math.cos(lat * math.pi / 180);
  return (lat + offset.dy * dLat, lon - offset.dx * dLon);
}

/// The part of [bounds] not covered by panels along the edges of a map view of [size].
GeoBounds uncovered(GeoBounds bounds, Size size, EdgeInsets covered) {
  final latPerPx = (bounds.north - bounds.south) / size.height;
  final lonPerPx = (bounds.east - bounds.west) / size.width;
  return GeoBounds(
    south: bounds.south + covered.bottom * latPerPx,
    west: bounds.west + covered.left * lonPerPx,
    north: bounds.north - covered.top * latPerPx,
    east: bounds.east - covered.right * lonPerPx,
  );
}

/// Offset of the centre of the uncovered area from the centre of the map view.
Offset uncoveredCentreOffset(EdgeInsets covered) =>
    Offset((covered.left - covered.right) / 2, (covered.top - covered.bottom) / 2);
