import '../models/treadmill_types.dart';

sealed class FitShowInfoResult {
  const FitShowInfoResult();
}

final class FitShowSpeedRangeInfo extends FitShowInfoResult {
  const FitShowSpeedRangeInfo(this.range);
  final SpeedRange range;
}

final class FitShowInclineInfo extends FitShowInfoResult {
  const FitShowInclineInfo({
    required this.maxIncline,
    required this.minIncline,
    required this.supportsPauseV11,
  });

  final int maxIncline;
  final int minIncline;
  final bool supportsPauseV11;
}

class FitShowProtocol {
  static const String serviceUuid = 'FFF0';
  static const String notifyUuid = 'FFF1';
  static const String writeUuid = 'FFF2';

  static const int startByte = 0x02;
  static const int endByte = 0x03;

  static List<int> wrapFrame(List<int> payload) {
    var checksum = 0;
    for (final byte in payload) {
      checksum ^= byte & 0xFF;
    }
    return [startByte, ...payload.map((b) => b & 0xFF), checksum, endByte];
  }

  static List<int> initUserCommand() {
    return wrapFrame([0x53, 0x00, 0x00, 0x00, 0x6E, 0x1E, 0x46]);
  }

  static List<int> infoModelCommand([DateTime? now]) {
    final dt = now ?? DateTime.now();
    final year = (dt.year - 2000).clamp(0, 255);
    return wrapFrame([0x50, 0x00, year, dt.month, dt.day, dt.hour, dt.minute, dt.second]);
  }

  static List<int> infoSpeedCommand() {
    return wrapFrame([0x50, 0x02]);
  }

  static List<int> infoInclineCommand() {
    return wrapFrame([0x50, 0x03]);
  }

  static List<int> statusPollCommand() {
    return wrapFrame([0x51]);
  }

  static List<int> startCommand() {
    // 10-byte payload: 02 53 01 00 00 00 00 00 00 00 00 52 03
    return wrapFrame([0x53, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]);
  }

  static List<int> resumeV11Command() {
    // 02 53 09 5A 03
    return wrapFrame([0x53, 0x09]);
  }

  static List<int> setTargetSpeedCommand(
    double kmh, {
    int incline = 0,
    SpeedRange range = SpeedRange.defaultRange,
  }) {
    final clamped = range.clamp(kmh);
    final speedByte = (clamped * 10.0).round().clamp(0, 255);
    final inclineByte = incline.clamp(-128, 127) & 0xFF;
    return wrapFrame([0x53, 0x02, speedByte, inclineByte]);
  }

  static List<int> pauseCommand({bool supportsV11 = false}) {
    // v1.1 Pause = 0x0A, standard FitShow Pause = 0x06
    return wrapFrame([0x53, supportsV11 ? 0x0A : 0x06]);
  }

  static List<int> stopCommand() {
    return wrapFrame([0x53, 0x03]);
  }

  static bool _hasValidFrame(List<int> bytes) {
    if (bytes.length < 5 || bytes.first != startByte || bytes.last != endByte) {
      return false;
    }
    var checksum = 0;
    for (var i = 1; i < bytes.length - 2; i++) {
      checksum ^= bytes[i] & 0xFF;
    }
    return checksum == (bytes[bytes.length - 2] & 0xFF);
  }

  static FitShowInfoResult? decodeInfoFrame(List<int> bytes) {
    if (!_hasValidFrame(bytes) || bytes[1] != 0x50) {
      return null;
    }

    switch (bytes[2]) {
      case 0x02:
        if (bytes.length <= 6) return null;
        final maxKmh = bytes[3] / 10.0;
        final minKmh = bytes[4] / 10.0;
        if (maxKmh <= 0 || maxKmh < minKmh) return null;
        return FitShowSpeedRangeInfo(
          SpeedRange.safe(minKmh: minKmh, maxKmh: maxKmh, incrementKmh: 0.1),
        );

      case 0x03:
        if (bytes.length < 7) {
          return const FitShowInclineInfo(
            maxIncline: 0,
            minIncline: 0,
            supportsPauseV11: false,
          );
        }
        final maxInc = bytes[3];
        final minInc = bytes[4] > 127 ? bytes[4] - 256 : bytes[4];
        final pauseV11 = bytes.length > 7 && (bytes[5] & 0x02) != 0;
        return FitShowInclineInfo(
          maxIncline: maxInc,
          minIncline: minInc,
          supportsPauseV11: pauseV11,
        );

      default:
        return null;
    }
  }

  static TreadmillTelemetry? decodeFrame(
    List<int> bytes,
    TreadmillTelemetry existing,
  ) {
    if (!_hasValidFrame(bytes) || bytes[1] != 0x51) {
      return null;
    }

    switch (bytes[2]) {
      case 0x00:
      case 0x01:
        return existing.copyWith(runState: TreadmillRunState.idle, speedKmh: 0);
      case 0x02:
        return existing.copyWith(runState: TreadmillRunState.starting);
      case 0x03:
        return _parseMetrics(
          bytes,
          existing.copyWith(runState: TreadmillRunState.running),
        );
      case 0x04:
        return _parseMetrics(
          bytes,
          existing.copyWith(runState: TreadmillRunState.stopping),
        );
      case 0x05:
        return existing.copyWith(runState: TreadmillRunState.error);
      case 0x06:
        return existing.copyWith(runState: TreadmillRunState.error, speedKmh: 0);
      case 0x0A:
        return _parseMetrics(
          bytes,
          existing.copyWith(runState: TreadmillRunState.paused),
        );
      default:
        return existing;
    }
  }

  static TreadmillTelemetry _parseMetrics(
    List<int> bytes,
    TreadmillTelemetry telemetry,
  ) {
    if (bytes.length < 12) return telemetry;
    final elapsed = (bytes[5] & 0xFF) | ((bytes[6] & 0xFF) << 8);
    final distance = (bytes[7] & 0xFF) | ((bytes[8] & 0xFF) << 8);
    final calories = (bytes[9] & 0xFF) | ((bytes[10] & 0xFF) << 8);
    final rawIncline = bytes[4] > 127 ? bytes[4] - 256 : bytes[4];
    return telemetry.copyWith(
      speedKmh: bytes[3] / 10.0,
      inclinePercent: rawIncline.toDouble(),
      elapsedSeconds: elapsed,
      distanceMeters: distance.toDouble(),
      calories: calories,
    );
  }
}
