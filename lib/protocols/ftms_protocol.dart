import '../models/treadmill_types.dart';

class FtmsControlResponse {
  const FtmsControlResponse({
    required this.requestOpCode,
    required this.resultCode,
  });

  final int requestOpCode;
  final int resultCode;
}

class FtmsProtocol {
  static const String serviceUuid = '1826';
  static const String featureUuid = '2ACC';
  static const String treadmillDataUuid = '2ACD';
  static const String trainingStatusUuid = '2AD3';
  static const String speedRangeUuid = '2AD4';
  static const String inclineRangeUuid = '2AD5';
  static const String controlPointUuid = '2AD9';
  static const String machineStatusUuid = '2ADA';
  static const String huaweiExtensionUuid =
      'D18D2C10-C44C-11E8-A355-529269FB1459';

  static const int opRequestControl = 0x00;
  static const int opReset = 0x01;
  static const int opSetTargetSpeed = 0x02;
  static const int opSetTargetInclination = 0x03;
  static const int opStartOrResume = 0x07;
  static const int opStopOrPause = 0x08;
  static const int opResponseCode = 0x80;

  static const int resultSuccess = 0x01;
  static const int resultOpCodeNotSupported = 0x02;
  static const int resultInvalidParameter = 0x03;
  static const int resultOperationFailed = 0x04;
  static const int resultControlNotPermitted = 0x05;

  static String resultDescription(int code) {
    return switch (code) {
      resultSuccess => 'Success',
      resultOpCodeNotSupported => 'OpCode Not Supported',
      resultInvalidParameter => 'Invalid Parameter',
      resultOperationFailed => 'Operation Failed',
      resultControlNotPermitted => 'Control Not Permitted',
      _ => 'Unknown (0x${code.toRadixString(16).padLeft(2, '0').toUpperCase()})',
    };
  }

  static List<int> requestControlCommand() => const [opRequestControl];
  static List<int> resetCommand() => const [opReset];
  static List<int> startOrResumeCommand() => const [opStartOrResume];
  static List<int> stopCommand() => const [opStopOrPause, 0x01];
  static List<int> pauseCommand() => const [opStopOrPause, 0x02];

  static List<int> setTargetSpeedCommand(
    double kmh, {
    SpeedRange range = SpeedRange.defaultRange,
  }) {
    final clamped = range.clamp(kmh);
    final value = (clamped * 100.0).round().clamp(0, 0xFFFF);
    return [opSetTargetSpeed, value & 0xFF, (value >> 8) & 0xFF];
  }

  static List<int> setTargetInclinationCommand(
    double percent, {
    InclineRange range = const InclineRange(
      minPercent: -10.0,
      maxPercent: 20.0,
      incrementPercent: 0.5,
    ),
  }) {
    final snapped = range.snap(percent);
    final raw = (snapped * 10.0).round().clamp(-32768, 32767);
    return [opSetTargetInclination, raw & 0xFF, (raw >> 8) & 0xFF];
  }

  static InclineRange? decodeSupportedInclineRange(List<int> bytes) {
    if (bytes.length < 6) return null;
    final minPct = _readInt16LE(bytes, 0) * 0.1;
    final maxPct = _readInt16LE(bytes, 2) * 0.1;
    final incRaw = _readUInt16LE(bytes, 4);
    final incPct = incRaw > 0 ? incRaw * 0.1 : 0.5;
    if (maxPct < minPct) return null;
    return InclineRange.safe(
      minPercent: minPct,
      maxPercent: maxPct,
      incrementPercent: incPct,
    );
  }

  static bool supportsInclineTarget(List<int> featureBytes) {
    if (featureBytes.length < 8) return false;
    final target = _readUInt32LE(featureBytes, 4);
    return (target & (1 << 1)) != 0;
  }

