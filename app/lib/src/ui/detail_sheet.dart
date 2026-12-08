import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/service_day.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import 'departure_board.dart';
import 'line_badge.dart';
import 'line_details.dart';

/// Width from which the details open in a side panel, as on the Lite app's desktop layout;
/// below it they open in a bottom sheet (Material's expanded window class starts at 840 dp).
const sidePanelMinWidth = 840.0;

/// The side panel's width; it sits 12 dp from the screen's edges.
const sidePanelWidth = 380.0;

/// The selected station, vehicle or line: a side panel on wide screens, a draggable bottom
/// sheet on phones (half height, up to nearly full; dragging it down closes it). The keyboard
/// focus moves into the details when they open (Tab reaches their close button first), and
/// Escape closes them.
class DetailSheet extends ConsumerStatefulWidget {
  const DetailSheet({super.key});

  @override
  ConsumerState<DetailSheet> createState() => _DetailSheetState();
}

class _DetailSheetState extends ConsumerState<DetailSheet> {
  static const _closeAt = 0.16;

  final _focus = FocusScopeNode(debugLabel: 'details');

  /// The selection the focus was last moved for.
  Selection? _focused;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _close() => ref.read(selectionProvider.notifier).select(null);

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(selectionProvider);
    if (selection != _focused) {
      _focused = selection;
      if (selection != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _focused == selection) _focus.requestFocus();
        });
      }
    }
    if (selection == null) return const SizedBox.shrink();
    final details = switch (selection) {
      StationSelection(:final placeId) => StationDetails(key: ValueKey(placeId), placeId: placeId),
      VehicleSelection(:final tripId) => VehicleDetails(key: ValueKey(tripId), tripId: tripId),
      LineSelection(:final lineId) => LineDetails(key: ValueKey('line $lineId'), lineId: lineId),
    };
    final content = Actions(
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            _close();
            return null;
          },
        ),
      },
      child: FocusScope(node: _focus, child: details),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= sidePanelMinWidth) {
          return Align(
            alignment: Alignment.topRight,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: sidePanelWidth,
                  child: _Panel(
                    // Keyed by the selection: other details open at their top.
                    child: SingleChildScrollView(
                      key: ValueKey(selection),
                      padding: const EdgeInsets.all(16),
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return NotificationListener<DraggableScrollableNotification>(
          onNotification: (n) {
            if (n.extent <= _closeAt + 0.01) _close();
            return false;
          },
          // Keyed by the selection: other details open at their top, at half height.
          child: DraggableScrollableSheet(
            key: ValueKey(selection),
            initialChildSize: 0.45,
            minChildSize: _closeAt,
            maxChildSize: 0.92,
            snap: true,
            snapSizes: const [0.45],
            builder: (context, scroll) => _Panel(
              child: SingleChildScrollView(
                controller: scroll,
                // Above the gesture bar or home indicator once scrolled to the end.
                padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const _Handle(), content]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    // Keeps clicks, drags and the wheel away from the map under it on the web (see MapScreen).
    return PointerInterceptor(
      child: Material(
        color: p.panel,
        elevation: 8,
        shadowColor: const Color(0x66111418),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: p.hair),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle();

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        width: 36,
        height: 4,
        decoration: BoxDecoration(color: p.hair, borderRadius: BorderRadius.circular(2)),
      ),
    );
  }
}

/// A metro station or surface stop: name, lines, the per-line notice of ADR 0006, the board.
class StationDetails extends ConsumerWidget {
  const StationDetails({super.key, required this.placeId});

  final String placeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final day = ref.watch(serviceDayProvider(ref.watch(serviceDateProvider))).value;
    MetroStationShape? station;
    for (final s in day?.metroStations ?? const <MetroStationShape>[]) {
      if (s.place.id == placeId) station = s;
    }
    // A metro station shows its drawn lines; a surface stop the lines that serve it today.
    final name = station?.place.name ?? day?.engine.places[placeId]?.name ?? '';
    final lines = station?.lines ?? day?.placeLines[placeId] ?? const <String>[];
    TransitMode modeOf(String line) => day?.lineModes[line] ?? TransitMode.metro;
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3);
    final estimated = [
      if (day != null && day.schedule.feedCoversDate)
        for (final line in lines)
          if (day.schedule.sources[line] == TimetableSource.synthetic) line,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  name,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: p.fg),
                ),
              ),
            ),
            IconButton(
              tooltip: l.panelClose,
              icon: const Icon(Icons.close),
              onPressed: () => ref.read(selectionProvider.notifier).select(null),
            ),
          ],
        ),
        if (lines.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final line in lines) LineBadge(line, mode: modeOf(line))]),
        ],
        for (final line in estimated)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LineBadge(line, mode: modeOf(line), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.noticeLineEstimated,
                    style: TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: p.warn),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Text(l.panelDepartures, style: label),
        const SizedBox(height: 4),
        if (day == null)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          DepartureBoard(day: day, placeId: placeId),
      ],
    );
  }
}

