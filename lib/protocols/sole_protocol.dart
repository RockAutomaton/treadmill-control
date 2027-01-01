import '../models/treadmill_types.dart';

class SoleDeviceInfo {
  const SoleDeviceInfo({
    required this.speedRange,
    required this.inclineRange,
  });

  final SpeedRange speedRange;
  final InclineRange inclineRange;
}

/// Sole / Spirit / XTERRA treadmill protocol over Microchip ISSC BLE UART.
class SoleProtocol {
  const SoleProtocol._();

  static const String serviceUuid = '49535343-FE7D-4AE5-8FA9-9FAFD205E455';
  static const String notifyUuid = '49535343-1E4D-4BD9-BA61-23C647249616';
  static const String writeUuid = '49535343-8841-43F4-A8D4-ECBE34729BB3';

  static const int startByte = 0x5B;
  static const int endByte = 0x5D;

  static List<int> wrapFrame(List<int> payload) {
    return [startByte, payload.length & 0xFF, ...payload.map((b) => b & 0xFF), endByte];
  }

  static List<int> deviceInfoCommand() => wrapFrame([0xF0]);
  static List<int> startCommand() => wrapFrame([0x02, 0x02]);
  static List<int> pauseCommand() => wrapFrame([0x02, 0x03]);
  static List<int> stopCommand() => wrapFrame([0x02, 0x04]);

  static List<int> setSpeedCommand(
    double kmh, {
    SpeedRange range = SpeedRange.defaultRange,
  }) {
    final tenths = (range.clamp(kmh) * 10.0).round().clamp(0, 255);
    return wrapFrame([0x11, tenths]);
  }

  static List<int> setInclineCommand(
    double percent, {
    InclineRange range = const InclineRange(
      minPercent: 0,
      maxPercent: 15,
      incrementPercent: 1.0,
    ),
  }) {
    final inc = range.snap(percent).round().clamp(0, 30);
    return wrapFrame([0x12, inc]);
  }

  static bool _isValidFrame(List<int> bytes) {
    if (bytes.length < 4 || bytes.first != startByte || bytes.last != endByte) {
      return false;
    }
    final len = bytes[1] & 0xFF;
    return len + 3 == bytes.length;
  }

  /// Parses `0xF0` DeviceInfo reply:
  /// `[0x5B, len, 0xF0, model, units, maxSpeedTenths, minSpeedTenths, maxIncline, ..., 0x5D]`
  static SoleDeviceInfo? decodeDeviceInfo(List<int> bytes) {
    if (!_isValidFrame(bytes) || bytes[2] != 0xF0 || bytes.length < 9) {
      return null;
    }
    final maxKmh = (bytes[5] & 0xFF) / 10.0;
    final minKmh = (bytes[6] & 0xFF) / 10.0;
    final maxInc = (bytes[7] & 0xFF).toDouble();
    if (maxKmh <= 0 || maxKmh < minKmh) return null;

    return SoleDeviceInfo(
      speedRange: SpeedRange.safe(
        minKmh: minKmh,
        maxKmh: maxKmh,
        incrementKmh: 0.1,
      ),
      inclineRange: maxInc > 0
          ? InclineRange.safe(
              minPercent: 0,
              maxPercent: maxInc,
              incrementPercent: 1.0,
            )
          : InclineRange.unsupported,
    );
  }

  /// Parses `0x06` Workout Data frame:
  /// `[0x5B, len, 0x06, minute, second, distHi, distLo, calHi, calLo, hr, speedTenths, incline, ..., 0x5D]`
  static TreadmillTelemetry? decodeWorkoutData(
    List<int> bytes,
    TreadmillTelemetry existing,
  ) {
    if (!_isValidFrame(bytes) || bytes[2] != 0x06 || bytes.length < 13) {
      return null;
    }
    final minutes = bytes[3] & 0xFF;
    final seconds = bytes[4] & 0xFF;
    final distMeters = (((bytes[5] & 0xFF) << 8) | (bytes[6] & 0xFF)) * 10.0;
    final calories = ((bytes[7] & 0xFF) << 8) | (bytes[8] & 0xFF);
    final hr = bytes[9] & 0xFF;
    final speedKmh = (bytes[10] & 0xFF) / 10.0;
    final incline = (bytes[11] & 0xFF).toDouble();

    return existing.copyWith(
      runState: speedKmh > 0 ? TreadmillRunState.running : TreadmillRunState.idle,
      speedKmh: speedKmh,
      inclinePercent: incline,
      elapsedSeconds: (minutes * 60) + seconds,
      distanceMeters: distMeters,
      calories: calories,
      heartRateBpm: hr > 0 ? hr : existing.heartRateBpm,
    );
  }
}
