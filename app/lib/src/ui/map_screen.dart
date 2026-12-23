import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:transit_core/transit_core.dart';

import '../map/camera_math.dart';
import '../map/geojson.dart';
import '../map/transit_map.dart';
import '../map/vehicle_feed.dart';
import '../sim/service_day.dart';
import '../router.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import '../../l10n/app_localizations.dart';
import 'detail_sheet.dart';
import 'line_badge.dart';
import 'place_search.dart';
import 'status_panel.dart';
import 'timeline_bar.dart';

/// The map with the metro network and its vehicles moving, the line chosen from the lines list
/// with its stops and vehicles, and the status panel on top.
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
  List<VehicleState> _running = const [];

  /// Map view size (from the last build): the camera keeps a tracked vehicle out of the panels.
  Size _mapSize = Size.zero;

  /// Where the camera last came to rest (the feed gets the area while it moves too): a vehicle
  /// out of sight here brings the camera back to it, never while the user is dragging.
  GeoBounds? _settled;
  String? _trackedFocused;

  /// Frame time of the last camera move whose resting place the map has not reported yet: the
  /// visible area is stale until then (at most [_boundsWait]), so it must not trigger moves.
  Duration? _movedAt;
  Duration _now = Duration.zero;
  static const _boundsWait = Duration(seconds: 3);

  /// The place ringed on the map, and the search pick the camera was last moved to: the same
  /// place picked again is a new pick (another object, equal to the first), so the camera
  /// goes back to it even after the user moved the map away.
  String? _marked;
  Selection? _placeFocused;

  /// The line drawn with the network last pushed, and the pick from the list the camera was
  /// last fitted to (compared by identity, as [_placeFocused]).
  String? _lineShown;
  Selection? _lineFocused;

  /// Where the status panel (with the shown line's chip) and the time travel bar show, as laid
  /// out last: their scroll views, not their content, which can be taller with large text.
  final _topPanelKey = GlobalKey();
  final _timelineKey = GlobalKey();

  /// Where a panel is on the screen, once laid out (null while hidden).
  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Edges of the map covered by panels, measured: the status panel at the top (on the left
  /// when it stands beside the time travel bar); the details on the right (wide) or in the lower
  /// half (phone); the time travel bar at the bottom. Computed when needed, not at build time:
  /// the first camera move comes in the frame after the selection, before the next build.
  /// Shrunk, keeping its proportions, so that at least 120 dp stay free each way (large text on a
  /// small phone with the details open would leave none, and the camera would keep moving).
  EdgeInsets _covered({required bool details}) => fitPadding(_measuredCover(details: details), _mapSize);

  EdgeInsets _measuredCover({required bool details}) {
    final top = _rectOf(_topPanelKey);
    final timeline = _rectOf(_timelineKey);
    final bottom = timeline == null ? 0.0 : math.max(0.0, _mapSize.height - timeline.top);
    if (_mapSize.width >= sidePanelMinWidth) {
      // Held sideways, the details at the side leave the panels a column too narrow to stand
      // side by side: the status panel then covers the top of what is left.
      final stacked = details && _panelsSideBySide(_mapSize);
      return EdgeInsets.only(
        top: stacked ? top?.bottom ?? 0 : 0,
        right: details ? sidePanelWidth + 24 : 0,
        bottom: bottom,
      );
    }
    final sheet = details ? _mapSize.height * 0.45 : 0.0;
    return _panelsSideBySide(_mapSize)
        ? EdgeInsets.only(left: top?.right ?? 0, bottom: math.max(sheet, bottom))
        : EdgeInsets.only(top: top?.bottom ?? 0, bottom: details ? sheet : bottom);
  }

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
    _marked = null; // a new map (or style) has no ring yet
    _feed = VehicleFeed(map.setVehicles);
    _settled = null;
    _networkShown = null;
  }

  void _onBounds(GeoBounds bounds, {bool moving = false}) {
    _feed?.bounds = bounds;
    if (moving) return;
    _settled = bounds;
    _movedAt = null;
  }

  /// The system asks for reduced motion (Remove animations on Android, Reduce Motion on iOS,
  /// prefers-reduced-motion on the web): the camera jumps instead of flying.
  bool _reduceMotion = false;

  void _focus(TransitMapController map, double lat, double lon, {double? zoom, required Offset offset}) {
    _movedAt = _now;
    unawaited(map.focus(lat, lon, zoom: zoom, offset: offset, animate: !_reduceMotion));
  }

  void _onTap(MapHit hit) {
    if (hit is! FeatureHit) return;
    final day = ref.read(serviceDayProvider(ref.read(serviceDateProvider))).value;
    if (day == null) return;
    final vehicles = {for (final v in _running) v.tripId: v};
    final candidates = <TapCandidate>[
      for (final id in hit.tripIds)
        if (vehicles[id] case final v?) (id: id, vehicle: true, lat: v.lat, lon: v.lon),
      // Metro stations and the shown line's stops.
      for (final id in hit.placeIds)
        for (final (lat, lon) in day.positionsOf(id)) (id: id, vehicle: false, lat: lat, lon: lon),
    ];
    final best = nearestCandidate(candidates, hit.lat, hit.lon);
    if (best == null) return;
    ref.read(selectionProvider.notifier).select(best.vehicle ? VehicleSelection(best.id) : StationSelection(best.id));
  }

  /// Follows the tracked vehicle as the Lite app does: zoom 14 on it when it is selected (closer
  /// if the view would show more than [nearbyMaxKm2], so the other surface vehicles stay drawn;
  /// never farther than the camera already is), then back on it whenever it leaves the area the
  /// panels leave free. Closes the details when its trip has ended.
  void _follow(TransitMapController map, String? tracked) {
    if (tracked == null) {
      _trackedFocused = null;
      return;
    }
    VehicleState? vehicle;
    for (final v in _running) {
      if (v.tripId == tracked) vehicle = v;
    }
    if (vehicle == null) {
      ref.read(selectionProvider.notifier).select(null);
      return;
    }
    final covered = _covered(details: true);
    final offset = uncoveredCentreOffset(covered);
    if (_trackedFocused != tracked) {
      _trackedFocused = tracked;
      final close = _mapSize.isEmpty ? 14.0 : zoomShowingArea(_mapSize, nearbyMaxKm2, lat: milanLat);
      _focus(map, vehicle.lat, vehicle.lon, zoom: math.max(14, (close * 10).ceil() / 10), offset: offset);
      return;
    }
    final moved = _movedAt;
    if (moved != null && _now - moved < _boundsWait) return;
    final bounds = _settled;
    if (bounds != null &&
        _mapSize != Size.zero &&
        !uncovered(bounds, _mapSize, covered).contains(vehicle.lat, vehicle.lon)) {
      _focus(map, vehicle.lat, vehicle.lon, offset: offset);
    }
  }

  /// Rings the selected station or stop; after a search, moves the camera to it (zoom 15, in the
  /// area the details leave free), as the Lite app's station list does.
  void _markSelectedPlace(TransitMapController map, ServiceDay day, Selection? selection) {
    final id = selection is StationSelection ? selection.placeId : null;
    if (id == null) _placeFocused = null;
    if (id != _marked) {
      _marked = id;
      unawaited(map.markPlace(id == null ? const [] : day.positionsOf(id)));
    }
    if (selection is StationSelection && selection.focus && !identical(_placeFocused, selection)) {
      _placeFocused = selection;
      final positions = day.positionsOf(selection.placeId);
      if (positions.isNotEmpty) {
        // Between the platforms of an interchange.
        final lat = positions.fold(0.0, (sum, p) => sum + p.$1) / positions.length;
        final lon = positions.fold(0.0, (sum, p) => sum + p.$2) / positions.length;
        _focus(map, lat, lon, zoom: 15, offset: uncoveredCentreOffset(_covered(details: true)));
      }
    }
  }

  /// Fits the camera to a line chosen from the list, in the area the details leave free.
  void _fitSelectedLine(TransitMapController map, ServiceDay day, Selection? selection) {
    if (selection is! LineSelection) {
      _lineFocused = null;
      return;
    }
    if (!selection.focus || identical(_lineFocused, selection)) return;
    _lineFocused = selection;
    final bounds = shownLineBounds(day, selection.lineId);
    if (bounds == null) return;
    _movedAt = _now;
    // On wide screens the status panel and the line's chip sit at the top left, over the map
    // (on phones [_covered] already keeps the top clear): a whole line must fit below them.
    final panel = _mapSize.width >= sidePanelMinWidth
        ? EdgeInsets.only(top: _rectOf(_topPanelKey)?.bottom ?? 0)
        : EdgeInsets.zero;
    final padding = fitPadding(_covered(details: true) + panel + const EdgeInsets.all(32), _mapSize);
    unawaited(map.fitBounds(bounds, padding: padding, animate: !_reduceMotion));
  }

  /// Closes the details of a vehicle whose trip has ended, when [_follow] cannot (no map).
  void _closeEndedTrip(ServiceDay day, double time) {
    final selection = ref.read(selectionProvider);
    if (selection is! VehicleSelection) return;
    if (!day.engine.activeVehicles(time).any((v) => v.tripId == selection.tripId)) {
      ref.read(selectionProvider.notifier).select(null);
    }
  }

  /// Every frame: advance the clock, follow the service date, push the positions.
  void _onFrame(Duration elapsed) {
    _now = elapsed;
    final clock = ref.read(clockProvider);
    if (clock.tick()) {
      final date = ref.read(serviceDateProvider);
      ref.read(serviceDateProvider.notifier).set(clock.isRealTime ? clock.milanNow.serviceDate : date.addDays(1));
    }
    final uiTick = elapsed - _lastUiUpdate >= const Duration(milliseconds: 250);
    if (uiTick) {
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
                viewKm2: feed.bounds?.areaKm2,
                nearby: feed.nearbyCount,
              ),
            );
      }
    }
    final day = ref.read(serviceDayProvider(ref.read(serviceDateProvider))).value;
    if (day == null) return;
    var shown = ref.read(shownLineProvider);
    if (shown != null && day.line(shown) == null) {
      // A new service day hides the line (ADR 0006: missing from a valid feed).
      ref.read(shownLineProvider.notifier).hide();
      shown = null;
    }
    final map = _map;
    final feed = _feed;
    if (map == null || feed == null) {
      // No map yet, or none at all (no WebGL, or its style did not load): nothing to draw, but
      // the details of a trip that has ended must still close.
      if (uiTick) _closeEndedTrip(day, clock.simTime);
      return;
    }
    // A new day, a new map (theme) or another line: push the network and the line again.
    if (!identical(day, _networkShown) || shown != _lineShown) {
      _networkShown = day;
      _lineShown = shown;
      unawaited(
        map.showNetwork(
          lines: metroLinesGeoJson(day, _palette, highlight: shown),
          stations: metroStationsGeoJson(day, _palette),
        ),
      );
      final line = shown == null ? null : shownLineGeoJson(day, shown, _palette);
      unawaited(
        map.showLine(routes: line?.routes ?? featureCollection([]), stops: line?.stops ?? featureCollection([])),
      );
    }
    _positionsWatch
      ..reset()
      ..start();
    final running = _running = day.engine.activeVehicles(clock.simTime);
    _positionsMs = _positionsMs * 0.9 + _positionsWatch.elapsedMicroseconds / 1000 * 0.1;
    final selection = ref.read(selectionProvider);
    final tracked = selection is VehicleSelection ? selection.tripId : null;
    // Always the metro, the shown line and the tracked vehicle (which may belong to a line no
    // longer shown: the camera must not follow a vehicle that is not drawn); every other surface
    // vehicle when the view is close (the feed decides).
    bool always(VehicleState v) => v.trip.mode == TransitMode.metro || v.lineId == shown || v.tripId == tracked;
    feed.frame(
      running.where(always),
      _palette,
      tracked: tracked,
      highlight: shown,
      nearby: running.where((v) => !always(v)),
    );
    if (uiTick) {
      // Surface lines drawn besides the shown one: close-up vehicles and the tracked vehicle,
      // which is drawn even far out (ADR 0006: the panel names those with estimated times).
      final drawn = {
        ...feed.nearbyLines,
        for (final v in running)
          if (v.tripId == tracked && v.trip.mode != TransitMode.metro) v.lineId,
      };
      ref
          .read(nearbyEstimatedLinesProvider.notifier)
          .set(
            day.schedule.feedCoversDate
                ? ([
                    for (final line in drawn)
                      if (day.schedule.sources[line] == TimetableSource.synthetic) line,
                  ]..sort(compareLineIds))
                : const [],
          );
      _follow(map, tracked);
      _markSelectedPlace(map, day, selection);
      _fitSelectedLine(map, day, selection);
    }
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
    final shown = ref.watch(shownLineProvider);
    _mapSize = MediaQuery.sizeOf(context);
    // Details at the side (wide screens) take the right of the screen: the panels keep left of it.
    final sidePanel = selected && _mapSize.width >= sidePanelMinWidth;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    // A dialog, menu or page over the map (date picker, speed menu, search, lines, settings).
    final routeAbove = !(ModalRoute.isCurrentOf(context) ?? true);
    return PopScope(
      // Back (Android gesture or button) closes the details, then hides the shown line, before
      // leaving the app.
      canPop: !selected && shown == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selected) {
          ref.read(selectionProvider.notifier).select(null);
        } else {
          ref.read(shownLineProvider.notifier).hide();
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            // Screen readers cannot explore the map: its label says where else to go.
            Positioned.fill(
              child: ref.watch(mapAvailableProvider)
                  ? Semantics(
                      container: true,
                      label: AppLocalizations.of(context).mapLabel,
                      child: buildMap(onReady: _onReady, onBounds: _onBounds, onTap: _onTap),
                    )
                  : const _NoMap(),
            ),
            // On the web (and iOS) the map is a platform view under Flutter's drawing: clicks,
            // drags and the wheel over a panel or a dialog would reach it too. Each panel sits on
            // a PointerInterceptor; with a route above, the whole map does.
            if (routeAbove) Positioned.fill(child: PointerInterceptor(child: const SizedBox.expand())),
            SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, 12, sidePanel ? 12 + sidePanelWidth + 12 : 12, 12),
                child: _Panels(
                  sideBySide: _panelsSideBySide(_mapSize) && !sidePanel,
                  topKey: _topPanelKey,
                  timelineKey: _timelineKey,
                  top: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PointerInterceptor(child: const _Status()),
                      if (shown != null) ...[
                        const SizedBox(height: 8),
                        PointerInterceptor(child: _ShownLineChip(lineId: shown)),
                      ],
                    ],
                  ),
                  timeline: ref.watch(simControlsProvider.select((c) => c.realTime))
                      ? null
                      : PointerInterceptor(child: const TimelineBar()),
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

