import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:transit_core/transit_core.dart';

import '../../l10n/app_localizations.dart';
import '../sim/time_travel.dart';
import '../state/providers.dart';
import '../theme/noorda.dart';

/// Time travel, shown when real time is off (Lite app's timeline): play/pause, speed up to 60×,
/// the date (shortcuts and a calendar, author's decision), a slider over the service day
/// (03:00 → 03:00) and the Lite app's scenarios.
class TimelineBar extends ConsumerWidget {
  const TimelineBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controls = ref.watch(simControlsProvider);
    if (controls.realTime) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final p = Theme.of(context).extension<TransitPalette>() ?? noordaLight;
    final notifier = ref.read(simControlsProvider.notifier);
    final date = ref.watch(serviceDateProvider);
    final simTime = ref.watch(simTimeProvider);
    final today = ref.read(clockProvider).milanNow.serviceDate;
    final shortcuts = shortcutDates(today);
    const mono = TextStyle(fontFamily: fontMono, fontFeatures: [FontFeature.tabularFigures()]);

    // A chip is one line high (Material measures its label unwrapped): when large text makes a
    // label wider than the bar, the label shrinks to fit instead of fading out.
    Widget chipLabel(String text) => FittedBox(fit: BoxFit.scaleDown, child: Text(text));
    Widget dateChip(String label, CivilDate value) => ChoiceChip(
      label: chipLabel(label),
      side: chipFocusRing(context),
      selected: value == date,
      onSelected: (_) => notifier.setDate(value),
    );

    return Material(
      color: p.panel,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: p.hair),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: l.headerPlayPause,
                  icon: Icon(controls.playing ? Icons.pause : Icons.play_arrow),
                  onPressed: () => notifier.setPlaying(!controls.playing),
                ),
                Semantics(
                  label: l.headerSpeed,
                  child: DropdownButton<double>(
                    value: controls.speed,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final s in simulationSpeeds)
                        DropdownMenuItem(
                          value: s,
                          child: Text('${s.toInt()}×', style: mono),
                        ),
                    ],
                    onChanged: (s) => s == null ? null : notifier.setSpeed(s),
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: l.timeTravelPickDate,
                  icon: const Icon(Icons.calendar_month),
                  onPressed: () async {
                    DateTime asDate(CivilDate d) => DateTime(d.year, d.month, d.day);
                    // A week back to two months ahead, widened to the date shown: the clock can
                    // carry a picked date past either end (03:00 at 60×, or a day passing).
                    final first = asDate(today.addDays(-7));
                    final last = asDate(today.addDays(60));
                    final shown = asDate(date);
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: shown,
                      firstDate: shown.isBefore(first) ? shown : first,
                      lastDate: shown.isAfter(last) ? shown : last,
                    );
                    if (picked != null) notifier.setDate(CivilDate(picked.year, picked.month, picked.day));
                  },
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                dateChip(l.timeTravelToday, shortcuts.today),
                dateChip(l.timeTravelTomorrow, shortcuts.tomorrow),
                dateChip(l.timeTravelNextSaturday, shortcuts.saturday),
                dateChip(l.timeTravelNextHoliday, shortcuts.holiday),
              ],
            ),
            // The service day runs 03:00 to 03:00; the slider itself announces the time.
            Row(
              children: [
                ExcludeSemantics(
                  child: Text('03:00', style: mono.copyWith(fontSize: 11, color: p.fg2)),
                ),
                Expanded(
                  child: Slider(
                    min: serviceDayStart.toDouble(),
                    max: (serviceDayEnd - 1).toDouble(),
                    value: simTime.clamp(serviceDayStart.toDouble(), (serviceDayEnd - 1).toDouble()),
                    semanticFormatterCallback: (v) => formatClock(v, withSeconds: false),
                    label: l.timelineLabel,
                    activeColor: p.accent,
                    // Steps of 30 s, the last at 02:59:30: 27:00 would wrap to 03:00.
                    onChanged: (v) => notifier.setTime(math.min((v / 30).round() * 30, serviceDayEnd - 30)),
                  ),
                ),
                ExcludeSemantics(
                  child: Text('03:00', style: mono.copyWith(fontSize: 11, color: p.fg2)),
                ),
              ],
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (time, label, icon) in [
                    (scenarioTimes[0], l.timelineMorning, Icons.wb_twilight),
                    (scenarioTimes[1], l.timelineAfternoon, Icons.wb_sunny_outlined),
                    (scenarioTimes[2], l.timelineEvening, Icons.location_city),
                    (scenarioTimes[3], l.timelineNight, Icons.nights_stay_outlined),
                    (scenarioTimes[4], l.timelineAfterMidnight, Icons.bedtime_outlined),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        side: chipFocusRing(context),
                        avatar: Icon(icon, size: 18),
                        label: Text(label),
                        onPressed: () => notifier.setTime(time),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
