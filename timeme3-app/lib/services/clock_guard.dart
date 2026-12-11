/// Detects changes to the device's wall clock while a trip runs (SRS 3.2
/// "Time Measurement": detect abnormal time changes and flag the trip).
///
/// It compares wall-clock time against a monotonic stopwatch. Monotonic time
/// keeps counting correctly when the user changes the device time, so the
/// difference between the two is the clock adjustment.
class ClockGuard {
  ClockGuard({
    int Function()? wallClockMs,
    int Function()? monotonicMs,
    this.thresholdMs = 5000,
  })  : _wallClockMs =
            wallClockMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _monotonicMs = monotonicMs ?? _defaultMonotonic();

  final int Function() _wallClockMs;
  final int Function() _monotonicMs;
  final int thresholdMs;

  int? _wallBase;
  int? _monoBase;

  /// Sum of all detected adjustments since [start] (positive = clock moved
  /// forward).
  int totalDriftMs = 0;

  bool get running => _wallBase != null;

  void start() {
    _wallBase = _wallClockMs();
    _monoBase = _monotonicMs();
    totalDriftMs = 0;
  }

  void stop() {
    _wallBase = null;
    _monoBase = null;
  }

  /// Returns the drift detected since the last check, or null when the clock
  /// behaved normally. After a detection the baseline is reset so one change
  /// is reported once.
  int? check() {
    final wallBase = _wallBase;
    final monoBase = _monoBase;
    if (wallBase == null || monoBase == null) return null;
    final wall = _wallClockMs();
    final mono = _monotonicMs();
    final drift = (wall - wallBase) - (mono - monoBase);
    if (drift.abs() <= thresholdMs) return null;
    totalDriftMs += drift;
    _wallBase = wall;
    _monoBase = mono;
    return drift;
  }

  /// Converts a wall-clock end time into one corrected for detected drift.
  int correctedEnd(int wallEndMs) => wallEndMs - totalDriftMs;

  static int Function() _defaultMonotonic() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMilliseconds;
  }
}