/// The time travel bar beside the status panel instead of under it: on screens wide enough for
/// both but too short to stack them (a phone held sideways).
bool _panelsSideBySide(Size size) => size.width >= 720 && size.height < 560;

/// The status panel at the top left and the time travel bar at the bottom, never over each
/// other: on a phone held sideways they stand side by side (unless details at the side leave
/// too little width); otherwise the status panel keeps its height up to half the screen and
/// the bar takes what is left. Either scrolls when large
/// text makes it taller than its share. Only the panels take pointers: the gap between them is
/// the map's.
class _Panels extends StatelessWidget {
  const _Panels({
    required this.top,
    required this.timeline,
    required this.sideBySide,
    required this.topKey,
    required this.timelineKey,
  });

  final Widget top;
  final Widget? timeline;
  final bool sideBySide;

  /// On the panels' scroll views: what the screen shows of them, for the camera.
  final GlobalKey topKey;
  final GlobalKey timelineKey;

  static Widget _scrolling(Widget child, Key key) => SingleChildScrollView(key: key, child: child);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final topPanel = Align(
        alignment: Alignment.topLeft,
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 360), child: _scrolling(top, topKey)),
      );
      final bar = timeline;
      if (bar == null) return Align(alignment: Alignment.topLeft, child: topPanel);
      final timelinePanel = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: _scrolling(bar, timelineKey),
      );
      if (sideBySide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            topPanel,
            const SizedBox(width: 12),
            Expanded(
              child: Align(alignment: Alignment.bottomCenter, child: timelinePanel),
            ),
          ],
        );
      }
      return Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
            child: Align(alignment: Alignment.topLeft, heightFactor: 1, child: topPanel),
          ),
          Flexible(
            child: Align(alignment: Alignment.bottomCenter, heightFactor: 1, child: timelinePanel),
          ),
        ],
      );
    },
  );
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
    final shown = ref.watch(shownLineProvider);
    return GestureDetector(
      // The diagnostics are a developer tool: screen readers do not offer the tap.
      excludeFromSemantics: true,
      onTap: ref.read(diagnosticsProvider.notifier).toggle,
      child: StatusPanel(
        simTime: ref.watch(simTimeProvider),
        date: date,
        status: day.hasError && !day.hasValue ? TimetableStatus.failed : StatusPanel.statusOf(value),
        feedVersion: value?.feedVersion,
        onLines: () => context.go(linesPath),
        onSearch: value == null ? null : () => _openSearch(context, ref, value),
        onSettings: () => context.go(settingsPath),
        realTime: ref.watch(simControlsProvider).realTime,
        onRealTimeChanged: ref.read(simControlsProvider.notifier).setRealTime,
        estimatedLines: value == null || !value.schedule.feedCoversDate
            ? const []
            : [
                for (final line in value.metroLines)
                  if (value.schedule.sources[line.id] == TimetableSource.synthetic) line.id,
                if (shown != null &&
                    value.line(shown)?.mode != TransitMode.metro &&
                    value.schedule.sources[shown] == TimetableSource.synthetic)
                  shown,
                for (final line in ref.watch(nearbyEstimatedLinesProvider))
                  if (line != shown) line,
              ],
        diagnostics: !ref.watch(diagnosticsProvider) || value == null
            ? null
            : [
                'day built in ${value.buildTime.inMilliseconds} ms, ${value.schedule.trips.length} trips',
                if (stats != null) ...[
                  'positions ${stats.positionsMs.toStringAsFixed(1)} ms, map: ${stats.shown} vehicles',
                  'update ${stats.averageUpdateMs.toStringAsFixed(1)} ms, '
                      '${stats.interval == Duration.zero ? 'every frame' : 'every ${stats.interval.inMilliseconds} ms'}, '
                      '${stats.skipped} frames skipped${stats.failed > 0 ? ', ${stats.failed} failed' : ''}',
                  'view ${stats.viewKm2?.toStringAsFixed(1) ?? '?'} km², ${stats.nearby} surface vehicles close up',
                ],
                if (value.gtfsError != null)
                  'GTFS error: ${value.gtfsError}${value.gtfsLoaded ? ' (the saved copy is used)' : ''}',
              ].join('\n'),
      ),
    );
  }
}

