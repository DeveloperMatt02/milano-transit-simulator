import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/service_day.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';
import 'line_badge.dart';

/// Wait and arrival texts of a board row, as in the Lite app; estimated times get a "~"
/// (ADR 0006: `~4 min`, `~14:32`).
({String status, String clock}) departureTexts(AppLocalizations l, Departure d, {required bool estimated}) {
  final approx = estimated ? '~' : '';
  final status = d.atPlatform
      ? l.panelAtPlatform
      : d.waitSeconds < 60
      ? l.panelArriving
      : '$approx${l.panelMinutes(jsRound(d.waitSeconds / 60))}';
  return (status: status, clock: l.panelArrivalAt('$approx${formatClock(d.arrivalTime, withSeconds: false)}'));
}

/// What a screen reader says for a text with estimated values: "about 4 min" for "~4 min",
/// "arr. about 14:32" for "arr. ~14:32" (the "~" of ADR 0006 would be read as "tilde").
String spokenEstimate(AppLocalizations l, String text) =>
    text.replaceAllMapped(RegExp(r'~(\S+)'), (m) => l.a11yAbout(m[1]!));

/// Next departures from a place, refreshed with the clock (about four times a second).
class DepartureBoard extends ConsumerWidget {
  const DepartureBoard({super.key, required this.day, required this.placeId, this.maxRows = 16});

  final ServiceDay day;
  final String placeId;
  final int maxRows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final departures = day.engine.departures(placeId, ref.watch(simTimeProvider)).take(maxRows).toList();
    if (departures.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(l.panelNoDepartures, style: TextStyle(color: p.fg2)),
      );
    }
    return Column(
      children: [
        for (final d in departures)
          _Row(
            departure: d,
            texts: departureTexts(l, d, estimated: day.schedule.sources[d.lineId] == TimetableSource.synthetic),
            destination: l.panelTo(d.destination),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.departure, required this.texts, required this.destination});

  final Departure departure;
  final ({String status, String clock}) texts;
  final String destination;

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    const mono = TextStyle(fontFamily: fontMono, fontFeatures: [FontFeature.tabularFigures()]);
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.hair)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 6),
        // With large text the times wrap within at most 40% of the row instead of pushing it
        // past the edge.
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              LineBadge(departure.lineId, mode: departure.trip.mode),
              const SizedBox(width: 10),
              Expanded(
                // No line limit: one would end a long name with an ellipsis (F4 review N2).
                child: Text(
                  destination,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.fg),
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      texts.status,
                      textAlign: TextAlign.end,
                      semanticsLabel: spokenEstimate(AppLocalizations.of(context), texts.status),
                      style: mono.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: departure.atPlatform ? p.ok : p.accent,
                      ),
                    ),
                    Text(
                      texts.clock,
                      textAlign: TextAlign.end,
                      semanticsLabel: spokenEstimate(AppLocalizations.of(context), texts.clock),
                      style: mono.copyWith(fontSize: 11, color: p.fg2),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
