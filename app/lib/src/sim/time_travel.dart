/// Time travel (F4, author's decision): a date with shortcuts instead of the Lite app's day type,
/// because the official GTFS timetable is by date. Pure Dart.
library;

import 'package:transit_core/transit_core.dart';

/// Simulation speeds offered, as in the Lite app.
const simulationSpeeds = <double>[1, 2, 5, 10, 30, 60];

/// The Lite app's scenarios (service-day seconds): morning rush, afternoon, evening rush,
/// evening, after midnight.
const scenarioTimes = <int>[27000, 50400, 64800, 82800, 88200];

/// First date after [from] (exclusive) with [type]: "next Saturday", "next Sunday or holiday".
CivilDate nextDateOfType(CivilDate from, DayType type) {
  var date = from.addDays(1);
  while (dayTypeForServiceDate(date) != type) {
    date = date.addDays(1);
  }
  return date;
}

/// The shortcut dates offered from [today]: today, tomorrow, next Saturday, next holiday.
({CivilDate today, CivilDate tomorrow, CivilDate saturday, CivilDate holiday}) shortcutDates(CivilDate today) => (
  today: today,
  tomorrow: today.addDays(1),
  saturday: nextDateOfType(today, DayType.saturday),
  holiday: nextDateOfType(today, DayType.holiday),
);
