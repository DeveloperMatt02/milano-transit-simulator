import 'calendar.dart';
import 'time.dart';

/// Simulation clock (port of the clock part of js/simulation-engine.js).
///
/// In real-time mode it follows Milan's wall clock; in manual mode it can be paused,
/// sped up (×1–×60) or moved, and wraps from 27:00 back to 03:00.
class SimulationClock {
  SimulationClock({DateTime Function()? now, double Function()? monotonicMs})
    : _now = now ?? DateTime.now,
      _monotonicMs = monotonicMs ?? _stopwatchMs {
    final current = milanNow;
    simTime = current.serviceTime;
    _lastServiceDate = current.serviceDate;
    _lastTick = _monotonicMs();
  }

  static final Stopwatch _stopwatch = Stopwatch()..start();
  static double _stopwatchMs() => _stopwatch.elapsedMicroseconds / 1000;

  final DateTime Function() _now;
  final double Function() _monotonicMs;

  /// Longest wall-clock step a manual-mode tick takes, in seconds. When ticks stop (a page
  /// over the map, the app in the background, a hidden browser tab) the simulation pauses
  /// instead of jumping ahead by the time away times the speed. Real time is not capped.
  static const maxManualStep = 1.0;

  bool isRealTime = true;
  bool isPlaying = true;
  double speed = 1;
  late double simTime;
  late CivilDate _lastServiceDate;
  late double _lastTick;

  /// Milan wall clock now.
  MilanTime get milanNow => milanTime(_now());

  /// Current wall-clock time on the service-day timeline.
  double realServiceTime() => milanNow.serviceTime;

  /// Switches between real-time and manual mode. Switching to real time syncs the service
  /// date: the caller loads the timetable of [milanNow] itself, [tick] does not report it.
  void setRealTimeMode(bool active) {
    isRealTime = active;
    if (active) {
      speed = 1;
      isPlaying = true;
      final current = milanNow;
      simTime = current.serviceTime;
      _lastServiceDate = current.serviceDate;
    }
    _lastTick = _monotonicMs();
  }

  /// Jumps to a service time (switches to manual mode).
  void setTime(num serviceSeconds) {
    isRealTime = false;
    simTime = wrap(serviceSeconds);
    _lastTick = _monotonicMs();
  }

  void setPlaying(bool playing) {
    if (!isRealTime) isPlaying = playing;
    _lastTick = _monotonicMs();
  }

  void setSpeed(double value) {
    if (value <= 0 || !value.isFinite) {
      throw ArgumentError.value(value, 'value', 'speed must be finite and positive');
    }
    if (!isRealTime) speed = value;
    _lastTick = _monotonicMs();
  }

  /// Keeps service time inside [03:00, 27:00).
  static double wrap(num t) {
    const span = serviceDayEnd - serviceDayStart;
    final r = (t - serviceDayStart) % span;
    // `-1e-12 % span` rounds up to `span` in floating point: that is 03:00, not 27:00.
    return (serviceDayStart + (r >= span ? 0 : r)).toDouble();
  }

  /// Advances the clock; returns true when the service day rolled over (27:00 -> 03:00,
  /// or onto a different service date after the app/tab was suspended in real-time mode).
  bool tick() {
    final now = _monotonicMs();
    final dt = (now - _lastTick) / 1000;
    _lastTick = now;
    if (isRealTime) {
      final current = milanNow;
      simTime = current.serviceTime;
      final rolled = current.serviceDate != _lastServiceDate;
      _lastServiceDate = current.serviceDate;
      return rolled;
    }
    if (isPlaying) {
      final next = simTime + (dt < maxManualStep ? dt : maxManualStep) * speed;
      simTime = wrap(next);
      return next >= serviceDayEnd;
    }
    return false;
  }
}
