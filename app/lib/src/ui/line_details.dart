import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/service_day.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import 'departure_board.dart';
import 'detail_sheet.dart';
import 'line_badge.dart';

/// The kind of a line as the Lite app's lists name it (Metro, Tram, Trolleybus, Bus).
String lineTypeName(AppLocalizations l, TransitMode mode) => switch (mode) {
  TransitMode.metro => l.filterMetro,
  TransitMode.tram => l.filterTram,
  TransitMode.trolleybus => l.filterFilobus,
  TransitMode.bus => l.filterBus,
};

/// A line, as the Lite app's line panel: vehicles running and current frequency, termini, the
/// vehicles running (each opens and follows the vehicle, as the Lite app's vehicles tab: the
/// way to a vehicle without the map, for keyboards and screen readers), the stops of its main
/// direction (each opens its board, the line stays on the map). Everything comes from the
/// day's trips ([LineRoutes]); the notices follow ADR 0006.
class LineDetails extends ConsumerWidget {
  const LineDetails({super.key, required this.lineId});

  final String lineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final day = ref.watch(serviceDayProvider(ref.watch(serviceDateProvider))).value;
    final now = ref.watch(simTimeProvider);
    if (day == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final info = day.line(lineId);
    final mode = info?.mode ?? day.lineModes[lineId] ?? TransitMode.bus;
    final routes = lineRoutesOf(day, lineId);
    final places = day.engine.places;
    String name(String id) => places[id]?.name ?? id;
    final headway = routes.headway(now);
    final termini = routes.termini;
    final estimated = day.schedule.feedCoversDate && info?.source == TimetableSource.synthetic;
    final approx = day.schedule.sources[lineId] == TimetableSource.synthetic;
    final vehicles =
        [
          for (final v in day.engine.activeVehicles(now))
            if (v.lineId == lineId) v,
        ]..sort(
          (a, b) => a.trip.to.compareTo(b.trip.to) != 0
              ? a.trip.to.compareTo(b.trip.to)
              : a.trip.startTime.compareTo(b.trip.startTime),
        );
    Widget row({required VoidCallback onTap, required Widget child}) => MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: p.hair)),
            ),
            child: child,
          ),
        ),
      ),
    );
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3);
    final notice = TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: p.warn);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            // The name follows: the badge would make screen readers say the line twice.
            ExcludeSemantics(child: LineBadge(lineId, mode: mode, size: 30)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      l.linesName(lineId),
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: p.fg),
                    ),
                  ),
                  Text(lineTypeName(l, mode), style: TextStyle(fontSize: 13, color: p.fg2)),
                ],
              ),
            ),
            IconButton(
              tooltip: l.panelClose,
              icon: const Icon(Icons.close),
              onPressed: () => ref.read(selectionProvider.notifier).select(null),
            ),
          ],
        ),
        if (info != null && !info.hasTimetable)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(l.lineNoTimetable, style: notice),
          )
        else if (estimated)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(l.noticeLineEstimated, style: notice),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DataBox(title: l.panelRunning, value: '${day.engine.countActive(lineId, now)}'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DataBox(
                title: l.panelFrequency,
                value: headway == null ? l.panelNoService : l.panelEvery(jsRound(headway / 60)),
                semanticValue: headway == null
                    ? null
                    : l.a11yAbout(l.panelEvery(jsRound(headway / 60)).replaceFirst('~', '')),
              ),
            ),
          ],
        ),
        if (termini != null) ...[
          const SizedBox(height: 8),
          DataBox(
            title: l.panelTermini,
            // One per line: surface stop names are long, and the bundled fonts have no "⇄".
            value: termini.$1 == termini.$2 ? name(termini.$1) : '${name(termini.$1)}\n${name(termini.$2)}',
            mono: false,
          ),
        ],
        if (vehicles.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(l.panelVehiclesList, style: label),
          const SizedBox(height: 4),
          for (final v in vehicles)
            row(
              onTap: () => ref.read(selectionProvider.notifier).select(VehicleSelection(v.tripId)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l.panelTo(v.trip.to),
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.fg),
                          ),
                          Text(
                            v.status == VehicleStatus.moving && v.nextStopId != null
                                ? l.vehiclesNextStop(name(v.nextStopId!))
                                : l.panelStoppedAt(name(v.currentStopId)),
                            style: TextStyle(fontSize: 12.5, color: p.fg2),
                          ),
                        ],
                      ),
                    ),
                    if (v.status == VehicleStatus.moving && v.nextStopId != null)
                      Text(
                        minutesLabel(l, v.secondsToNext, estimated: approx),
                        semanticsLabel: spokenEstimate(l, minutesLabel(l, v.secondsToNext, estimated: approx)),
                        style: TextStyle(
                          fontFamily: fontMono,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontSize: 13,
                          color: p.fg2,
                        ),
                      ),
                    Icon(Icons.chevron_right, size: 18, color: p.accent),
                  ],
                ),
              ),
            ),
        ],
        // No timetable at all: the notice above says so, and there are no stops to list.
        if (info?.hasTimetable ?? true) ...[
          const SizedBox(height: 14),
          Text(mode == TransitMode.metro ? l.panelStationsList : l.panelStopsList, style: label),
          const SizedBox(height: 4),
          if (routes.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(l.lineNoTrips, style: TextStyle(fontSize: 14, color: p.fg2)),
            ),
        ],
        for (final stop in routes.stops)
          row(
            onTap: () => ref.read(selectionProvider.notifier).select(StationSelection(stop)),
            child: Row(
              children: [
                Expanded(
                  child: Text(name(stop), style: TextStyle(fontSize: 14, color: p.fg)),
                ),
                Text(
                  l.panelShow,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.accent),
                ),
                Icon(Icons.chevron_right, size: 18, color: p.accent),
              ],
            ),
          ),
      ],
    );
  }
}
