/// GeoJSON for the map layers, built from the core's results (pure Dart, tested without a map).
library;

import 'package:transit_core/transit_core.dart';

import '../sim/service_day.dart';

typedef Json = Map<String, dynamic>;

Json featureCollection(List<Json> features) => {'type': 'FeatureCollection', 'features': features};

/// Metro lines: one LineString per path, colour in `c`, line id in `l`.
Json metroLinesGeoJson(ServiceDay day) => featureCollection([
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
        'properties': {'c': line.color, 'l': line.id},
      },
]);

/// Metro stations: id in `id`, name in `n`.
Json metroStationsGeoJson(ServiceDay day) => featureCollection([
  for (final station in day.metroStations)
    {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': [station.lon, station.lat],
      },
      'properties': {'id': station.id, 'n': station.name},
    },
]);

/// Vehicles: colour in `c`, line in `l`, trip in `t`.
Json vehiclesGeoJson(Iterable<VehicleState> vehicles, Map<String, String> colors) => featureCollection([
  for (final v in vehicles)
    {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': [v.lon, v.lat],
      },
      'properties': {'c': colors[v.lineId] ?? '#888888', 'l': v.lineId, 't': v.tripId},
    },
]);