Future<void> _openSearch(BuildContext context, WidgetRef ref, ServiceDay day) async {
  final l10n = AppLocalizations.of(context);
  final index = await ref.read(placeIndexProvider(day.date).future);
  if (!context.mounted) return;
  final id = await showSearch<String?>(
    context: context,
    delegate: PlaceSearchDelegate(index: index, lineModes: day.lineModes, l10n: l10n),
  );
  if (id != null) ref.read(selectionProvider.notifier).select(StationSelection(id, focus: true));
}

/// In place of the map when the browser has no WebGL: says so, and what still works. The panels
/// stay on top of it.
class _NoMap extends StatelessWidget {
  const _NoMap();

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    return ColoredBox(
      color: p.surface2,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(
              AppLocalizations.of(context).mapUnavailable,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600, color: p.fg2),
            ),
          ),
        ),
      ),
    );
  }
}

/// The line shown on the map, under the status panel: a tap reopens its details, the cross
/// hides it (the Lite app deselected it in its list).
class _ShownLineChip extends ConsumerWidget {
  const _ShownLineChip({required this.lineId});

  final String lineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final day = ref.watch(serviceDayProvider(ref.watch(serviceDateProvider))).value;
    final mode = day?.line(lineId)?.mode ?? TransitMode.bus;
    return Material(
      color: p.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: p.hair),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Flexible: with large text the name wraps instead of pushing the cross out.
          Flexible(
            child: InkWell(
              onTap: () => ref.read(selectionProvider.notifier).select(LineSelection(lineId)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(child: LineBadge(lineId, mode: mode, size: 24)), // named next
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l.linesName(lineId),
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.fg),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: l.lineHide(lineId),
            icon: const Icon(Icons.close, size: 20),
            onPressed: ref.read(shownLineProvider.notifier).hide,
          ),
        ],
      ),
    );
  }
}
