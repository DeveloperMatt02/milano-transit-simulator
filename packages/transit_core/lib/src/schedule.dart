/// Timetable of a service day, line by line from GTFS or from the synthetic scheduler.
library;

import 'calendar.dart';
import 'geo.dart';
import 'gtfs.dart';
import 'synthetic.dart';
import 'trip.dart';

enum TimetableSource {
  /// Real planned times from the city's GTFS feed.
  gtfs,

  /// Estimated times from the open-data service levels (fallback).
  synthetic,

  /// No data for this line on this date.
  none,
}

class DailySchedule {
  const DailySchedule({
    required this.serviceDate,
    required this.dayType,
    required this.trips,
    required this.sources,
    this.feedCoversDate = false,
  });

  final CivilDate serviceDate;
  final DayType dayType;

  /// A GTFS dataset is valid on [serviceDate]: estimated lines get a notice each. Otherwise
  /// (no dataset, date outside it) the whole timetable is estimated: one notice for the app.
  final bool feedCoversDate;

  /// Sorted by start time.
  final List<Trip> trips;

  /// Source used for each line.
  final Map<String, TimetableSource> sources;

  /// Lines shown with estimated times (for the "estimated times" notice).
  List<String> get estimatedLines => [
        for (final e in sources.entries)
          if (e.value == TimetableSource.synthetic) e.key,
      ];
}

/// Night lines: the open-data CSVs behind js/data/surface-network.js use AMAT's internal
/// numbers, the GTFS feed and the stop signs use the public names. The app always shows the
/// public name, so a line has one id whichever source its timetable comes from.
const Map<String, String> syntheticLineAliases = {
  '115': 'N15',
  '124': 'N24',
  '125': 'N25',
  '126': 'N26',
  '127': 'N27',
  '151': 'NM1',
  '152': 'NM2',
  '153': 'NM3',
  '154': 'NM4',
};

final Map<String, String> _syntheticIdOf = {for (final e in syntheticLineAliases.entries) e.value: e.key};

/// Public line id for an id of either source (`125` -> `N25`, `M1` -> `M1`).
String canonicalLineId(String id) => syntheticLineAliases[id] ?? id;

/// Builds [DailySchedule]s applying the rule of ADR 0004 line by line and day by day.
class ScheduleComposer {
  ScheduleComposer({required this.synthetic, this.gtfs});

  final SyntheticScheduler synthetic;
  final GtfsDataset? gtfs;
  final Map<DayType, List<Trip>> _metroCache = {};

  /// Every line known to the synthetic networks or to the GTFS dataset (public ids).
  Set<String> get lineIds => {
        ...synthetic.metro.lines.keys,
        ...?synthetic.surface?.lines.keys.map(canonicalLineId),
        ...?gtfs?.routes.map((r) => r.name),
      };

  /// Places for the engine: GTFS places first (they come from the current feed), then the
  /// synthetic metro stations and surface stops for lines the feed does not cover.
  PlaceRegistry places() => PlaceRegistry()
    ..addAll(gtfs?.places ?? const <Place>[])
    ..addAll(synthetic.metro.stations.values.map((s) => s.toPlace()))
    ..addAll(synthetic.surface?.stops.values.map((s) => s.toPlace()) ?? const <Place>[]);

  DailySchedule compose(CivilDate serviceDate, {Iterable<String>? lines}) {
    final dayType = dayTypeForServiceDate(serviceDate);
    final wanted = lines?.map(canonicalLineId).toSet() ?? lineIds;
    final feed = gtfs;
    final sources = <String, TimetableSource>{};
    final trips = <Trip>[];

    final gtfsToday = <String>{};
    final gtfsTomorrow = <String>{};
    final feedValid = feed != null && feed.isValidOn(serviceDate);
    // ADR 0004: with a valid feed that lists all its routes, a line missing from it does not
    // run (e.g. lines of the 2024-25 open data that no longer exist).
    final feedListsLines = feedValid && feed.listsAllRoutes;
    if (feed != null) {
      final tomorrow = serviceDate.addDays(1);
      for (final line in wanted) {
        if (!feed.covers(line, serviceDate)) continue;
        gtfsToday.add(line);
        // Night trips dated tomorrow (before 03:00) only when today is GTFS too: otherwise
        // the synthetic timetable already includes its own trips after midnight.
        if (feed.covers(line, tomorrow)) gtfsTomorrow.add(line);
      }
      if (gtfsToday.isNotEmpty) {
        trips.addAll(feed.tripsOnServiceDate(serviceDate, routes: gtfsToday, nextDayRoutes: gtfsTomorrow));
      }
    }

    for (final line in wanted) {
      final syntheticId = _syntheticIdOf[line] ?? line;
      if (gtfsToday.contains(line)) {
        sources[line] = TimetableSource.gtfs;
      } else if (feedListsLines && feed.route(line) == null) {
        sources[line] = TimetableSource.none;
      } else if (synthetic.metro.lines.containsKey(line)) {
        sources[line] = TimetableSource.synthetic;
        final all = _metroCache.putIfAbsent(dayType, () => synthetic.generateMetroSchedule(dayType));
        trips.addAll(all.where((t) => t.lineId == line));
      } else if (synthetic.surface?.lines.containsKey(syntheticId) ?? false) {
        sources[line] = TimetableSource.synthetic;
        trips.addAll(synthetic.generateSurfaceSchedule(syntheticId, dayType).map((t) => t.withLineId(line)));
      } else {
        sources[line] = TimetableSource.none;
      }
    }
    return DailySchedule(
      serviceDate: serviceDate,
      dayType: dayType,
      trips: sortTripsByStart(trips),
      sources: sources,
      feedCoversDate: feedValid,
    );
  }
}
