enum TreadmillProtocol {
  fitShow('FitShow (0xFFF0)', 'FitShow'),
  ftms('FTMS (0x1826)', 'FTMS'),
  kingSmith('KingSmith (0xFE00)', 'KingSmith'),
  serialFfe0('Serial OEM (0xFFE0)', 'Serial'),
  sole('Sole / Spirit (ISSC)', 'Sole'),
  domyos('Domyos / Decathlon', 'Domyos'),
  unknown('Unknown (Inspect)', 'Unknown');

  const TreadmillProtocol(this.displayName, this.shortName);
  final String displayName;
  final String shortName;
}

enum TreadmillRunState {
  idle('Idle'),
  starting('Starting'),
  running('Running'),
  paused('Paused'),
  stopping('Stopping'),
  error('Error');

  const TreadmillRunState(this.label);
  final String label;
}

enum SpeedUnit {
  kmh('km/h', 'km'),
  mph('mph', 'mi');

  const SpeedUnit(this.label, this.distanceLabel);
  final String label;
  final String distanceLabel;

  static const double _kmPerMile = 1.609344;

  List<double> get presets => switch (this) {
        SpeedUnit.kmh => const [1.0, 2.0, 3.0, 4.0, 5.0, 6.0],
        SpeedUnit.mph => const [0.6, 1.2, 2.0, 2.5, 3.0, 3.7],
      };

  double toDisplay(double kmh) => switch (this) {
        SpeedUnit.kmh => kmh,
        SpeedUnit.mph => kmh / _kmPerMile,
      };

  double toKmh(double display) => switch (this) {
        SpeedUnit.kmh => display,
        SpeedUnit.mph => display * _kmPerMile,
      };

  String formatDistance(double meters) => switch (this) {
        SpeedUnit.kmh => (meters / 1000.0).toStringAsFixed(2),
        SpeedUnit.mph => ((meters / 1000.0) / _kmPerMile).toStringAsFixed(2),
      };

  String get paceUnitLabel => switch (this) {
        SpeedUnit.kmh => 'min/km',
        SpeedUnit.mph => 'min/mi',
      };

  String formatPace(double speedKmh) {
    if (speedKmh < 0.3) return '--:--';
    final displaySpeed = toDisplay(speedKmh);
    if (displaySpeed <= 0) return '--:--';
    final totalSeconds = ((60.0 / displaySpeed) * 60.0).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  static SpeedUnit fromStorage(String? value) {
    return SpeedUnit.values.firstWhere(
      (u) => u.label == value,
      orElse: () => SpeedUnit.kmh,
    );
  }
}

class SpeedRange {
  const SpeedRange({
    required this.minKmh,
    required this.maxKmh,
    required this.incrementKmh,
  });

  static const SpeedRange defaultRange = SpeedRange(
    minKmh: 0.5,
    maxKmh: 12.0,
    incrementKmh: 0.1,
  );

  final double minKmh;
  final double maxKmh;
  final double incrementKmh;

  factory SpeedRange.safe({
    required double minKmh,
    required double maxKmh,
    required double incrementKmh,
  }) {
    final safeMin = minKmh < 0 ? 0.0 : minKmh;
    final safeMax = maxKmh < safeMin ? safeMin : maxKmh;
    final safeInc = incrementKmh > 0 ? incrementKmh : 0.1;
    return SpeedRange(minKmh: safeMin, maxKmh: safeMax, incrementKmh: safeInc);
  }

  double clamp(double kmh) {
    if (kmh < minKmh) return minKmh;
    if (kmh > maxKmh) return maxKmh;
    return kmh;
  }

  @override
  bool operator ==(Object other) =>
      other is SpeedRange &&
      other.minKmh == minKmh &&
      other.maxKmh == maxKmh &&
      other.incrementKmh == incrementKmh;

  @override
  int get hashCode => Object.hash(minKmh, maxKmh, incrementKmh);
}

class InclineRange {
  const InclineRange({
    required this.minPercent,
    required this.maxPercent,
    required this.incrementPercent,
  });

  static const InclineRange unsupported = InclineRange(
    minPercent: 0,
    maxPercent: 0,
    incrementPercent: 1.0,
  );

  final double minPercent;
  final double maxPercent;
  final double incrementPercent;

  bool get isSupported => maxPercent > minPercent;

  factory InclineRange.safe({
    required double minPercent,
    required double maxPercent,
    required double incrementPercent,
  }) {
    final safeMax = maxPercent < minPercent ? minPercent : maxPercent;
    final safeInc = incrementPercent > 0 ? incrementPercent : 1.0;
    return InclineRange(
      minPercent: minPercent,
      maxPercent: safeMax,
      incrementPercent: safeInc,
    );
  }

  double clamp(double percent) {
    if (percent < minPercent) return minPercent;
    if (percent > maxPercent) return maxPercent;
    return percent;
  }

  double snap(double percent) {
    final clamped = clamp(percent);
    final steps = ((clamped - minPercent) / incrementPercent).round();
    final snapped = minPercent + (steps * incrementPercent);
    return (clamp(snapped) * 10.0).round() / 10.0;
  }

