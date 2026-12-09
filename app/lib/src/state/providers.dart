/// App state (Riverpod 3). Positions are not state: the frame loop of the map screen reads the
/// engine and pushes them to the map directly; widgets rebuild at most a few times a second.
library;

import 'dart:async';

import 'package:flutter/material.dart' show AppLifecycleListener, Locale, ThemeMode;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:transit_core/transit_core.dart';

import '../data/files.dart';
import '../data/preferences.dart';
import '../data/gtfs_cache_stub.dart' if (dart.library.io) '../data/gtfs_cache_io.dart';
import '../data/gtfs_repository.dart';
import '../sim/place_search.dart';
import '../sim/service_day.dart';

final syntheticFilesProvider = FutureProvider<SyntheticFiles>((ref) => SyntheticFiles.load(rootBundle));

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final gtfsRepositoryProvider = Provider<GtfsRepository>(
  (ref) => GtfsRepository(fetch: httpFetcher(ref.watch(httpClientProvider)), cache: createGtfsCache()),
);

/// The GTFS dataset of this run (never fails: without one the timetable is estimated). With a
/// saved copy it comes at once, and again when a newer build has been downloaded: the service
/// day is then built again from it, and saved ([serviceDayProvider]). A failed download is tried
/// again when the app comes back to the foreground.
final gtfsLoadProvider = StreamProvider<GtfsLoad>(
  (ref) => ref.watch(gtfsRepositoryProvider).loads(retries: ref.watch(appResumesProvider)),
);

/// The app back in the foreground (on the web, its window focused or its tab shown again): a
/// failed GTFS download is tried again then (author's decision, F4 Gemini review #11).
final appResumesProvider = Provider<Stream<void>>((ref) {
  final resumes = StreamController<void>.broadcast();
  final listener = AppLifecycleListener(onResume: () => resumes.add(null));
  ref.onDispose(() {
    listener.dispose();
    unawaited(resumes.close());
  });
  return resumes.stream;
});

final clockProvider = Provider<SimulationClock>((ref) => SimulationClock());

/// The service date the clock is on (changes at 03:00, after a suspension, or by time travel).
final serviceDateProvider = NotifierProvider<ServiceDateNotifier, CivilDate>(ServiceDateNotifier.new);

class ServiceDateNotifier extends Notifier<CivilDate> {
  @override
  CivilDate build() => ref.read(clockProvider).milanNow.serviceDate;

  void set(CivilDate date) => state = date;
}

/// How a day is built: in the background by default, synchronously in tests.
final dayBuilderProvider = Provider<Future<ServiceDay> Function(DayRequest)>((ref) => buildServiceDayInBackground);

/// The timetable and engine of a service date. A dataset that was just downloaded is saved once
/// a day has been built from it, so the saved copy always parses; when it cannot be used, the day
/// comes from the saved copy, which stays (F4 review L1).
final serviceDayProvider = FutureProvider.autoDispose.family<ServiceDay, CivilDate>((ref, date) async {
  final synthetic = await ref.watch(syntheticFilesProvider.future);
  final load = await ref.watch(gtfsLoadProvider.future);
  final day = await ref.watch(dayBuilderProvider)(
    DayRequest(date: date, synthetic: synthetic, gtfs: load.files, savedGtfs: load.saved),
  );
  final files = load.files;
  if (load.origin == GtfsOrigin.network && files != null && day.gtfsBuiltAt == files.builtAt) {
    unawaited(ref.read(gtfsRepositoryProvider).save(files).catchError((Object _) {}));
  }
  return day;
});

/// Simulation time for the widgets, refreshed by the frame loop about four times a second.
final simTimeProvider = NotifierProvider<SimTimeNotifier, double>(SimTimeNotifier.new);

class SimTimeNotifier extends Notifier<double> {
  @override
  double build() => ref.read(clockProvider).simTime;

  void set(double seconds) => state = seconds;
}

/// Map update figures for the diagnostics line (refreshed with [simTimeProvider]).
class FeedStats {
  const FeedStats({
    required this.positionsMs,
    required this.shown,
    required this.averageUpdateMs,
    required this.interval,
    required this.skipped,
    required this.failed,
    this.viewKm2,
    this.nearby = 0,
  });

  /// Time to compute the positions of every running vehicle (`activeVehicles`), average per frame.
  final double positionsMs;
  final int shown;
  final double averageUpdateMs;
  final Duration interval;
  final int skipped;
  final int failed;

