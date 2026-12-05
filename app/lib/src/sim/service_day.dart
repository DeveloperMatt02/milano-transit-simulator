/// Everything the app needs for one service day, built off the UI thread (F3 review L3).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:transit_core/transit_core.dart';

import '../data/files.dart';

class DayRequest {
  const DayRequest({required this.date, required this.synthetic, this.gtfs});

  final CivilDate date;
  final SyntheticFiles synthetic;
  final GtfsFiles? gtfs;
}

/// A metro line as drawn on the map: its paths with the coordinates the engine uses.
class MetroLineShape {
  const MetroLineShape({required this.id, required this.color, required this.paths});

  final String id;

  /// `#RRGGBB`.
  final String color;

  /// One list of (lat, lon) per path (trunk and branches).
  final List<List<(double, double)>> paths;
}

class ServiceDay {
  const ServiceDay({
    required this.date,
    required this.schedule,
    required this.engine,
    required this.metroLines,
    required this.metroStations,
    required this.lineColors,
    required this.buildTime,
    this.feedVersion,
    this.gtfsError,
  });

  final CivilDate date;
  final DailySchedule schedule;
  final TransitEngine engine;
  final List<MetroLineShape> metroLines;

  /// Metro stations with the coordinates the engine uses.
  final List<Place> metroStations;

  /// Line id -> `#RRGGBB`.
  final Map<String, String> lineColors;

  /// GTFS release (`426`), when a dataset was loaded.
  final String? feedVersion;

  /// Why the GTFS dataset could not be read (the day then uses the estimated timetable).
  final String? gtfsError;

  /// Parsing, composing and indexing, measured where it ran.
  final Duration buildTime;

  bool get gtfsLoaded => feedVersion != null;
}

/// Mode colours for lines without one (Lite app: tram orange, trolleybus green, bus blue).
const _modeColors = {
  TransitMode.metro: '#888888',
  TransitMode.tram: '#F28C28',
  TransitMode.trolleybus: '#2E9E4F',
  TransitMode.bus: '#1C6DD0',
};

Map<String, dynamic> _json(String text) => jsonDecode(text) as Map<String, dynamic>;

/// Builds a [ServiceDay]; pure, so it can run in an isolate ([buildServiceDayInBackground]).
/// A GTFS dataset that does not parse is reported and left out: every line is then estimated.
ServiceDay buildServiceDay(DayRequest request) {
  final watch = Stopwatch()..start();
  final metro = MetroNetwork.fromJson(_json(request.synthetic.metroNetwork));
  final surface = SurfaceNetwork.fromJson(_json(request.synthetic.surfaceNetwork));
  final scheduler = SyntheticScheduler(
    metro,
    frequencies: metroFrequenciesFromJson(_json(request.synthetic.metroFrequencies)),
    surface: surface,
  );

  GtfsDataset? dataset;
  String? gtfsError;
  final files = request.gtfs;
  if (files != null) {
    try {
      dataset = GtfsDataset.fromJson(
        network: _json(files.network),
        timetable: _json(files.timetable),
        shapes: _json(files.shapes),
        meta: _json(files.meta),
      );
    } on Object catch (error) {
      gtfsError = '$error';
    }
  }

  final composer = ScheduleComposer(synthetic: scheduler, gtfs: dataset);
  final schedule = composer.compose(request.date);
  final places = composer.places();
  final engine = TransitEngine(schedule.trips, places);

  final colors = <String, String>{
    for (final line in surface.lines.values) canonicalLineId(line.id): line.color,
    for (final line in metro.lines.values) line.id: line.color,
  };
  for (final trip in schedule.trips) {
    colors.putIfAbsent(trip.lineId, () => _modeColors[trip.mode]!);
  }

  (double, double)? at(String id) {
    final place = places[id];
    return place == null ? null : (place.lat, place.lon);
  }

  // ADR 0006: a line missing from a valid feed is not shown, so it is not drawn either.
  final drawn = [
    for (final line in metro.lines.values)
      if (schedule.sources[line.id] != TimetableSource.none) line,
  ];
  final drawnIds = {for (final line in drawn) line.id};
  final feed = dataset?.meta['feed'];
  return ServiceDay(
    date: request.date,
    schedule: schedule,
    engine: engine,
    metroLines: [
      for (final line in drawn)
        MetroLineShape(
          id: line.id,
          color: line.color,
          paths: [
            for (final path in line.paths.values) [...path.map(at).nonNulls],
          ],
        ),
    ],
    metroStations: [
      for (final station in metro.stations.values)
        if (station.lines.any(drawnIds.contains)) ?places[station.id],
    ],
    lineColors: colors,
    feedVersion: dataset == null ? null : (feed is Map<String, dynamic> ? '${feed['version']}' : '?'),
    gtfsError: gtfsError,
    buildTime: watch.elapsed,
  );
}

/// [buildServiceDay] in a background isolate on Android and iOS; on the web there are no
/// isolates and it runs on the main thread (the UI shows a loading state meanwhile).
Future<ServiceDay> buildServiceDayInBackground(DayRequest request) =>
    compute(buildServiceDay, request, debugLabel: 'service day ${request.date}');
