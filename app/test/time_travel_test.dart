import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milano_transit/src/sim/time_travel.dart';
import 'package:milano_transit/src/state/providers.dart';
import 'package:transit_core/transit_core.dart';

void main() {
  test('next Saturday and next Sunday or holiday, after the given date', () {
    final wednesday = CivilDate(2026, 12, 9);
    final s = shortcutDates(wednesday);
    expect(
      [s.today, s.tomorrow, s.saturday, s.holiday],
      [wednesday, CivilDate(2026, 12, 10), CivilDate(2026, 12, 12), CivilDate(2026, 12, 13)],
    );
    // Sunday 6 December: the next holiday is Monday 7 (Sant'Ambrogio), then Tuesday 8.
    expect(nextDateOfType(CivilDate(2026, 12, 6), DayType.holiday), CivilDate(2026, 12, 7));
    expect(nextDateOfType(CivilDate(2026, 12, 7), DayType.holiday), CivilDate(2026, 12, 8));
    expect(nextDateOfType(CivilDate(2026, 12, 12), DayType.saturday), CivilDate(2026, 12, 19));
  });

  test('the Lite app scenarios and speeds', () {
    expect(scenarioTimes.map((t) => formatClock(t, withSeconds: false)), ['07:30', '14:00', '18:00', '23:00', '00:30']);
    expect(simulationSpeeds.last, 60);
  });

  group('SimControlsNotifier', () {
    late double monotonic;
    late ProviderContainer container;

    setUp(() {
      monotonic = 0;
      // 08:00 in Milan on Wednesday 9 December 2026.
      final clock = SimulationClock(now: () => DateTime.utc(2026, 12, 9, 7), monotonicMs: () => monotonic);
      container = ProviderContainer.test(overrides: [clockProvider.overrideWithValue(clock)]);
    });

    test('manual time: speed, time and date; back to real time restores now and today', () {
      final controls = container.read(simControlsProvider.notifier);
      expect(container.read(simControlsProvider).realTime, isTrue);

      controls.setRealTime(false);
      controls.setSpeed(60);
      controls.setTime(18 * 3600);
      controls.setDate(CivilDate(2026, 12, 12));
      final state = container.read(simControlsProvider);
      expect((state.realTime, state.playing, state.speed), (false, true, 60.0));
      expect(container.read(simTimeProvider), 18 * 3600);
      expect(container.read(serviceDateProvider), CivilDate(2026, 12, 12));

      monotonic += 1000; // one second at 60×: one minute
      container.read(clockProvider).tick();
      expect(container.read(clockProvider).simTime, 18 * 3600 + 60);

      controls.setRealTime(true);
      expect(container.read(serviceDateProvider), CivilDate(2026, 12, 9));
      expect(container.read(simTimeProvider), 8 * 3600);
      expect(container.read(simControlsProvider).speed, 1);
    });

    test('choosing a date from real time switches to manual time at the same hour', () {
      container.read(simControlsProvider.notifier).setDate(CivilDate(2026, 12, 13));
      expect(container.read(simControlsProvider).realTime, isFalse);
      expect(container.read(simTimeProvider), 8 * 3600);
      expect(container.read(serviceDateProvider), CivilDate(2026, 12, 13));
    });
  });
}
