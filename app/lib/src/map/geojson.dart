/// GeoJSON for the map layers, built from the core's results (pure Dart, tested without a map).
library;

import 'package:transit_core/transit_core.dart';

import '../sim/service_day.dart';
import '../theme/noorda.dart';
import 'vehicle_feed.dart';

typedef Json = Map<String, dynamic>;

Json featureCollection(List<Json> features) => {'type': 'FeatureCollection', 'features': features};

/// Metro lines: one LineString per path, colour in `c`, line id in `l`, opacity in `o` (the
/// network fades while another line is shown on the map, as the Lite app's highlight).
Json metroLinesGeoJson(ServiceDay day, TransitPalette palette, {String? highlight}) => featureCollection([
  for (final line in day.metroLines)
    for (final path in line.paths)
      {
        'type': 'Feature',
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final (lat, lon) in path) [lon, lat],
          ],
        },
        'properties': {
          'c': cssHex(palette.lineColor(line.id, TransitMode.metro)),
          'l': line.id,
          'o': highlight == null || highlight == line.id ? 1.0 : 0.3,
        },
      },
]);

/// The line shown on the map: its major routes stop to stop (GTFS shapes along the streets
/// are F6), colour in `c`; and its stops with their place in `id` and name in `n`, as metro
/// stations, so a tap opens their board.
({Json routes, Json stops}) shownLineGeoJson(ServiceDay day, String lineId, TransitPalette palette) {
  final routes = lineRoutesOf(day, lineId);
  final mode = day.line(lineId)?.mode ?? day.lineModes[lineId] ?? TransitMode.bus;
  final colour = cssHex(palette.lineColor(lineId, mode));
  final places = day.engine.places;
  final seen = <String>{};
  return (
    routes: featureCollection([
      for (final pattern in routes.major)
        {
          'type': 'Feature',
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              for (final id in pattern.stopIds)
                if (places[id] case final place?) [place.lon, place.lat],
            ],
          },
          'properties': {'c': colour, 'l': lineId},
        },
    ]),
    stops: featureCollection([
      for (final pattern in routes.major)
        for (final id in pattern.stopIds)
          if (seen.add(id))
            if (places[id] case final place?)
              {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [place.lon, place.lat],
                },
                'properties': {'id': id, 'n': place.name, 'c': colour},
              },
    ]),
  );
}

/// The area of the line's major routes, to fit the camera to it; null without trips today.
GeoBounds? shownLineBounds(ServiceDay day, String lineId) {
  final places = day.engine.places;
  double? south, west, north, east;
  for (final pattern in lineRoutesOf(day, lineId).major) {
    for (final id in pattern.stopIds) {
      final place = places[id];
      if (place == null) continue;
      south = south == null || place.lat < south ? place.lat : south;
      north = north == null || place.lat > north ? place.lat : north;
      west = west == null || place.lon < west ? place.lon : west;
      east = east == null || place.lon > east ? place.lon : east;
    }
  }
  return south == null ? null : GeoBounds(south: south, west: west!, north: north!, east: east!);
}

/// Metro stations: id in `id`, name in `n`, ring colour in `c` (the line's, or the interchange
/// ring), interchange flag in `x`.
Json metroStationsGeoJson(ServiceDay day, TransitPalette palette) => featureCollection([
  for (final station in day.metroStations)
    {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': [station.place.lon, station.place.lat],
      },
      'properties': {
        'id': station.place.id,
        'n': station.place.name,
        'c': cssHex(
          station.isInterchange ? palette.interchangeRing : palette.lineColor(station.lines.first, TransitMode.metro),
        ),
        'x': station.isInterchange,
      },
    },
]);

/// Vehicles: colour in `c`, line in `l`, trip in `t`, `s` true for the tracked one, opacity in
/// `o`.
Json vehiclesGeoJson(Iterable<VehicleState> vehicles, TransitPalette palette, {String? tracked, String? highlight}) =>
    featureCollection([
      for (final v in vehicles)
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [v.lon, v.lat],
          },
          'properties': {
            'c': cssHex(palette.lineColor(v.lineId, v.trip.mode)),
            'l': v.lineId,
            't': v.tripId,
            's': v.tripId == tracked,
            // Opacity: with a line shown, the vehicles of other lines fade as the metro lines do.
            'o': highlight == null || v.lineId == highlight || v.tripId == tracked ? 1.0 : 0.35,
          },
        },
    ]);