  static SpeedRange? decodeSupportedSpeedRange(List<int> bytes) {
    if (bytes.length < 6) return null;
    final minKmh = _readUInt16LE(bytes, 0) * 0.01;
    final maxKmh = _readUInt16LE(bytes, 2) * 0.01;
    final incRaw = _readUInt16LE(bytes, 4);
    final incKmh = incRaw > 0 ? incRaw * 0.01 : 0.1;
    if (maxKmh < minKmh) return null;
    return SpeedRange.safe(
      minKmh: minKmh,
      maxKmh: maxKmh,
      incrementKmh: incKmh,
    );
  }

  static FtmsControlResponse? decodeControlPointResponse(List<int> bytes) {
    if (bytes.length < 3 || bytes[0] != opResponseCode) return null;
    return FtmsControlResponse(
      requestOpCode: bytes[1],
      resultCode: bytes[2],
    );
  }

  static String decodeFeatures(List<int> bytes) {
    if (bytes.length < 8) {
      return 'raw=${hexString(bytes)}';
    }
    final machine = _readUInt32LE(bytes, 0);
    final target = _readUInt32LE(bytes, 4);

    final targetFlags = <String>[];
    if ((target & (1 << 0)) != 0) targetFlags.add('SpeedTarget');
    if ((target & (1 << 1)) != 0) targetFlags.add('InclineTarget');
    if ((target & (1 << 2)) != 0) targetFlags.add('ResistanceTarget');
    if ((target & (1 << 3)) != 0) targetFlags.add('PowerTarget');
    if ((target & (1 << 4)) != 0) targetFlags.add('HRTarget');
    if ((target & (1 << 5)) != 0) targetFlags.add('EnergyTarget');

    final machineFlags = <String>[];
    if ((machine & (1 << 1)) != 0) machineFlags.add('TotalDistance');
    if ((machine & (1 << 2)) != 0) machineFlags.add('Inclination');
    if ((machine & (1 << 9)) != 0) machineFlags.add('ExpendedEnergy');
    if ((machine & (1 << 12)) != 0) machineFlags.add('ElapsedTime');

    final mHex = machine.toRadixString(16).padLeft(8, '0').toUpperCase();
    final tHex = target.toRadixString(16).padLeft(8, '0').toUpperCase();
    final mDesc = machineFlags.isEmpty ? 'none' : machineFlags.join(', ');
    final tDesc = targetFlags.isEmpty ? 'none' : targetFlags.join(', ');
    return 'machine=0x$mHex [$mDesc] target=0x$tHex [$tDesc]';
  }

