/// GeoJSON for the map layers, built from the core's results (pure Dart, tested without a map).
library;

import 'package:transit_core/transit_core.dart';

import '../sim/service_day.dart';
import '../theme/noorda.dart';

typedef Json = Map<String, dynamic>;

Json featureCollection(List<Json> features) => {'type': 'FeatureCollection', 'features': features};

/// Metro lines: one LineString per path, colour in `c`, line id in `l`.
Json metroLinesGeoJson(ServiceDay day, TransitPalette palette) => featureCollection([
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
        'properties': {'c': cssHex(palette.lineColor(line.id, TransitMode.metro)), 'l': line.id},
      },
]);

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

/// Vehicles: colour in `c`, line in `l`, trip in `t`, `s` true for the tracked one.
Json vehiclesGeoJson(Iterable<VehicleState> vehicles, TransitPalette palette, {String? tracked}) => featureCollection([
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
      },
    },
]);
