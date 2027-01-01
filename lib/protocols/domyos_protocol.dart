import '../models/treadmill_types.dart';
import 'sole_protocol.dart';

/// Decathlon / Domyos (T520, T900, Run100E, Run500, etc.) protocol over ISSC UART.
class DomyosProtocol {
  const DomyosProtocol._();

  static const String serviceUuid = SoleProtocol.serviceUuid;
  static const String notifyUuid = SoleProtocol.notifyUuid;
  static const String writeUuid = SoleProtocol.writeUuid;

  static List<int> wrapFrame(List<int> body) {
    var sum = 0xF0;
    for (final b in body) {
      sum += b & 0xFF;
    }
    return [0xF0, ...body.map((b) => b & 0xFF), sum & 0xFF];
  }

  static List<int> initCommand() => wrapFrame([0xC8, 0x01]);
  static List<int> pollCommand() => wrapFrame([0xAC, 0x9C]);
  static List<int> startCommand() => wrapFrame([0xAD, 0x01]);
  static List<int> stopCommand() => wrapFrame([0xAD, 0x00]);

  static List<int> setTargetCommand(
    double speedKmh,
    double inclinePercent, {
    SpeedRange speedRange = SpeedRange.defaultRange,
    InclineRange inclineRange = const InclineRange(
      minPercent: 0,
      maxPercent: 15,
      incrementPercent: 0.5,
    ),
  }) {
    final speedTenths = (speedRange.clamp(speedKmh) * 10.0).round().clamp(0, 255);
    final incRaw = (inclineRange.snap(inclinePercent) * 10.0).round().clamp(0, 255);
    return wrapFrame([
      0xAD,
      (speedTenths >> 8) & 0xFF,
      speedTenths & 0xFF,
      (incRaw >> 8) & 0xFF,
      incRaw & 0xFF,
    ]);
  }

  static bool matchesDeviceName(String name) {
    final upper = name.toUpperCase();
    return upper.contains('DOMYOS') ||
        upper.contains('T520') ||
        upper.contains('T900') ||
        upper.contains('RUN100') ||
        upper.contains('RUN500') ||
        upper.contains('EL520') ||
        upper.contains('DECATHLON');
  }

  static bool _isValidFrame(List<int> bytes) {
    if (bytes.length < 4 || bytes.first != 0xF0) return false;
    var sum = 0;
    for (var i = 0; i < bytes.length - 1; i++) {
      sum += bytes[i] & 0xFF;
    }
    return (sum & 0xFF) == (bytes.last & 0xFF);
  }

  /// Parses `0xBC` status frame:
  /// `[0xF0, 0xBC, speedTenths, incline, distHi, distLo, calHi, calLo, secHi, secLo, state, checksum]`
  static TreadmillTelemetry? decodeStatusFrame(
    List<int> bytes,
    TreadmillTelemetry existing,
  ) {
    if (!_isValidFrame(bytes) || bytes[1] != 0xBC || bytes.length < 12) {
      return null;
    }
    final speedKmh = (bytes[2] & 0xFF) / 10.0;
    final incline = (bytes[3] & 0xFF).toDouble();
    final distanceMeters = (((bytes[4] & 0xFF) << 8) | (bytes[5] & 0xFF)).toDouble();
    final calories = ((bytes[6] & 0xFF) << 8) | (bytes[7] & 0xFF);
    final elapsedSeconds = ((bytes[8] & 0xFF) << 8) | (bytes[9] & 0xFF);
    final rawState = bytes[10] & 0xFF;

    final state = switch (rawState) {
      0 => TreadmillRunState.idle,
      1 => TreadmillRunState.starting,
      2 => TreadmillRunState.running,
      3 => TreadmillRunState.paused,
      _ => speedKmh > 0 ? TreadmillRunState.running : TreadmillRunState.idle,
    };

    return existing.copyWith(
      runState: state,
      speedKmh: speedKmh,
      inclinePercent: incline,
      distanceMeters: distanceMeters,
      calories: calories,
      elapsedSeconds: elapsedSeconds,
    );
  }
}
