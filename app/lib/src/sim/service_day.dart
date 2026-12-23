/// Everything the app needs for one service day, built off the UI thread (F3 review L3).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:transit_core/transit_core.dart';

import '../data/files.dart';

class DayRequest {
  const DayRequest({required this.date, required this.synthetic, this.gtfs, this.savedGtfs});

  final CivilDate date;
  final SyntheticFiles synthetic;
  final GtfsFiles? gtfs;

  /// The saved copy, tried when [gtfs] was just downloaded and cannot be used (F4 review L1).
  final GtfsFiles? savedGtfs;
}

/// A metro line as drawn on the map: its paths along the tunnels, where the trains run.
/// Colours come from the theme (lib/src/theme), as in the Lite app.
class MetroLineShape {
  const MetroLineShape({required this.id, required this.paths});

  final String id;

  /// One list of (lat, lon) per path (trunk and branches).
  final List<List<(double, double)>> paths;
}

/// Where a station is drawn, on the track of [lines].
class StationDot {
  const StationDot({required this.lat, required this.lon, required this.lines});

  final double lat;
  final double lon;
  final List<String> lines;
}

/// A metro station on the map, with the drawn lines that serve it.
class MetroStationShape {
  const MetroStationShape({required this.place, required this.lines, required this.dots});

  final Place place;
  final List<String> lines;

  /// One dot, or one for each line whose platforms are elsewhere (Loreto: M1 and M2 are more
  /// than 200 m apart).
  final List<StationDot> dots;

  bool get isInterchange => lines.length > 1;
}

/// A line the lines list shows on a service day. ADR 0006: a line missing from a valid feed is
/// hidden, so it has no [LineInfo]; a line the feed lists with no timetable on the date (past
/// its coverage, and not in the 2024-25 estimate) is listed as such.
class LineInfo {
  const LineInfo({required this.id, required this.mode, required this.source});

  final String id;
  final TransitMode mode;

  /// GTFS or estimated; [TimetableSource.none] for a listed line without a timetable today.
  final TimetableSource source;

  bool get hasTimetable => source != TimetableSource.none;
}

/// Order of the Lite app's lists: metro first, then numbers by value (`2` before `15`), then
/// the other names in natural order (`N3` before `N25`).
int compareLines(LineInfo a, LineInfo b) {
  final metro = (b.mode == TransitMode.metro ? 1 : 0) - (a.mode == TransitMode.metro ? 1 : 0);
  return metro != 0 ? metro : compareLineIds(a.id, b.id);
}

final _chunks = RegExp(r'\d+|\D+');

