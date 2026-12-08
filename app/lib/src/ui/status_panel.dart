import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/service_day.dart';
import '../theme/noorda.dart';

/// What the status panel shows about the timetable (ADR 0006 notices).
enum TimetableStatus { loading, official, estimated, failed }

/// Clock, service date and where the times come from. Positions are always simulated:
/// the panel says so (PRODUCT.md, brand commitments).
class StatusPanel extends StatelessWidget {
  const StatusPanel({
    super.key,
    required this.simTime,
    required this.date,
    required this.status,
    this.feedVersion,
    this.estimatedLines = const [],
    this.diagnostics,
    this.realTime,
    this.onRealTimeChanged,
    this.onLines,
    this.onSearch,
    this.onSettings,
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

  /// The real-time switch (off: time travel); hidden when [onRealTimeChanged] is null.
  final bool? realTime;
  final ValueChanged<bool>? onRealTimeChanged;

  /// Opens the lines list; the button is hidden when null.
  final VoidCallback? onLines;

  /// Opens the places search; the button is hidden when null.
  final VoidCallback? onSearch;

  /// Opens the settings (style, language, about); the button is hidden when null.
  final VoidCallback? onSettings;

  static TimetableStatus statusOf(ServiceDay? day) => switch (day) {
    null => TimetableStatus.loading,
    final d when d.schedule.feedCoversDate => TimetableStatus.official,
    _ => TimetableStatus.estimated,
  };

  static String dayTypeLabel(AppLocalizations l, DayType type) => switch (type) {
    DayType.weekday => l.dayL,
    DayType.saturday => l.dayS,
    DayType.holiday => l.dayF,
  };

  /// "Wed 9 Dec 2026" / "mer 9 dic 2026".
  static String dateLabel(BuildContext context, CivilDate date) => DateFormat(
    'EEE d MMM y',
    Localizations.localeOf(context).toLanguageTag(),
  ).format(DateTime(date.year, date.month, date.day));

  @override
  Widget build(BuildContext context) {
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final l = AppLocalizations.of(context);
    final notice = TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: p.warn);
    final dateStyle = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: p.fg3);
    final source = switch (status) {
      TimetableStatus.loading => l.statusLoading,
      TimetableStatus.official => feedVersion == null ? l.statusOfficial : l.statusOfficialRelease(feedVersion!),
      TimetableStatus.estimated => l.noticeAppEstimated,
      TimetableStatus.failed => l.statusFailed,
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
                  Row(
                    children: [
                      // One line: with large text the clock shrinks to fit rather than break.
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            formatClock(simTime),
                            maxLines: 1,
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
                        ),
                      ),
                      if (onLines != null)
                        IconButton(tooltip: l.linesOpen, icon: const Icon(Icons.route_outlined), onPressed: onLines),
                      if (onSearch != null)
                        IconButton(tooltip: l.searchOpen, icon: const Icon(Icons.search), onPressed: onSearch),
                      if (onSettings != null)
                        IconButton(
                          tooltip: l.settingsOpen,
                          icon: const Icon(Icons.settings_outlined),
                          onPressed: onSettings,
                        ),
                    ],
                  ),
                  // Date and day type set apart by space, as on the Lite app's signage-like labels.
                  MergeSemantics(
                    child: Wrap(
                      spacing: 10,
                      children: [
                        for (final part in [dateLabel(context, date), dayTypeLabel(l, dayTypeForServiceDate(date))])
                          Text(part, style: dateStyle),
                      ],
                    ),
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
                    Text(l.noticeLinesEstimated(estimatedLines.length, estimatedLines.join(', ')), style: notice),
                  const SizedBox(height: 4),
                  Text(
                    l.statusSimulated,
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: p.fg3),
                  ),
                  if (onRealTimeChanged != null)
                    MergeSemantics(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              l.headerRealtime,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.fg),
                            ),
                          ),
                          Switch(value: realTime ?? true, onChanged: onRealTimeChanged, activeTrackColor: p.accent),
                        ],
                      ),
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
