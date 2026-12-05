// The synthetic-timetable assets load and parse with the core readers (tool/sync_synthetic_data.dart).
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transit_core/transit_core.dart';

Future<Map<String, dynamic>> _asset(String name) async =>
    jsonDecode(await rootBundle.loadString('assets/data/$name')) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('metro network, service levels and surface network parse', () async {
    final metro = MetroNetwork.fromJson(await _asset('metro_network.json'));
    final frequencies = metroFrequenciesFromJson(await _asset('metro_frequencies.json'));
    final surface = SurfaceNetwork.fromJson(await _asset('surface_network.json'));

    expect(metro.lines.keys, containsAll(['M1', 'M2', 'M3', 'M4', 'M5']));
    expect(frequencies.keys, containsAll(metro.lines.keys));
    expect(surface.lines.length, greaterThan(100));

    final scheduler = SyntheticScheduler(metro, frequencies: frequencies, surface: surface);
    expect(scheduler.generateMetroSchedule(DayType.weekday), isNotEmpty);
  });
}