int compareLineIds(String a, String b) {
  final x = _chunks.allMatches(a).map((m) => m[0]!).toList();
  final y = _chunks.allMatches(b).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final nx = int.tryParse(x[i]);
    final ny = int.tryParse(y[i]);
    final c = nx != null && ny != null
        ? nx.compareTo(ny)
        : nx != null
        ? -1 // numbers before letters
        : ny != null
        ? 1
        : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

class ServiceDay {
  const ServiceDay({
    required this.date,
    required this.schedule,
    required this.engine,
    required this.metroLines,
    required this.metroStations,
    this.placeLines = const {},
    this.lineModes = const {},
    this.lines = const [],
    required this.buildTime,
    this.feedVersion,
    this.feedAttribution,
    this.gtfsError,
    this.gtfsBuiltAt,
  });

  final CivilDate date;
  final DailySchedule schedule;
  final TransitEngine engine;
  final List<MetroLineShape> metroLines;

  /// Metro stations with the coordinates the engine uses.
  final List<MetroStationShape> metroStations;

  /// Lines with at least one trip through each place today (stations and stops), in order of
  /// first appearance: the badges of a board and the places search can offer.
  final Map<String, List<String>> placeLines;

  /// Mode of each line running today (badge colours of surface lines).
  final Map<String, TransitMode> lineModes;

  /// Lines of the lines list, in its order ([compareLines]).
  final List<LineInfo> lines;

  /// GTFS release (`426`), when a dataset was loaded.
  final String? feedVersion;

  /// Attribution of the GTFS dataset, as its meta.json words it (CC BY).
  final String? feedAttribution;

  /// Why the GTFS dataset could not be used: the day then uses the saved copy, when there is one
  /// and it can be used, otherwise the estimated timetable.
  final String? gtfsError;

  /// `built_at` of the GTFS dataset the day uses, so the app saves only a dataset that built one.
  final String? gtfsBuiltAt;

  /// Parsing, composing and indexing, measured where it ran.
  final Duration buildTime;

  bool get gtfsLoaded => feedVersion != null;

  /// Where a station or stop is on the map; empty when it is unknown. [lineId]: only on that line.
  List<(double lat, double lon)> positionsOf(String placeId, {String? lineId}) {
    for (final station in metroStations) {
      if (station.place.id != placeId) continue;
      final onLine = [
        for (final dot in station.dots)
          if (lineId == null || dot.lines.contains(lineId)) (dot.lat, dot.lon),
      ];
      if (onLine.isNotEmpty) return onLine;
    }
    final place = engine.places[placeId];
    return place == null ? const [] : [(place.lat, place.lon)];
  }

  /// The line, unless it is hidden today.
  LineInfo? line(String id) {
    for (final line in lines) {
      if (line.id == id) return line;
    }
    return null;
  }
}

final _routesOfDay = Expando<Map<String, LineRoutes>>('line routes');

/// Routes, stops and headway of [lineId] on [day], read from its trips when first asked and kept
/// with the day (one line at a time is shown, so they are not computed for every line).
LineRoutes lineRoutesOf(ServiceDay day, String lineId) => (_routesOfDay[day] ??= {}).putIfAbsent(
  lineId,
  () => LineRoutes.fromTrips(lineId, day.schedule.trips, day.engine.places),
);

/// The points of a route: along the streets and tunnels where the way is known, straight elsewhere.
List<(double lat, double lon)> routePoints(TransitEngine engine, List<String> stopIds) {
  final ways = engine.pathsAlong(stopIds);
  final points = <(double, double)>[];
  void add((double, double) point) {
    if (points.isEmpty || points.last != point) points.add(point);
  }

  void addPlace(String id) {
    if (engine.places[id] case final place?) add((place.lat, place.lon));
  }

  for (final (i, way) in ways.indexed) {
    if (way != null) {
      way.points.forEach(add);
    } else {
      // From where the way before ended, to where the one after starts.
      if (i == 0 || ways[i - 1] == null) addPlace(stopIds[i]);
      if (i == ways.length - 1) addPlace(stopIds.last);
    }
  }
  return points;
}

/// Dots closer than this are drawn as one.
const _sameDotMetres = 25.0;

/// The dots of [station]: on each of the [drawn] lines, where its trains stop.
List<StationDot> _stationDots(TransitEngine engine, Place station, Iterable<MetroLineDef> drawn) {
  final dots = <StationDot>[];
  for (final line in drawn) {
    final stops = <(double, double)>[];
    for (final path in line.paths.values) {
      final ways = engine.pathsAlong(path);
      for (final (i, id) in path.indexed) {
        if (id != station.id) continue;
        if (i > 0) stops.addAll([ways[i - 1]?.end].nonNulls);
        if (i < ways.length) stops.addAll([ways[i]?.start].nonNulls);
      }
    }
    if (stops.isEmpty) stops.add((station.lat, station.lon));
    final lat = stops.fold(0.0, (sum, p) => sum + p.$1) / stops.length;
    final lon = stops.fold(0.0, (sum, p) => sum + p.$2) / stops.length;
    final near = dots.indexWhere((d) => haversine(d.lat, d.lon, lat, lon) <= _sameDotMetres);
    if (near < 0) {
      dots.add(StationDot(lat: lat, lon: lon, lines: [line.id]));
    } else {
      final (dot, n) = (dots[near], dots[near].lines.length);
      dots[near] = StationDot(
        lat: (dot.lat * n + lat) / (n + 1),
        lon: (dot.lon * n + lon) / (n + 1),
        lines: [...dot.lines, line.id],
      );
    }
  }
  return dots;
}

Map<String, dynamic> _json(String text) => jsonDecode(text) as Map<String, dynamic>;

/// Builds a [ServiceDay]; pure, so it can run in an isolate ([buildServiceDayInBackground]).
/// A GTFS dataset that cannot be used is reported and left out: the day uses the saved copy when
/// there is one, otherwise every line is estimated.
ServiceDay buildServiceDay(DayRequest request) {
  final watch = Stopwatch()..start();
  final metro = MetroNetwork.fromJson(_json(request.synthetic.metroNetwork));
  final surface = SurfaceNetwork.fromJson(_json(request.synthetic.surfaceNetwork));
  final scheduler = SyntheticScheduler(
    metro,
    frequencies: metroFrequenciesFromJson(_json(request.synthetic.metroFrequencies)),
    surface: surface,
  );

  final carried = StopPaths.fromJson(_json(request.synthetic.stopPaths));

  ({DailySchedule schedule, PlaceRegistry places, TransitEngine engine}) compose(GtfsDataset? gtfs) {
    final composer = ScheduleComposer(synthetic: scheduler, gtfs: gtfs);
    final schedule = composer.compose(request.date);
    final places = composer.places();
    return (
      schedule: schedule,
      places: places,
      engine: TransitEngine(schedule.trips, places, paths: gtfs?.paths.orElse(carried) ?? carried),
    );
  }

  // A dataset can fail to parse, or parse and still fail to compose (an index out of range, a
  // malformed pattern). Then the saved copy is tried, if the dataset was just downloaded (F4
  // review L1), and without either the day uses the estimated timetable. The first error is kept
  // for the diagnostics.
  GtfsDataset? dataset;
  String? gtfsError;
  String? gtfsBuiltAt;
  ({DailySchedule schedule, PlaceRegistry places, TransitEngine engine})? composed;
  for (final files in [request.gtfs, request.savedGtfs].nonNulls) {
    try {
      final gtfs = GtfsDataset.fromJson(
        network: _json(files.network),
        timetable: _json(files.timetable),
        shapes: _json(files.shapes),
        meta: _json(files.meta),
      );
      composed = compose(gtfs);
      (dataset, gtfsBuiltAt) = (gtfs, files.builtAt);
      break;
    } on Object catch (error) {
      gtfsError ??= '$error';
    }
  }
  final (:schedule, :places, :engine) = composed ?? compose(null);

  // ADR 0006: a line missing from a valid feed is not shown, so it is not drawn either.
  final drawn = [
    for (final line in metro.lines.values)
      if (schedule.sources[line.id] != TimetableSource.none) line,
  ];
  final drawnIds = {for (final line in drawn) line.id};
  final feed = dataset?.meta['feed'];
  final placeLines = <String, List<String>>{};
  final lineModes = <String, TransitMode>{};
  for (final trip in schedule.trips) {
    lineModes[trip.lineId] = trip.mode;
    for (final stop in trip.stopIds) {
      final lines = placeLines.putIfAbsent(stop, () => <String>[]);
      if (!lines.contains(trip.lineId)) lines.add(trip.lineId);
    }
  }

  // The lines list: every line with a timetable today, and the lines the feed lists without
  // one (ADR 0006 hides only the lines missing from a valid feed).
  final syntheticModes = {for (final l in surface.lines.values) canonicalLineId(l.id): l.mode};
  final lines = [
    for (final MapEntry(key: id, value: source) in schedule.sources.entries)
      if (source != TimetableSource.none || dataset?.route(id) != null)
        LineInfo(
          id: id,
          source: source,
          mode:
              lineModes[id] ??
              dataset?.route(id)?.mode ??
              (metro.lines.containsKey(id) ? TransitMode.metro : syntheticModes[id] ?? TransitMode.bus),
        ),
  ]..sort(compareLines);

  return ServiceDay(
    date: request.date,
    schedule: schedule,
    engine: engine,
    metroLines: [
      for (final line in drawn)
        MetroLineShape(id: line.id, paths: [for (final path in line.paths.values) routePoints(engine, path)]),
    ],
    placeLines: placeLines,
    lineModes: lineModes,
    lines: lines,
    metroStations: [
      for (final station in metro.stations.values)
        if (places[station.id] case final place? when station.lines.any(drawnIds.contains))
          MetroStationShape(
            place: place,
            lines: [...station.lines.where(drawnIds.contains)],
            dots: _stationDots(engine, place, drawn.where((line) => station.lines.contains(line.id))),
          ),
    ],
    feedVersion: dataset == null
        ? null
        : (feed is Map<String, dynamic> && feed['version'] != null ? '${feed['version']}' : '?'),
    feedAttribution: switch (dataset?.meta['attribution']) {
      final String attribution => attribution,
      _ => null,
    },
    gtfsError: gtfsError,
    gtfsBuiltAt: gtfsBuiltAt,
    buildTime: watch.elapsed,
  );
}

/// [buildServiceDay] in a background isolate on Android and iOS; on the web there are no
/// isolates and it runs on the main thread (the UI shows a loading state meanwhile).
Future<ServiceDay> buildServiceDayInBackground(DayRequest request) =>
    compute(buildServiceDay, request, debugLabel: 'service day ${request.date}');
