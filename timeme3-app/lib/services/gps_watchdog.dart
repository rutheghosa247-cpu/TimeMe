import 'dart:async';

/// Watches for GPS signal loss during tracking (SRS 3.2 "Location
/// Acquisition: responses to abnormal situations", 3.6.1 reliability).
///
/// Call [fix] for every valid location. When no valid fix arrives within
/// [lossTimeout], [onLost] fires once and [onRetry] fires every
/// [retryInterval] until the next fix, which fires [onRestored].
class GpsWatchdog {
  GpsWatchdog({
    required this.onLost,
    required this.onRestored,
    required this.onRetry,
    this.lossTimeout = const Duration(seconds: 20),
    this.retryInterval = const Duration(seconds: 5),
    this.checkInterval = const Duration(seconds: 1),
    int Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final void Function(int lostAtMs) onLost;
  final void Function(int lostForMs) onRestored;
  final void Function() onRetry;
  final Duration lossTimeout;
  final Duration retryInterval;
  final Duration checkInterval;
  final int Function() _clock;

  Timer? _timer;
  int? _lastFixAt;
  int? _lostAt;
  int? _lastRetryAt;

  bool get isLost => _lostAt != null;
  bool get isRunning => _timer != null;

  void start() {
    _lastFixAt = _clock();
    _lostAt = null;
    _lastRetryAt = null;
    _timer?.cancel();
    _timer = Timer.periodic(checkInterval, (_) => tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _lostAt = null;
  }

  void fix() {
    final now = _clock();
    _lastFixAt = now;
    final lostAt = _lostAt;
    if (lostAt != null) {
      _lostAt = null;
      _lastRetryAt = null;
      onRestored(now - lostAt);
    }
  }

  /// Exposed for tests; normally driven by the periodic timer.
  void tick() {
    final lastFix = _lastFixAt;
    if (lastFix == null) return;
    final now = _clock();
    if (_lostAt == null) {
      if (now - lastFix >= lossTimeout.inMilliseconds) {
        _lostAt = now;
        _lastRetryAt = now;
        onLost(now);
        onRetry();
      }
      return;
    }
    if (now - (_lastRetryAt ?? now) >= retryInterval.inMilliseconds) {
      _lastRetryAt = now;
      onRetry();
    }
  }
}
