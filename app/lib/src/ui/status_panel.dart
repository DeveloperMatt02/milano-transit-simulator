import 'package:flutter/material.dart';
import 'package:transit_core/transit_core.dart';

import '../sim/service_day.dart';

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
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final source = switch (status) {
      TimetableStatus.loading => 'Loading the timetable…',
      TimetableStatus.official => 'ATM official timetable${feedVersion == null ? '' : ' · release $feedVersion'}',
      TimetableStatus.estimated =>
        'Official timetable not available: every line shows estimated times (winter 2024–25 service levels).',
      TimetableStatus.failed => 'The timetable could not be loaded. Retrying…',
    };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatClock(simTime),
              style: text.headlineMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Text('${date.toIso()} · ${_dayTypes[dayTypeForServiceDate(date)]}', style: text.bodyMedium),
            const SizedBox(height: 6),
            Row(
              children: [
                if (status == TimetableStatus.loading) ...[
                  const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    source,
                    style: text.bodySmall?.copyWith(
                      color: status == TimetableStatus.official || status == TimetableStatus.loading
                          ? null
                          : theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
            if (status == TimetableStatus.official && estimatedLines.isNotEmpty)
              Text(
                'Estimated times on ${estimatedLines.join(', ')}: the official timetable does not cover '
                '${estimatedLines.length == 1 ? 'this line' : 'these lines'} today.',
                style: text.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            Text('Simulated positions, not live', style: text.labelSmall),
            if (diagnostics != null) ...[
              const SizedBox(height: 6),
              Text(diagnostics!, style: text.labelSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ],
        ),
      ),
    );
  }
}
