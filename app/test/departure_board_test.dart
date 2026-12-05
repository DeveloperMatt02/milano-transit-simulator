import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/l10n/app_localizations.dart';
import 'package:milano_transit/src/ui/departure_board.dart';
import 'package:milano_transit/src/ui/detail_sheet.dart';
import 'package:transit_core/transit_core.dart';

final _trip = Trip(
  id: 'T1',
  lineId: 'M1',
  mode: TransitMode.metro,
  from: 'Rho Fieramilano',
  to: 'Sesto 1° Maggio',
  stopIds: const ['a', 'b'],
  arrivals: Int32List.fromList([0, 100]),
  departures: Int32List.fromList([0, 100]),
);

Departure _departure(num wait, {bool atPlatform = false}) => Departure(
  trip: _trip,
  arrivalTime: 8 * 3600 + 32 * 60,
  departureTime: 8 * 3600 + 32 * 60 + 20,
  waitSeconds: wait,
  atPlatform: atPlatform,
);

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final it = lookupAppLocalizations(const Locale('it'));

  test('minutes rounded as in the Lite app (Math.round), arrival clock', () {
    expect(departureTexts(en, _departure(150), estimated: false), (status: '3 min', clock: 'arr. 08:32'));
    expect(departureTexts(en, _departure(149), estimated: false).status, '2 min');
  });

  test('estimated times get a "~" (ADR 0006)', () {
    expect(departureTexts(it, _departure(240), estimated: true), (status: '~4 min', clock: 'arr. ~08:32'));
  });

  test('under a minute: arriving; at the stop: at platform (no "~" on words)', () {
    expect(departureTexts(en, _departure(59), estimated: true).status, 'Arriving');
    expect(departureTexts(it, _departure(0, atPlatform: true), estimated: true).status, 'In banchina');
  });

  test('vehicle panel: minutes to the next stop, "~" only on numbers', () {
    expect(minutesLabel(en, 30, estimated: true), '< 1 min');
    expect(minutesLabel(en, 150, estimated: true), '~3 min');
    expect(minutesLabel(it, 150), '3 min');
  });
}
