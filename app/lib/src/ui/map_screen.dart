import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

import '../map/geojson.dart';
import '../map/transit_map.dart';
import '../map/vehicle_feed.dart';
import '../sim/service_day.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import 'detail_sheet.dart';
import 'status_panel.dart';

/// The map with the metro network and its vehicles moving, and the status panel on top.
class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  TransitMapController? _map;
  VehicleFeed? _feed;
  ServiceDay? _networkShown;
  TransitPalette _palette = noordaLight;
  Duration _lastUiUpdate = Duration.zero;
  final Stopwatch _positionsWatch = Stopwatch();
  double _positionsMs = 0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onFrame)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _onReady(TransitMapController map) {
    _map = map;
    _feed = VehicleFeed(map.setVehicles);
    _networkShown = null;
  }

  void _onBounds(GeoBounds bounds) => _feed?.bounds = bounds;

  void _onTap(MapHit hit) {
    if (hit is! StationHit) return;
    final day = ref.read(serviceDayProvider(ref.read(serviceDateProvider))).value;
    final places = {for (final s in day?.metroStations ?? const <MetroStationShape>[]) s.place.id: s.place};
    final id = nearestPlaceId(hit.placeIds, (id) => places[id], hit.lat, hit.lon);
    if (id != null) ref.read(selectionProvider.notifier).select(StationSelection(id));
  }

  /// Every frame: advance the clock, follow the service date, push the positions.
  void _onFrame(Duration elapsed) {
    final clock = ref.read(clockProvider);
    if (clock.tick()) {
      final date = ref.read(serviceDateProvider);
      ref.read(serviceDateProvider.notifier).set(clock.isRealTime ? clock.milanNow.serviceDate : date.addDays(1));
    }
    if (elapsed - _lastUiUpdate >= const Duration(milliseconds: 250)) {
      _lastUiUpdate = elapsed;
      ref.read(simTimeProvider.notifier).set(clock.simTime);
      final feed = _feed;
      if (feed != null && ref.read(diagnosticsProvider)) {
        ref
            .read(feedStatsProvider.notifier)
            .set(
              FeedStats(
                positionsMs: _positionsMs,
                shown: feed.lastCount,
                averageUpdateMs: feed.averageUpdateMs,
                interval: feed.interval,
                skipped: feed.skippedBusy,
                failed: feed.failed,
              ),
            );
      }
    }
    final day = ref.read(serviceDayProvider(ref.read(serviceDateProvider))).value;
    final map = _map;
    final feed = _feed;
    if (day == null || map == null || feed == null) return;
    if (!identical(day, _networkShown)) {
      _networkShown = day;
      unawaited(
        map.showNetwork(lines: metroLinesGeoJson(day, _palette), stations: metroStationsGeoJson(day, _palette)),
      );
    }
    _positionsWatch
      ..reset()
      ..start();
    final running = day.engine.activeVehicles(clock.simTime);
    _positionsMs = _positionsMs * 0.9 + _positionsWatch.elapsedMicroseconds / 1000 * 0.1;
    feed.frame(running.where((v) => v.trip.mode == TransitMode.metro), _palette);
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    if (!identical(palette, _palette)) {
      _palette = palette;
      _networkShown = null; // push the network again in the new colours
    }
    final buildMap = ref.watch(transitMapBuilderProvider);
    final selected = ref.watch(selectionProvider) != null;
    return PopScope(
      // Back (Android gesture or button) closes the details before leaving the app.
      canPop: !selected,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(selectionProvider.notifier).select(null);
      },
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: buildMap(onReady: _onReady, onBounds: _onBounds, onTap: _onTap),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: const _Status()),
                ),
              ),
            ),
            const Positioned.fill(child: DetailSheet()),
          ],
        ),
      ),
    );
  }
}

/// Rebuilds with the clock (about four times a second), apart from the map.
class _Status extends ConsumerWidget {
  const _Status();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = ref.watch(serviceDateProvider);
    final day = ref.watch(serviceDayProvider(date));
    final value = day.value;
    final stats = ref.watch(feedStatsProvider);
    return GestureDetector(
      onTap: ref.read(diagnosticsProvider.notifier).toggle,
      child: StatusPanel(
        simTime: ref.watch(simTimeProvider),
        date: date,
        status: day.hasError && !day.hasValue ? TimetableStatus.failed : StatusPanel.statusOf(value),
        feedVersion: value?.feedVersion,
        estimatedLines: value == null || !value.schedule.feedCoversDate
            ? const []
            : [
                for (final line in value.metroLines)
                  if (value.schedule.sources[line.id] == TimetableSource.synthetic) line.id,
              ],
        diagnostics: !ref.watch(diagnosticsProvider) || value == null
            ? null
            : [
                'day built in ${value.buildTime.inMilliseconds} ms · ${value.schedule.trips.length} trips',
                if (stats != null)
                  'positions ${stats.positionsMs.toStringAsFixed(1)} ms · map: ${stats.shown} vehicles · '
                      'update ${stats.averageUpdateMs.toStringAsFixed(1)} ms · '
                      '${stats.interval == Duration.zero ? 'every frame' : '${stats.interval.inMilliseconds} ms'} · '
                      '${stats.skipped} frames skipped${stats.failed > 0 ? ' · ${stats.failed} failed' : ''}',
                if (value.gtfsError != null) 'GTFS error: ${value.gtfsError}',
              ].join('\n'),
      ),
    );
  }
}
