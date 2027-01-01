import 'treadmill_types.dart';

/// Tracks workout time, distance, and calories across hardware segments so
/// soft-pause / resume (on treadmills without native hardware Pause) keeps
/// session totals frozen while paused and seamlessly accumulates after resume.
class WorkoutSessionTracker {
  int _baseElapsedSeconds = 0;
  double _baseDistanceMeters = 0;
  int _baseCalories = 0;

  int _segmentElapsedSeconds = 0;
  double _segmentDistanceMeters = 0;
  int _segmentCalories = 0;

  bool _isSoftPaused = false;
  bool _awaitingFreshSegment = false;
  int _lastRawElapsed = 0;
  DateTime? _segmentWallStart;
  bool _sawHardwareTimerTick = false;

  bool get isSoftPaused => _isSoftPaused;
  int get totalElapsedSeconds => _baseElapsedSeconds + _segmentElapsedSeconds;
  double get totalDistanceMeters => _baseDistanceMeters + _segmentDistanceMeters;
  int get totalCalories => _baseCalories + _segmentCalories;

  void reset() {
    _baseElapsedSeconds = 0;
    _baseDistanceMeters = 0;
    _baseCalories = 0;
    _segmentElapsedSeconds = 0;
    _segmentDistanceMeters = 0;
    _segmentCalories = 0;
    _isSoftPaused = false;
    _awaitingFreshSegment = false;
    _lastRawElapsed = 0;
    _segmentWallStart = null;
    _sawHardwareTimerTick = false;
  }

  void beginSoftPause() {
    if (_isSoftPaused) return;
    _bankCurrentSegment();
    _isSoftPaused = true;
    _awaitingFreshSegment = false;
    _lastRawElapsed = 0;
    _segmentWallStart = null;
    _sawHardwareTimerTick = false;
  }

  void beginResume() {
    _isSoftPaused = false;
    _awaitingFreshSegment = true;
    _lastRawElapsed = 0;
    _segmentWallStart = null;
    _sawHardwareTimerTick = false;
  }

  void _bankCurrentSegment() {
    _baseElapsedSeconds += _segmentElapsedSeconds;
    _baseDistanceMeters += _segmentDistanceMeters;
    _baseCalories += _segmentCalories;
    _segmentElapsedSeconds = 0;
    _segmentDistanceMeters = 0;
    _segmentCalories = 0;
  }

  TreadmillTelemetry applyTelemetry(
    TreadmillTelemetry raw, {
    DateTime? now,
  }) {
    final ts = now ?? DateTime.now();

    if (_isSoftPaused) {
      if (raw.runState == TreadmillRunState.running) {
        _isSoftPaused = false;
        _awaitingFreshSegment = false;
      } else {
        return raw.copyWith(
          runState: TreadmillRunState.paused,
          speedKmh: 0,
          elapsedSeconds: totalElapsedSeconds,
          distanceMeters: totalDistanceMeters,
          calories: totalCalories,
        );
      }
    }

    switch (raw.runState) {
      case TreadmillRunState.running:
        if (_awaitingFreshSegment) {
          if (raw.elapsedSeconds > 5 && _segmentWallStart == null) {
            return raw.copyWith(
              elapsedSeconds: totalElapsedSeconds,
              distanceMeters: totalDistanceMeters,
              calories: totalCalories,
            );
          }
          _awaitingFreshSegment = false;
        }

        _segmentWallStart ??= ts;

        if (raw.elapsedSeconds > 0) {
          if (raw.elapsedSeconds < _lastRawElapsed) {
            _bankCurrentSegment();
            _segmentWallStart = ts;
          }
          _sawHardwareTimerTick = true;
          _lastRawElapsed = raw.elapsedSeconds;
          _segmentElapsedSeconds = raw.elapsedSeconds;
        } else if (!_sawHardwareTimerTick && raw.speedKmh > 0) {
          final elapsed = ts.difference(_segmentWallStart!).inSeconds;
          if (elapsed > _segmentElapsedSeconds) {
            _segmentElapsedSeconds = elapsed;
          }
        }

        if (raw.distanceMeters > 0) {
          _segmentDistanceMeters = raw.distanceMeters;
        }
        if (raw.calories > 0) {
          _segmentCalories = raw.calories;
        }

        return raw.copyWith(
          elapsedSeconds: totalElapsedSeconds,
          distanceMeters: totalDistanceMeters,
          calories: totalCalories,
        );

      case TreadmillRunState.starting:
      case TreadmillRunState.paused:
      case TreadmillRunState.idle:
      case TreadmillRunState.stopping:
      case TreadmillRunState.error:
        return raw.copyWith(
          elapsedSeconds: totalElapsedSeconds,
          distanceMeters: totalDistanceMeters,
          calories: totalCalories,
        );
    }
  }

  TreadmillTelemetry? tick(
    TreadmillTelemetry current, {
    DateTime? now,
  }) {
    if (current.runState != TreadmillRunState.running ||
        _isSoftPaused ||
        _sawHardwareTimerTick ||
        current.speedKmh <= 0) {
      return null;
    }
    final ts = now ?? DateTime.now();
    _segmentWallStart ??= ts;
    final elapsed = ts.difference(_segmentWallStart!).inSeconds;
    if (elapsed <= _segmentElapsedSeconds) {
      return null;
    }
    _segmentElapsedSeconds = elapsed;
    return current.copyWith(
      elapsedSeconds: totalElapsedSeconds,
      distanceMeters: totalDistanceMeters,
      calories: totalCalories,
    );
  }
}
