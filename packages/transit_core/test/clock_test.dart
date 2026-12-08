import 'package:test/test.dart';
import 'package:transit_core/transit_core.dart';

void main() {
  test('wrap keeps time inside [03:00, 27:00)', () {
    expect(SimulationClock.wrap(10800), 10800);
    expect(SimulationClock.wrap(50000.5), 50000.5);
    expect(SimulationClock.wrap(97200), 10800);
    expect(SimulationClock.wrap(97300), 10900);
    expect(SimulationClock.wrap(10700), 97100);
    expect(SimulationClock.wrap(10800 - 1e-12), lessThan(97200));
  });

  group('real-time mode', () {
    test('follows the Milan wall clock (CEST)', () {
      final clock = SimulationClock(now: () => DateTime.utc(2026, 10, 10, 8));
      expect(clock.isRealTime, isTrue);
      expect(clock.simTime, 10 * 3600);
    });

    test('after midnight it stays on the previous service day', () {
      final clock = SimulationClock(now: () => DateTime.utc(2026, 10, 10, 22, 30));
      expect(clock.simTime, 24.5 * 3600);
      expect(clock.milanNow.serviceDate, CivilDate(2026, 10, 10));
      expect(clock.milanNow.dayType, DayType.saturday);
    });

    test('speed and pause are ignored', () {
      final clock = SimulationClock(now: () => DateTime.utc(2026, 1, 15, 11));
      clock
        ..setSpeed(10)
        ..setPlaying(false);
      expect(clock.speed, 1);
      expect(clock.isPlaying, isTrue);
      expect(clock.simTime, 12 * 3600); // CET, UTC+1
    });

    test('tick reports the service day change at 03:00 once', () {
      var now = DateTime.utc(2026, 10, 11, 0, 59); // 02:59 CEST, service day 10-10
      final clock = SimulationClock(now: () => now);
      expect(clock.tick(), isFalse);
      now = DateTime.utc(2026, 10, 11, 1, 1); // 03:01, service day 10-11
      expect(clock.tick(), isTrue);
      expect(clock.simTime, 3 * 3600 + 60);
      expect(clock.tick(), isFalse);
    });

    test('tick reports a new service day after a long suspension', () {
      // Real time is not capped: it follows the wall clock (see the manual-mode pause).
      // Suspended at 22:00 and resumed at 21:00 the next day: the time of day went down by
      // one hour only, but the timetable of the new service day is needed.
      var now = DateTime.utc(2026, 10, 12, 20);
      final clock = SimulationClock(now: () => now);
      now = DateTime.utc(2026, 10, 13, 19);
      expect(clock.tick(), isTrue);
      expect(clock.milanNow.serviceDate, CivilDate(2026, 10, 13));
    });

    test('setRealTimeMode resyncs the service date (the caller reloads the timetable itself)', () {
      var now = DateTime.utc(2026, 10, 12, 20);
      final clock = SimulationClock(now: () => now)..setTime(40000);
      now = DateTime.utc(2026, 10, 13, 8);
      clock.setRealTimeMode(true);
      expect(clock.tick(), isFalse);
    });
  });

  test('setSpeed rejects zero, negative and non-finite speeds', () {
    final clock = SimulationClock(now: () => DateTime.utc(2026, 10, 10, 8))..setTime(36000);
    for (final bad in [0.0, -1.0, double.nan, double.infinity, double.negativeInfinity]) {
      expect(() => clock.setSpeed(bad), throwsArgumentError, reason: '$bad');
    }
    clock.setSpeed(60);
    expect(clock.speed, 60);
  });

  group('manual mode', () {
    late double ms;
    late SimulationClock clock;
    setUp(() {
      ms = 0;
      clock = SimulationClock(now: () => DateTime.utc(2026, 10, 10, 8), monotonicMs: () => ms);
    });

    test('setTime switches to manual mode and the clock runs', () {
      clock.setTime(36000);
      expect(clock.isRealTime, isFalse);
      ms += 1000;
      expect(clock.tick(), isFalse);
      expect(clock.simTime, 36001);
    });

    test('speed multiplies, pause stops', () {
      clock
        ..setTime(36000)
        ..setSpeed(10);
      ms += 1000;
      clock.tick();
      expect(clock.simTime, 36010);
      clock.setPlaying(false);
      ms += 5000;
      clock.tick();
      expect(clock.simTime, 36010);
    });

    test('rolls over from 27:00 to 03:00', () {
      clock
        ..setTime(97195)
        ..setSpeed(10);
      ms += 1000;
      expect(clock.tick(), isTrue);
      expect(clock.simTime, 10805);
    });

    test('pauses while ticks stop (a page over the map, the app in the background)', () {
      // F4 review (Gemini #14): 30 s away at 60x jumped 30 minutes, and 40 minutes away
      // jumped 40 hours with the date moving on by one day only.
      clock
        ..setTime(36000)
        ..setSpeed(60);
      ms += 30000;
      expect(clock.tick(), isFalse);
      expect(clock.simTime, 36000 + SimulationClock.maxManualStep * 60);
      clock.setTime(97180); // 26:59:40: 40 minutes away move it 60 s, into the next day only
      ms += 40 * 60000;
      expect(clock.tick(), isTrue);
      expect(clock.simTime, 97180 + SimulationClock.maxManualStep * 60 - (serviceDayEnd - serviceDayStart));
    });

    test('back to real time resets speed and playback', () {
      clock
        ..setTime(50000)
        ..setSpeed(30)
        ..setPlaying(false)
        ..setRealTimeMode(true);
      expect(clock.speed, 1);
      expect(clock.isPlaying, isTrue);
      expect(clock.simTime, 36000);
    });
  });
}
