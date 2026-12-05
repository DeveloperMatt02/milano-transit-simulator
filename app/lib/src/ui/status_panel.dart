import 'package:flutter/material.dart';
import 'package:transit_core/transit_core.dart';

import '../sim/service_day.dart';
import '../theme/noorda.dart';

/// What the status panel shows about the timetable (ADR 0006 notices).
enum TimetableStatus { loading, official, estimated, failed }

/// Clock, service date and where the times come from. Positions are always simulated:
/// the panel says so (PRODUCT.md, brand commitments). Text in English until IT/EN lands (F4).
class StatusPanel extends StatelessWidget {
  const StatusPanel({
    super.key,
    required this.simTime,
    required this.date,
    required this.status,
    this.feedVersion,
    this.estimatedLines = const [],
    this.diagnostics,
  });

  final double simTime;
  final CivilDate date;
  final TimetableStatus status;
  final String? feedVersion;

  /// Lines on the map with estimated times although the official timetable is valid today
  /// (past their coverage): the per-line notice of ADR 0006.
  final List<String> estimatedLines;

  /// Measurements shown on request (tap on the panel).
  final String? diagnostics;

  static TimetableStatus statusOf(ServiceDay? day) => switch (day) {
    null => TimetableStatus.loading,
    final d when d.schedule.feedCoversDate => TimetableStatus.official,
    _ => TimetableStatus.estimated,
  };

  static const _dayTypes = {
    DayType.weekday: 'weekday',
    DayType.saturday: 'Saturday',
    DayType.holiday: 'Sunday/holiday',
  };

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final notice = TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: p.warn);
    final source = switch (status) {
      TimetableStatus.loading => 'Loading the timetable…',
      TimetableStatus.official => 'ATM official timetable${feedVersion == null ? '' : ' · release $feedVersion'}',
      TimetableStatus.estimated =>
        'Official timetable not available: every line shows estimated times (winter 2024–25 service levels).',
      TimetableStatus.failed => 'The timetable could not be loaded. Retrying…',
    };
    final warning = status == TimetableStatus.estimated || status == TimetableStatus.failed;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.hair),
        boxShadow: const [
          BoxShadow(color: Color(0x0F111418), blurRadius: 2, offset: Offset(0, 1)),
          BoxShadow(color: Color(0x1A111418), blurRadius: 28, offset: Offset(0, 10)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ColoredBox(color: p.brand, child: const SizedBox(height: 6)),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatClock(simTime),
                    style: TextStyle(
                      fontFamily: fontMono,
                      fontSize: 28,
                      height: 1.15,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.5,
                      color: p.clock,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${date.toIso()} · ${_dayTypes[dayTypeForServiceDate(date)]}',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (status == TimetableStatus.loading) ...[
                        SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: p.fg2)),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          source,
                          style: warning ? notice : TextStyle(fontSize: 12.5, height: 1.35, color: p.fg2),
                        ),
                      ),
                    ],
                  ),
                  if (status == TimetableStatus.official && estimatedLines.isNotEmpty)
                    Text(
                      'Estimated times on ${estimatedLines.join(', ')}: the official timetable does not cover '
                      '${estimatedLines.length == 1 ? 'this line' : 'these lines'} today.',
                      style: notice,
                    ),
                  const SizedBox(height: 4),
                  Text(
                    'Simulated positions, not live',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: p.fg3),
                  ),
                  if (diagnostics != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      diagnostics!,
                      style: TextStyle(
                        fontFamily: fontMono,
                        fontSize: 10.5,
                        color: p.fg2,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