  /// Visible area (null before the first camera event) and the surface vehicles drawn because
  /// it is small enough: for trying the threshold on a phone.
  final double? viewKm2;
  final int nearby;
}

final feedStatsProvider = NotifierProvider<FeedStatsNotifier, FeedStats?>(FeedStatsNotifier.new);

class FeedStatsNotifier extends Notifier<FeedStats?> {
  @override
  FeedStats? build() => null;

  void set(FeedStats stats) => state = stats;
}

/// Surface lines with estimated times whose vehicles the map draws besides the shown line:
/// because the view is close (every surface vehicle in a small visible area), or because one is
/// followed. The status panel names them, as it names the shown line (ADR 0006).
final nearbyEstimatedLinesProvider = NotifierProvider<NearbyEstimatedLinesNotifier, List<String>>(
  NearbyEstimatedLinesNotifier.new,
);

class NearbyEstimatedLinesNotifier extends Notifier<List<String>> {
  @override
  List<String> build() => const [];

  /// [lines] sorted; the panel rebuilds only when they change.
  void set(List<String> lines) {
    if (!listEquals(lines, state)) state = lines;
  }
}

/// Diagnostics shown under the status panel (tap the panel): for measuring on a phone.
final diagnosticsProvider = NotifierProvider<DiagnosticsNotifier, bool>(DiagnosticsNotifier.new);

class DiagnosticsNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

/// Noorda light, Noorda dark or Automatic ([ThemeMode.system], the default as in the Lite app).
/// The choice is offered and saved by the settings step of F4.
final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

/// The stored values are the Lite app's (`auto`, `noorda-light`, `noorda-dark`).
const _themeValues = {ThemeMode.system: 'auto', ThemeMode.light: 'noorda-light', ThemeMode.dark: 'noorda-dark'};

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    final saved = ref.read(preferencesProvider).get(Preferences.themeKey);
    return _themeValues.entries.where((e) => e.value == saved).firstOrNull?.key ?? ThemeMode.system;
  }

  void set(ThemeMode mode) {
    state = mode;
    unawaited(ref.read(preferencesProvider).set(Preferences.themeKey, _themeValues[mode]));
  }
}

/// Stored choices; main() replaces it with the platform store before the first frame.
final preferencesProvider = Provider<Preferences>((ref) => MemoryPreferences());

/// Language as in the Lite app: `?lang=it` or `?lang=en` on the web, then the saved choice, then
/// the system (null), falling back to English.
final localeProvider = NotifierProvider<LocaleNotifier, Locale?>(LocaleNotifier.new);

class LocaleNotifier extends Notifier<Locale?> {
  @override
  Locale? build() {
    final saved = ref.read(preferencesProvider).get(Preferences.languageKey);
    return localeFromQuery(Uri.base) ?? (supportedLanguages.contains(saved) ? Locale(saved!) : null);
  }

  /// A language, or null for the device's; saved for the next runs.
  void set(Locale? locale) {
    state = locale;
    unawaited(ref.read(preferencesProvider).set(Preferences.languageKey, locale?.languageCode));
  }
}

const supportedLanguages = {'it', 'en'};

/// `?lang=` of a page address, when it names a supported language.
Locale? localeFromQuery(Uri uri) {
  final lang = uri.queryParameters['lang']?.toLowerCase();
  return supportedLanguages.contains(lang) ? Locale(lang!) : null;
}

/// What the detail sheet shows.
sealed class Selection {
  const Selection();
}

class StationSelection extends Selection {
  const StationSelection(this.placeId, {this.focus = false});

  final String placeId;

  /// Move the camera to it (chosen from the search, not tapped on the map). Not part of equality.
  final bool focus;

  @override
  bool operator ==(Object other) => other is StationSelection && other.placeId == placeId;

  @override
  int get hashCode => placeId.hashCode;
}

/// A vehicle, followed by the camera while its details are open.
class VehicleSelection extends Selection {
  const VehicleSelection(this.tripId);

  final String tripId;

  @override
  bool operator ==(Object other) => other is VehicleSelection && other.tripId == tripId;

  @override
  int get hashCode => tripId.hashCode;
}

/// A line: frequency, termini, stops. Chosen from the lines list, which also draws it on the
/// map ([shownLineProvider]).
class LineSelection extends Selection {
  const LineSelection(this.lineId, {this.focus = false});