/// "N min" ("~N min" when [estimated], ADR 0006), or "< 1 min" under a minute (Lite app).
String minutesLabel(AppLocalizations l, num seconds, {bool estimated = false}) =>
    seconds < 60 ? l.panelLessThanMinute : '${estimated ? '~' : ''}${l.panelMinutes(jsRound(seconds / 60))}';

String modeName(AppLocalizations l, TransitMode mode) => switch (mode) {
  TransitMode.metro => l.modeMetro,
  TransitMode.tram => l.modeTram,
  TransitMode.trolleybus => l.modeFilobus,
  TransitMode.bus => l.modeBus,
};

/// A vehicle, as in the Lite app: line and destination, segment speed, arrival at the
/// terminus, progress towards the next stop (or where it is stopped), the next 8 stops.
/// Times of an estimated line carry "~" (ADR 0006). The map screen follows it with the camera.
class VehicleDetails extends ConsumerWidget {
  const VehicleDetails({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final day = ref.watch(serviceDayProvider(ref.watch(serviceDateProvider))).value;
    final now = ref.watch(simTimeProvider);
    VehicleState? v;
    for (final candidate in day?.engine.activeVehicles(now) ?? const <VehicleState>[]) {
      if (candidate.tripId == tripId) v = candidate;
    }
    if (day == null) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (v == null) return const SizedBox(height: 120); // closing: the trip has ended
    final trip = v.trip;
    final places = day.engine.places;
    String name(String id) => places[id]?.name ?? id;
    final approx = day.schedule.sources[trip.lineId] == TimetableSource.synthetic ? '~' : '';
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3);
    const mono = TextStyle(fontFamily: fontMono, fontFeatures: [FontFeature.tabularFigures()]);
    final next = v.nextStopId;
    final first = next == null ? v.stopIndex : v.stopIndex + 1;
    final upcoming = [for (var i = first; i < trip.length && i < first + 8; i++) i];

    Widget box(String title, String value) => Expanded(
      child: DataBox(title: title, value: value, semanticValue: spokenEstimate(l, value)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            LineBadge(trip.lineId, mode: trip.mode, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  l.panelVehicleTo(modeName(l, trip.mode), trip.to),
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3, color: p.fg),
                ),
              ),
            ),
            IconButton(
              tooltip: l.panelClose,
              icon: const Icon(Icons.close),
              onPressed: () => ref.read(selectionProvider.notifier).select(null),
            ),
          ],
        ),
        // ADR 0006: under a valid feed, a line past its coverage says why its times are marked.
        if (day.schedule.feedCoversDate && approx.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              l.noticeLineEstimated,
              style: TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: p.warn),
            ),
          ),
        const SizedBox(height: 10),
        Row(
          children: [
            box(l.panelSpeed, v.status == VehicleStatus.stopped ? l.vehiclesStopped : '${v.speed} km/h'),
            const SizedBox(width: 8),
            box(l.panelTerminusArrival, '$approx${formatClock(trip.endTime, withSeconds: false)}'),
          ],
        ),
        const SizedBox(height: 12),
        if (v.status == VehicleStatus.moving && next != null) ...[
          // Surface stop names are long ("V.le Isonzo, 4 dopo P.le Lodi"): half the row each.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(name(v.currentStopId), style: TextStyle(fontSize: 12.5, color: p.fg2)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name(next),
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12.5, color: p.fg2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: v.segmentProgress,
              minHeight: 6,
              color: p.lineColor(trip.lineId, trip.mode),
              backgroundColor: p.hair,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            l.panelNextStop(minutesLabel(l, v.secondsToNext, estimated: approx.isNotEmpty)),
            semanticsLabel: spokenEstimate(
              l,
              l.panelNextStop(minutesLabel(l, v.secondsToNext, estimated: approx.isNotEmpty)),
            ),
            textAlign: TextAlign.end,
            style: mono.copyWith(fontSize: 11.5, color: p.fg2),
          ),
        ] else
          Text(
            l.panelStoppedAt(name(v.currentStopId)),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.fg),
          ),
        const SizedBox(height: 14),
        Text(l.panelUpcoming, style: label),
        const SizedBox(height: 4),
        for (final i in upcoming)
          Container(
            constraints: const BoxConstraints(minHeight: 40),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.hair)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(name(trip.stopIds[i]), style: TextStyle(fontSize: 14, color: p.fg)),
                ),
                Text(
                  '$approx${formatClock(trip.arrivals[i], withSeconds: false)}',
                  semanticsLabel: spokenEstimate(l, '$approx${formatClock(trip.arrivals[i], withSeconds: false)}'),
                  style: mono.copyWith(fontSize: 13, color: p.fg2),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A labelled value of the details (the Lite app's data boxes).
class DataBox extends StatelessWidget {
  const DataBox({super.key, required this.title, required this.value, this.mono = true, this.semanticValue});

  final String title;
  final String value;

  /// What a screen reader says for [value] when it differs (estimated values: "about").
  final String? semanticValue;

  /// Figures in IBM Plex Mono; names in the text font.
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(3)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            semanticsLabel: semanticValue,
            style: mono
                ? TextStyle(
                    fontFamily: fontMono,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: p.fg,
                  )
                : TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.fg),
          ),
        ],
      ),
    );
  }
}
