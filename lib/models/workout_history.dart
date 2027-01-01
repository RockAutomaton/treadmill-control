import 'dart:convert';

class WorkoutSessionRecord {
  const WorkoutSessionRecord({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    required this.distanceMeters,
    required this.calories,
    required this.avgSpeedKmh,
    required this.maxSpeedKmh,
    required this.workoutName,
    this.completedPlan = false,
    this.elevationGainMeters = 0,
    this.maxInclinePercent = 0,
    this.avgHeartRateBpm,
    this.maxHeartRateBpm,
  });

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final int durationSeconds;
  final double distanceMeters;
  final int calories;
  final double avgSpeedKmh;
  final double maxSpeedKmh;
  final String workoutName;
  final bool completedPlan;
  final double elevationGainMeters;
  final double maxInclinePercent;
  final int? avgHeartRateBpm;
  final int? maxHeartRateBpm;

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt.toIso8601String(),
        'durationSeconds': durationSeconds,
        'distanceMeters': distanceMeters,
        'calories': calories,
        'avgSpeedKmh': avgSpeedKmh,
        'maxSpeedKmh': maxSpeedKmh,
        'workoutName': workoutName,
        'completedPlan': completedPlan,
        'elevationGainMeters': elevationGainMeters,
        'maxInclinePercent': maxInclinePercent,
        if (avgHeartRateBpm != null) 'avgHeartRateBpm': avgHeartRateBpm,
        if (maxHeartRateBpm != null) 'maxHeartRateBpm': maxHeartRateBpm,
      };

  factory WorkoutSessionRecord.fromJson(Map<String, dynamic> json) {
    final start = DateTime.tryParse((json['startedAt'] as String?) ?? '') ??
        DateTime.now();
    final end = DateTime.tryParse((json['endedAt'] as String?) ?? '') ?? start;
    return WorkoutSessionRecord(
      id: (json['id'] as String?) ?? '${start.microsecondsSinceEpoch}',
      startedAt: start,
      endedAt: end,
      durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 0,
      distanceMeters: (json['distanceMeters'] as num?)?.toDouble() ?? 0,
      calories: (json['calories'] as num?)?.toInt() ?? 0,
      avgSpeedKmh: (json['avgSpeedKmh'] as num?)?.toDouble() ?? 0,
      maxSpeedKmh: (json['maxSpeedKmh'] as num?)?.toDouble() ?? 0,
      workoutName: (json['workoutName'] as String?)?.trim().isNotEmpty == true
          ? (json['workoutName'] as String).trim()
          : 'Free Walk',
      completedPlan: (json['completedPlan'] as bool?) ?? false,
      elevationGainMeters:
          (json['elevationGainMeters'] as num?)?.toDouble() ?? 0,
      maxInclinePercent: (json['maxInclinePercent'] as num?)?.toDouble() ?? 0,
      avgHeartRateBpm: (json['avgHeartRateBpm'] as num?)?.toInt(),
      maxHeartRateBpm: (json['maxHeartRateBpm'] as num?)?.toInt(),
    );
  }

  static String encodeList(List<WorkoutSessionRecord> records) =>
      jsonEncode(records.map((r) => r.toJson()).toList());

  static String toCsv(List<WorkoutSessionRecord> records) {
    final buf = StringBuffer();
    buf.writeln(
      'started_at,ended_at,workout_name,duration_seconds,distance_km,avg_speed_kmh,max_speed_kmh,calories,completed_plan,elevation_gain_m,max_incline_percent,avg_hr_bpm,max_hr_bpm',
    );
    for (final r in records) {
      final escapedName = '"${r.workoutName.replaceAll('"', '""')}"';
      buf.writeln(
        [
          r.startedAt.toIso8601String(),
          r.endedAt.toIso8601String(),
          escapedName,
          r.durationSeconds,
          (r.distanceMeters / 1000.0).toStringAsFixed(3),
          r.avgSpeedKmh.toStringAsFixed(2),
          r.maxSpeedKmh.toStringAsFixed(2),
          r.calories,
          r.completedPlan,
          r.elevationGainMeters.toStringAsFixed(1),
          r.maxInclinePercent.toStringAsFixed(1),
          r.avgHeartRateBpm ?? '',
          r.maxHeartRateBpm ?? '',
        ].join(','),
      );
    }
    return buf.toString();
  }

  static List<WorkoutSessionRecord> decodeList(String? source) {
    if (source == null || source.isEmpty) return [];
    try {
      final decoded = jsonDecode(source);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(WorkoutSessionRecord.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

class WorkoutHistoryStats {
  const WorkoutHistoryStats({
    required this.totalWorkouts,
    required this.totalSeconds,
    required this.totalDistanceMeters,
    required this.totalCalories,
    required this.weekWorkouts,
    required this.weekSeconds,
    required this.weekDistanceMeters,
    required this.weekCalories,
  });

  final int totalWorkouts;
  final int totalSeconds;
  final double totalDistanceMeters;
  final int totalCalories;
  final int weekWorkouts;
  final int weekSeconds;
  final double weekDistanceMeters;
  final int weekCalories;

  factory WorkoutHistoryStats.fromRecords(
    List<WorkoutSessionRecord> records, {
    DateTime? now,
  }) {
    final cutoff = (now ?? DateTime.now()).subtract(const Duration(days: 7));
    var totalW = 0;
    var totalS = 0;
    var totalD = 0.0;
    var totalC = 0;
    var weekW = 0;
    var weekS = 0;
    var weekD = 0.0;
    var weekC = 0;

    for (final r in records) {
      totalW++;
      totalS += r.durationSeconds;
      totalD += r.distanceMeters;
      totalC += r.calories;
      if (!r.startedAt.isBefore(cutoff)) {
        weekW++;
        weekS += r.durationSeconds;
        weekD += r.distanceMeters;
        weekC += r.calories;
      }
    }

    return WorkoutHistoryStats(
      totalWorkouts: totalW,
      totalSeconds: totalS,
      totalDistanceMeters: totalD,
      totalCalories: totalC,
      weekWorkouts: weekW,
      weekSeconds: weekS,
      weekDistanceMeters: weekD,
      weekCalories: weekC,
    );
  }
}