  final String lineId;

  /// Fit the camera to the line (chosen from the list). Not part of equality.
  final bool focus;

  @override
  bool operator ==(Object other) => other is LineSelection && other.lineId == lineId;

  @override
  int get hashCode => lineId.hashCode;
}

final selectionProvider = NotifierProvider<SelectionNotifier, Selection?>(SelectionNotifier.new);

/// The line drawn on the map with its stops and vehicles, as the Lite app's selected surface
/// line or highlighted metro line. Kept apart from [selectionProvider]: a stop of the line can
/// be in the details while the line stays on the map, until it is hidden or another is chosen.
final shownLineProvider = NotifierProvider<ShownLineNotifier, String?>(ShownLineNotifier.new);

class ShownLineNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  /// Draws [lineId] and opens its details, with the camera on it.
  void show(String lineId) {
    state = lineId;
    ref.read(selectionProvider.notifier).select(LineSelection(lineId, focus: true));
  }

  /// Removes the line from the map, and its details if they are open.
  void hide() {
    final line = state;
    state = null;
    if (ref.read(selectionProvider) case LineSelection(:final lineId) when lineId == line) {
      ref.read(selectionProvider.notifier).select(null);
    }
  }
}

class SelectionNotifier extends Notifier<Selection?> {
  @override
  Selection? build() => null;

  void select(Selection? selection) => state = selection;
}

/// What the simulation controls show: real time, or manual time with play/pause and a speed.
/// The clock itself ([clockProvider]) is advanced by the map screen's frame loop.
class SimControls {
  const SimControls({required this.realTime, required this.playing, required this.speed});

  final bool realTime;
  final bool playing;
  final double speed;
}

final simControlsProvider = NotifierProvider<SimControlsNotifier, SimControls>(SimControlsNotifier.new);

class SimControlsNotifier extends Notifier<SimControls> {
  SimulationClock get _clock => ref.read(clockProvider);

  @override
  SimControls build() {
    // `?simulation` (Lite app links) opens the app with real time off (author's decision).
    if (ref.read(startInSimulationProvider) && _clock.isRealTime) _clock.setRealTimeMode(false);
    return _snapshot();
  }

  SimControls _snapshot() =>
      SimControls(realTime: _clock.isRealTime, playing: _clock.isPlaying, speed: _clock.isRealTime ? 1 : _clock.speed);

  void _refresh() {
    state = _snapshot();
    ref.read(simTimeProvider.notifier).set(_clock.simTime);
  }

  /// Back to real time follows Milan's clock and today's service date; leaving it keeps the
  /// current time, paused nowhere: it plays at 1×.
  void setRealTime(bool on) {
    _clock.setRealTimeMode(on);
    if (on) ref.read(serviceDateProvider.notifier).set(_clock.milanNow.serviceDate);
    _refresh();
  }

  void setPlaying(bool playing) {
    _clock.setPlaying(playing);
    _refresh();
  }

  void setSpeed(double speed) {
    _clock.setSpeed(speed);
    _refresh();
  }

  /// Jumps to a time of the current service date (manual mode).
  void setTime(num serviceSeconds) {
    _clock.setTime(serviceSeconds);
    _refresh();
  }

  /// Moves to another service date, at the same time of day (manual mode).
  void setDate(CivilDate date) {
    if (_clock.isRealTime) _clock.setTime(_clock.simTime);
    ref.read(serviceDateProvider.notifier).set(date);
    _refresh();
  }
}

/// The places search of a service date: every station and stop with a trip today.
final placeIndexProvider = FutureProvider.autoDispose.family<PlaceIndex, CivilDate>((ref, date) async {
  final day = await ref.watch(serviceDayProvider(date).future);
  final metro = {for (final s in day.metroStations) s.place.id};
  return PlaceIndex([
    for (final MapEntry(key: id, value: lines) in day.placeLines.entries)
      if (day.engine.places[id] case final place?) PlaceMatch(place: place, lines: lines, metro: metro.contains(id)),
  ]);
});

/// The page was opened with `?simulation` (or `#simulation`), as the Lite app's time-travel links.
final startInSimulationProvider = Provider<bool>((ref) => simulationFromUrl(Uri.base));

bool simulationFromUrl(Uri uri) => uri.queryParameters.containsKey('simulation') || uri.fragment.contains('simulation');
