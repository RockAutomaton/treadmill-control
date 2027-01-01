import '../models/treadmill_types.dart';

enum KingSmithMode { manual, auto }

class KingSmithProtocol {
  static const String serviceUuid = 'FE00';
  static const String notifyUuid = 'FE01';
  static const String writeUuid = 'FE02';

  static List<int> wrapCommand(int cmd, int value) {
    final checksum = (0xA2 + cmd + value) & 0xFF;
    return [0xF7, 0xA2, cmd & 0xFF, value & 0xFF, checksum, 0xFD];
  }

  static List<int> manualModeCommand() => wrapCommand(0x02, 0x01);
  static List<int> autoModeCommand() => wrapCommand(0x02, 0x00);
  static List<int> standbyModeCommand() => wrapCommand(0x02, 0x02);
  static List<int> startCommand() => wrapCommand(0x04, 0x01);
  static List<int> stopCommand() => wrapCommand(0x01, 0x00);
  static List<int> queryStatusCommand() => const [0xF7, 0xA2, 0x00, 0x00, 0xA2, 0xFD];

  static List<int> setMaxSpeedCommand(double kmh) {
    final value = (kmh * 10.0).round().clamp(10, 120);
    return wrapCommand(0x03, value);
  }

  static List<int> setSpeedCommand(
    double kmh, {
    SpeedRange range = SpeedRange.defaultRange,
  }) {
    final clamped = range.clamp(kmh);
    final value = (clamped * 10.0).round().clamp(0, 255);
    return wrapCommand(0x01, value);
  }

  static TreadmillTelemetry? decodeStatusFrame(
    List<int> bytes,
    TreadmillTelemetry existing,
  ) {
    if (bytes.length < 18 ||
        bytes[0] != 0xF8 ||
        bytes[1] != 0xA2 ||
        bytes.last != 0xFD) {
      return null;
    }

    final state = switch (bytes[2]) {
      0 || 5 => TreadmillRunState.idle,
      1 => TreadmillRunState.running,
      7 || 8 || 9 => TreadmillRunState.starting,
      _ => existing.runState,
    };

    final elapsed = ((bytes[5] & 0xFF) << 16) |
        ((bytes[6] & 0xFF) << 8) |
        (bytes[7] & 0xFF);
    final distanceTensOfMeters = ((bytes[8] & 0xFF) << 16) |
        ((bytes[9] & 0xFF) << 8) |
        (bytes[10] & 0xFF);

    return existing.copyWith(
      runState: state,
      speedKmh: (bytes[3] & 0xFF) / 10.0,
      elapsedSeconds: elapsed,
      distanceMeters: (distanceTensOfMeters * 10).toDouble(),
    );
  }
}