  static TreadmillTelemetry decodeTreadmillData(
    List<int> bytes,
    TreadmillTelemetry existing,
  ) {
    if (bytes.length < 2) return existing;

    var telemetry = existing;
    final flags = _readUInt16LE(bytes, 0);
    var offset = 2;

    // Bit 0 (0x0001): More Data. Inverted per FTMS v1.0 spec:
    // 0 means Instantaneous Speed IS present; 1 means it is omitted.
    if ((flags & 0x0001) == 0) {
      if (offset + 2 > bytes.length) return telemetry;
      final speed = _readUInt16LE(bytes, offset) * 0.01;
      TreadmillRunState nextState = telemetry.runState;
      if (speed > 0 &&
          (telemetry.runState == TreadmillRunState.idle ||
              telemetry.runState == TreadmillRunState.starting)) {
        nextState = TreadmillRunState.running;
      } else if (speed == 0 &&
          telemetry.runState == TreadmillRunState.stopping) {
        nextState = TreadmillRunState.idle;
      }
      telemetry = telemetry.copyWith(
        speedKmh: speed,
        runState: nextState,
      );
      offset += 2;
    }

    // Bit 1: Average Speed (uint16)
    if ((flags & 0x0002) != 0) {
      if (offset + 2 > bytes.length) return telemetry;
      offset += 2;
    }

    // Bit 2: Total Distance (uint24 LE, meters)
    if ((flags & 0x0004) != 0) {
      if (offset + 3 > bytes.length) return telemetry;
      final distance = (bytes[offset] & 0xFF) |
          ((bytes[offset + 1] & 0xFF) << 8) |
          ((bytes[offset + 2] & 0xFF) << 16);
      telemetry = telemetry.copyWith(distanceMeters: distance.toDouble());
      offset += 3;
    }

    // Bit 3: Inclination (sint16, 0.1%) + Ramp Angle (sint16)
    if ((flags & 0x0008) != 0) {
      if (offset + 4 > bytes.length) return telemetry;
      final rawIncline = _readInt16LE(bytes, offset);
      telemetry = telemetry.copyWith(inclinePercent: rawIncline * 0.1);
      offset += 4;
    }

    // Bit 4: Elevation Gain (4 bytes)
    if ((flags & 0x0010) != 0) {
      if (offset + 4 > bytes.length) return telemetry;
      offset += 4;
    }

    // Bit 5: Instantaneous Pace (1 byte)
    if ((flags & 0x0020) != 0) {
      if (offset + 1 > bytes.length) return telemetry;
      offset += 1;
    }

    // Bit 6: Average Pace (1 byte)
    if ((flags & 0x0040) != 0) {
      if (offset + 1 > bytes.length) return telemetry;
      offset += 1;
    }

    // Bit 7: Expended Energy (Total uint16, PerHour uint16, PerMin uint8 = 5 bytes)
    if ((flags & 0x0080) != 0) {
      if (offset + 5 > bytes.length) return telemetry;
      final totalEnergy = _readUInt16LE(bytes, offset);
      if (totalEnergy != 0xFFFF) {
        telemetry = telemetry.copyWith(calories: totalEnergy);
      }
      offset += 5;
    }

    // Bit 8: Heart Rate (1 byte)
    if ((flags & 0x0100) != 0) {
      if (offset + 1 > bytes.length) return telemetry;
      offset += 1;
    }

    // Bit 9: Metabolic Equivalent (1 byte)
    if ((flags & 0x0200) != 0) {
      if (offset + 1 > bytes.length) return telemetry;
      offset += 1;
    }

    // Bit 10: Elapsed Time (uint16 LE, seconds)
    if ((flags & 0x0400) != 0) {
      if (offset + 2 > bytes.length) return telemetry;
      final seconds = _readUInt16LE(bytes, offset);
      telemetry = telemetry.copyWith(elapsedSeconds: seconds);
      offset += 2;
    }

    // Bit 11: Remaining Time (2 bytes)
    if ((flags & 0x0800) != 0) {
      if (offset + 2 > bytes.length) return telemetry;
      offset += 2;
    }

    // Bit 12: Force on Belt + Power Output (4 bytes)
    if ((flags & 0x1000) != 0) {
      if (offset + 4 > bytes.length) return telemetry;
      offset += 4;
    }

    return telemetry;
  }

  static TreadmillRunState? decodeMachineStatus(List<int> bytes) {
    if (bytes.isEmpty) return null;
    return switch (bytes.first) {
      0x02 => TreadmillRunState.idle,
      0x03 => TreadmillRunState.idle,
      0x04 => TreadmillRunState.running,
      _ => null,
    };
  }

  static int _readUInt16LE(List<int> bytes, int offset) =>
      (bytes[offset] & 0xFF) | ((bytes[offset + 1] & 0xFF) << 8);

  static int _readInt16LE(List<int> bytes, int offset) {
    final unsigned = _readUInt16LE(bytes, offset);
    return unsigned >= 0x8000 ? unsigned - 0x10000 : unsigned;
  }

  static int _readUInt32LE(List<int> bytes, int offset) =>
      (bytes[offset] & 0xFF) |
      ((bytes[offset + 1] & 0xFF) << 8) |
      ((bytes[offset + 2] & 0xFF) << 16) |
      ((bytes[offset + 3] & 0xFF) << 24);
}