  List<double> get presets {
    if (!isSupported) return const [];
    const candidates = [-3.0, 0.0, 2.0, 4.0, 6.0, 8.0, 10.0, 12.0, 15.0];
    final result = <double>[];
    for (final c in candidates) {
      if (c >= minPercent - 0.01 && c <= maxPercent + 0.01) {
        final s = snap(c);
        if (!result.any((v) => (v - s).abs() < 0.05)) {
          result.add(s);
        }
      }
    }
    if (!result.any((v) => (v - maxPercent).abs() < 0.05) &&
        (maxPercent - maxPercent.roundToDouble()).abs() < 0.05) {
      result.add(snap(maxPercent));
    }
    result.sort();
    if (result.length > 6) {
      final keepZero = result.contains(0.0);
      final trimmed = <double>[];
      if (keepZero) trimmed.add(0.0);
      final others = result.where((v) => v != 0.0).toList();
      final step = (others.length / (keepZero ? 5 : 6)).ceil();
      for (var i = 0; i < others.length && trimmed.length < 6; i += step) {
        trimmed.add(others[i]);
      }
      if (!trimmed.contains(result.last)) {
        if (trimmed.length >= 6) {
          trimmed[trimmed.length - 1] = result.last;
        } else {
          trimmed.add(result.last);
        }
      }
      trimmed.sort();
      return trimmed;
    }
    return result;
  }

  @override
  bool operator ==(Object other) =>
      other is InclineRange &&
      other.minPercent == minPercent &&
      other.maxPercent == maxPercent &&
      other.incrementPercent == incrementPercent;

  @override
  int get hashCode => Object.hash(minPercent, maxPercent, incrementPercent);
}

class TreadmillTelemetry {
  const TreadmillTelemetry({
    this.speedKmh = 0,
    this.inclinePercent = 0,
    this.distanceMeters = 0,
    this.elapsedSeconds = 0,
    this.calories = 0,
    this.heartRateBpm,
    this.runState = TreadmillRunState.idle,
  });

  final double speedKmh;
  final double inclinePercent;
  final double distanceMeters;
  final int elapsedSeconds;
  final int calories;
  final int? heartRateBpm;
  final TreadmillRunState runState;

  TreadmillTelemetry copyWith({
    double? speedKmh,
    double? inclinePercent,
    double? distanceMeters,
    int? elapsedSeconds,
    int? calories,
    int? heartRateBpm,
    bool clearHeartRate = false,
    TreadmillRunState? runState,
  }) {
    return TreadmillTelemetry(
      speedKmh: speedKmh ?? this.speedKmh,
      inclinePercent: inclinePercent ?? this.inclinePercent,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      calories: calories ?? this.calories,
      heartRateBpm: clearHeartRate ? null : (heartRateBpm ?? this.heartRateBpm),
      runState: runState ?? this.runState,
    );
  }

  String get formattedElapsedTime {
    final hours = elapsedSeconds ~/ 3600;
    final minutes = (elapsedSeconds % 3600) ~/ 60;
    final seconds = elapsedSeconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }
}

class GattCharacteristicInfo {
  const GattCharacteristicInfo({
    required this.uuid,
    required this.properties,
  });

  final String uuid;
  final List<String> properties;
}

class GattServiceInfo {
  const GattServiceInfo({
    required this.uuid,
    required this.characteristics,
  });

  final String uuid;
  final List<GattCharacteristicInfo> characteristics;
}

class BleLogEntry {
  BleLogEntry({
    required this.direction,
    required this.message,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  final DateTime timestamp;
  final String direction;
  final String message;
}

String hexString(List<int> bytes) {
  return bytes
      .map((b) => (b & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');
}

List<int>? parseHexString(String input) {
  final cleaned = input
      .replaceAll('0x', '')
      .replaceAll('0X', '')
      .replaceAll(' ', '')
      .replaceAll('-', '')
      .replaceAll(':', '')
      .replaceAll(',', '');
  if (cleaned.isEmpty || cleaned.length.isOdd) return null;
  final result = <int>[];
  for (var i = 0; i < cleaned.length; i += 2) {
    final parsed = int.tryParse(cleaned.substring(i, i + 2), radix: 16);
    if (parsed == null) return null;
    result.add(parsed);
  }
  return result;
}

String normalizeBleUuid(String uuid) {
  final upper = uuid.toUpperCase();
  if (upper.length == 36 &&
      upper.startsWith('0000') &&
      upper.endsWith('-0000-1000-8000-00805F9B34FB')) {
    return upper.substring(4, 8);
  }
  return upper;
}

class TreadmillDiscovery {
  static const String heartRateServiceUuid = '180D';

  static const Set<String> knownServiceUuids = {
    '1826',
    'FFF0',
    'FE00',
    'FFE0',
    '49535343-FE7D-4AE5-8FA9-9FAFD205E455',
  };

  static const List<String> knownNameKeywords = [
    'fs-',
    'ljj',
    'ftms',
    'treadmill',
    'walkingpad',
    'ks-',
    'pitpat',
    'wellfit',
    'spax',
    'deerrun',
    'urevo',
    'sperax',
    'kiddoza',
    'run',
    'walk',
    'pad',
    'fit',
    'xm',
    'merach',
    'mobvoi',
    'sole',
    'spirit',
    'xterra',
    'domyos',
    't520',
    't900',
    'run100',
    'horizon',
    'bowflex',
    'nordictrack',
    'proform',
    'lifespan',
    'homefitness',
    'ypoo',
  ];

  static bool isLikelyTreadmill({
    required String name,
    required List<String> advertisedServiceUuids,
  }) {
    for (final uuid in advertisedServiceUuids) {
      if (knownServiceUuids.contains(normalizeBleUuid(uuid))) {
        return true;
      }
    }
    final lower = name.toLowerCase();
    return knownNameKeywords.any(lower.contains);
  }
}
