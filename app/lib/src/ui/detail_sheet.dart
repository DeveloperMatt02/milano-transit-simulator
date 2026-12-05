import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/service_day.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import 'departure_board.dart';
import 'line_badge.dart';

/// Width from which the details open in a side panel, as on the Lite app's desktop layout;
/// below it they open in a bottom sheet (Material's expanded window class starts at 840 dp).
const sidePanelMinWidth = 840.0;

/// The selected station (vehicles and lines follow in the next F4 steps): a side panel on wide
/// screens, a draggable bottom sheet on phones (half height, up to nearly full; dragging it
/// down closes it).
class DetailSheet extends ConsumerWidget {
  const DetailSheet({super.key});

  static const _closeAt = 0.16;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selection = ref.watch(selectionProvider);
    if (selection == null) return const SizedBox.shrink();
    final content = switch (selection) {
      StationSelection(:final placeId) => StationDetails(key: ValueKey(placeId), placeId: placeId),
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= sidePanelMinWidth) {
          return Align(
            alignment: Alignment.topRight,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: 380,
                  child: _Panel(
                    child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: content),
                  ),
                ),
              ),
            ),
          );
        }
        return NotificationListener<DraggableScrollableNotification>(
          onNotification: (n) {
            if (n.extent <= _closeAt + 0.01) ref.read(selectionProvider.notifier).select(null);
            return false;
          },
          child: DraggableScrollableSheet(
            initialChildSize: 0.45,
            minChildSize: _closeAt,
            maxChildSize: 0.92,
            snap: true,
            snapSizes: const [0.45],
            builder: (context, scroll) => _Panel(
              child: SingleChildScrollView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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
    return Material(
      color: p.panel,
      elevation: 8,
      shadowColor: const Color(0x66111418),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: p.hair),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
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

/// A metro station: name, lines, the per-line notice of ADR 0006, the departure board.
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
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3);
    final estimated = [
      if (day != null && day.schedule.feedCoversDate)
        for (final line in station?.lines ?? const <String>[])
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
                  station?.place.name ?? '',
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
        if (station != null) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final line in station.lines) LineBadge(line)]),
        ],
        for (final line in estimated)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LineBadge(line, size: 20),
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
