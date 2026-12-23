import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/service_day.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import 'adaptive.dart';
import 'detail_sheet.dart' show DataBox;
import 'line_badge.dart';
import 'line_details.dart';

/// Every line of the service day, as the Lite app's lines tab (one list here, metro first):
/// filters by kind, a search on the line number, the vehicles running at the time shown on the
/// map, and whether the times are estimated (ADR 0006). Choosing a line draws it on the map and
/// opens its details. The list ends with the Lite app's network statistics (F4 review L4).
class LinesScreen extends ConsumerStatefulWidget {
  const LinesScreen({super.key});

  @override
  ConsumerState<LinesScreen> createState() => _LinesScreenState();
}

class _LinesScreenState extends ConsumerState<LinesScreen> {
  /// Null: every kind.
  TransitMode? _mode;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final day = ref.watch(serviceDayProvider(ref.watch(serviceDateProvider))).value;
    final shown = ref.watch(shownLineProvider);
    final query = _query.trim().toLowerCase();
    final lines = [
      for (final line in day?.lines ?? const <LineInfo>[])
        if ((_mode == null || line.mode == _mode) && (query.isEmpty || line.id.toLowerCase().contains(query))) line,
    ];
    // Counted once, at the time the map shows (the map's clock pauses under this page).
    final counts = day?.engine.activeCountsByLine(ref.watch(simTimeProvider)) ?? const <String, int>{};

    return Scaffold(
      appBar: AppBar(title: Text(l.linesOpen)),
      // Held sideways, clear of a camera cutout on either side.
      body: SafeArea(
        top: false,
        bottom: false,
        // The search, the filters and the notice scroll away with the list (author's decision,
        // 2026-12-23): fixed, at text ×2 on a small phone they left the list 113 dp.
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText: l.linesSearchPlaceholder,
                        prefixIcon: const Icon(Icons.search),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      textInputAction: TextInputAction.search,
                      onChanged: (text) => setState(() => _query = text),
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(
                      children: [
                        for (final (mode, label) in [
                          (null, l.filterAll),
                          (TransitMode.metro, l.filterMetro),
                          (TransitMode.tram, l.filterTram),
                          (TransitMode.trolleybus, l.filterFilobus),
                          (TransitMode.bus, l.filterBus),
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: ChoiceChip(
                              side: chipFocusRing(context),
                              label: Text(label),
                              selected: _mode == mode,
                              onSelected: (_) => setState(() => _mode = mode),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (day != null && !day.schedule.feedCoversDate)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      child: Text(
                        l.noticeAppEstimated,
                        style: TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: p.warn),
                      ),
                    ),
                  Divider(height: 1, color: p.hair),
                  if (day != null && lines.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(l.linesNone, style: TextStyle(color: p.fg2)),
                    ),
                ],
              ),
            ),
            if (day == null)
              const SliverFillRemaining(hasScrollBody: false, child: Center(child: Spinner()))
            else if (lines.isNotEmpty)
              // Clear of the system bar at the end, as a ListView does by itself.
              SliverPadding(
                padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                sliver: SliverList.separated(
                  itemCount: lines.length + 1,
                  separatorBuilder: (_, _) => Divider(height: 1, color: p.hair),
                  itemBuilder: (context, i) => i == lines.length
                      ? _NetworkStats(day: day, running: counts.values.fold(0, (sum, n) => sum + n))
                      : _LineRow(
                          line: lines[i],
                          running: counts[lines[i].id] ?? 0,
                          // Per line only while the official timetable is valid: otherwise the
                          // app-wide notice above covers every line (ADR 0006).
                          estimated: day.schedule.feedCoversDate && lines[i].source == TimetableSource.synthetic,
                          selected: lines[i].id == shown,
                          onTap: () {
                            ref.read(shownLineProvider.notifier).show(lines[i].id);
                            context.go('/');
                          },
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The whole network on the service day, whatever the filters: vehicles running at the time the
/// map shows, trips scheduled, metro stations and surface stops with a trip.
class _NetworkStats extends StatelessWidget {
  const _NetworkStats({required this.day, required this.running});

  final ServiceDay day;
  final int running;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final number = NumberFormat.decimalPattern(l.localeName);
    final stops = day.placeLines.values
        .where((lines) => lines.any((id) => day.lineModes[id] != TransitMode.metro))
        .length;
    // Read as one: "Scheduled trips, 1,234".
    Widget box(String title, int value) => Expanded(
      child: MergeSemantics(
        child: DataBox(title: title.toUpperCase(), value: number.format(value)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l.statsTitle.toUpperCase(),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              box(l.statsRunning, running),
              const SizedBox(width: 8),
              box(l.statsTripsToday, day.schedule.trips.length),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              box(l.statsStations, day.metroStations.length),
              const SizedBox(width: 8),
              box(l.statsStops, stops),
            ],
          ),
        ],
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.line,
    required this.running,
    required this.estimated,
    required this.selected,
    required this.onTap,
  });

  final LineInfo line;
  final int running;
  final bool estimated;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    const status = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8);
    final (statusText, statusColor) = !line.hasTimetable
        ? (l.linesNoTimetable, p.fg3)
        : running > 0
        ? (l.linesInService, p.ok)
        : (l.linesNotRunning, p.fg3);
    return ListTile(
      minTileHeight: 60,
      selected: selected,
      selectedTileColor: p.surface2,
      // The badge repeats the title ("Line 90") for screen readers.
      leading: ExcludeSemantics(
        child: SizedBox(
          width: 48,
          child: Align(
            alignment: Alignment.centerLeft,
            child: LineBadge(line.id, mode: line.mode, size: 30),
          ),
        ),
      ),
      title: Text(
        l.linesName(line.id),
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.fg),
      ),
      // Kind, status and the estimated-times flag set apart by space, not by separators.
      subtitle: Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(lineTypeName(l, line.mode), style: TextStyle(fontSize: 12.5, color: p.fg2)),
          Text(statusText, style: status.copyWith(color: statusColor)),
          if (estimated) Text(l.linesEstimated, style: status.copyWith(color: p.warn)),
        ],
      ),
      trailing: line.hasTimetable
          ? Text(
              l.vehiclesCount(running),
              style: TextStyle(
                fontFamily: fontMono,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontSize: 13,
                color: p.fg2,
              ),
            )
          : null,
      onTap: onTap,
    );
  }
}
