/// Standard Bluetooth SIG Heart Rate Service (`0x180D` / `0x2A37`).
class HeartRateSample {
  const HeartRateSample({
    required this.bpm,
    this.sensorContact,
    this.rrIntervalsMs = const [],
  });

  final int bpm;
  final bool? sensorContact;
  final List<int> rrIntervalsMs;
}

class HeartRateProtocol {
  const HeartRateProtocol._();

  static const String serviceUuid = '180D';
  static const String measurementUuid = '2A37';

  static HeartRateSample? decodeMeasurement(List<int> bytes) {
    if (bytes.length < 2) return null;

    final flags = bytes[0] & 0xFF;
    final is16Bit = (flags & 0x01) != 0;
    final contactSupported = (flags & 0x04) != 0;
    final contactDetected = (flags & 0x02) != 0;
    final hasEnergy = (flags & 0x08) != 0;
    final hasRr = (flags & 0x10) != 0;

    var offset = 1;
    final int bpm;
    if (is16Bit) {
      if (offset + 2 > bytes.length) return null;
      bpm = (bytes[offset] & 0xFF) | ((bytes[offset + 1] & 0xFF) << 8);
      offset += 2;
    } else {
      bpm = bytes[offset] & 0xFF;
      offset += 1;
    }

    if (hasEnergy) {
      if (offset + 2 > bytes.length) return null;
      offset += 2;
    }

    final rrList = <int>[];
    if (hasRr) {
      while (offset + 2 <= bytes.length) {
        final raw = (bytes[offset] & 0xFF) | ((bytes[offset + 1] & 0xFF) << 8);
        rrList.add(((raw / 1024.0) * 1000.0).round());
        offset += 2;
      }
    }

    return HeartRateSample(
      bpm: bpm,
      sensorContact: contactSupported ? contactDetected : null,
      rrIntervalsMs: rrList,
    );
  }

  static String zoneLabel(int bpm) {
    if (bpm < 90) return 'Rest';
    if (bpm < 115) return 'Warm-up';
    if (bpm < 135) return 'Fat Burn';
    if (bpm < 158) return 'Cardio';
    return 'Peak';
  }
}
