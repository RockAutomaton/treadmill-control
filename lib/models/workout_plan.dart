import 'dart:convert';

class WorkoutSegment {
  const WorkoutSegment({
    required this.label,
    required this.durationSeconds,
    required this.speedKmh,
    this.inclinePercent,
  });

  final String label;
  final int durationSeconds;
  final double speedKmh;
  final double? inclinePercent;

  WorkoutSegment copyWith({
    String? label,
    int? durationSeconds,
    double? speedKmh,
    double? inclinePercent,
    bool clearIncline = false,
  }) {
    return WorkoutSegment(
      label: label ?? this.label,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      speedKmh: speedKmh ?? this.speedKmh,
      inclinePercent:
          clearIncline ? null : (inclinePercent ?? this.inclinePercent),
    );
  }

  Map<String, dynamic> toJson() => {
        'label': label,
        'durationSeconds': durationSeconds,
        'speedKmh': speedKmh,
        if (inclinePercent != null) 'inclinePercent': inclinePercent,
      };

  factory WorkoutSegment.fromJson(Map<String, dynamic> json) {
    final rawDur = (json['durationSeconds'] as num?)?.toInt() ?? 60;
    final rawSpeed = (json['speedKmh'] as num?)?.toDouble() ?? 2.0;
    final rawIncline = (json['inclinePercent'] as num?)?.toDouble();
    return WorkoutSegment(
      label: (json['label'] as String?)?.trim().isNotEmpty == true
          ? (json['label'] as String).trim()
          : 'Interval',
      durationSeconds: rawDur < 5 ? 5 : rawDur,
      speedKmh: rawSpeed,
      inclinePercent: rawIncline,
    );
  }
}

class WorkoutPlan {
  const WorkoutPlan({
    required this.id,
    required this.name,
    required this.segments,
    this.isBuiltIn = false,
  });

  final String id;
  final String name;
  final List<WorkoutSegment> segments;
  final bool isBuiltIn;

  int get totalDurationSeconds =>
      segments.fold(0, (sum, seg) => sum + seg.durationSeconds);

  bool get isSingleTimer => segments.length == 1;

  String get formattedTotalDuration =>
      WorkoutRunner.formatDuration(totalDurationSeconds);

  factory WorkoutPlan.quickTimer({
    required int minutes,
    required double speedKmh,
  }) {
    final safeMin = minutes < 1 ? 1 : minutes;
    return WorkoutPlan(
      id: 'quick_${safeMin}m',
      name: '$safeMin min Timer',
      segments: [
        WorkoutSegment(
          label: 'Walk',
          durationSeconds: safeMin * 60,
          speedKmh: speedKmh,
        ),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'segments': segments.map((s) => s.toJson()).toList(),
      };

  factory WorkoutPlan.fromJson(Map<String, dynamic> json) {
    final rawSegments = json['segments'] as List<dynamic>? ?? const [];
    final segments = rawSegments
        .whereType<Map<String, dynamic>>()
        .map(WorkoutSegment.fromJson)
        .toList();
    return WorkoutPlan(
      id: (json['id'] as String?) ??
          'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : 'Custom Workout',
      segments: segments.isEmpty
          ? const [WorkoutSegment(label: 'Walk', durationSeconds: 600, speedKmh: 2.5)]
          : segments,
      isBuiltIn: false,
    );
  }

  static String encodeList(List<WorkoutPlan> plans) =>
      jsonEncode(plans.map((p) => p.toJson()).toList());

  static List<WorkoutPlan> decodeList(String? source) {
    if (source == null || source.isEmpty) return [];
    try {
      final decoded = jsonDecode(source);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(WorkoutPlan.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static const List<WorkoutPlan> builtInPlans = [
    WorkoutPlan(
      id: 'builtin_steady_30',
      name: '30 min Steady Walk',
      isBuiltIn: true,
      segments: [
        WorkoutSegment(label: 'Steady Walk', durationSeconds: 1800, speedKmh: 2.5),
      ],
    ),
    WorkoutPlan(
      id: 'builtin_interval_20',
      name: '20 min Interval Walk',
      isBuiltIn: true,
      segments: [
        WorkoutSegment(label: 'Warm-up', durationSeconds: 180, speedKmh: 2.0),
        WorkoutSegment(label: 'Brisk', durationSeconds: 300, speedKmh: 4.0),
        WorkoutSegment(label: 'Recovery', durationSeconds: 120, speedKmh: 2.5),
        WorkoutSegment(label: 'Power', durationSeconds: 300, speedKmh: 4.5),
        WorkoutSegment(label: 'Recovery', durationSeconds: 120, speedKmh: 2.5),
        WorkoutSegment(label: 'Cool-down', durationSeconds: 180, speedKmh: 2.0),
      ],
    ),
    WorkoutPlan(
      id: 'builtin_pyramid_30',
      name: '30 min Pyramid Walk',
      isBuiltIn: true,
      segments: [
        WorkoutSegment(label: 'Warm-up', durationSeconds: 300, speedKmh: 2.0),
        WorkoutSegment(label: 'Moderate', durationSeconds: 300, speedKmh: 3.0),
        WorkoutSegment(label: 'Brisk', durationSeconds: 600, speedKmh: 4.5),
        WorkoutSegment(label: 'Moderate', durationSeconds: 300, speedKmh: 3.0),
        WorkoutSegment(label: 'Cool-down', durationSeconds: 300, speedKmh: 2.0),
      ],
    ),
    WorkoutPlan(
      id: 'builtin_hill_climb_20',
      name: '20 min Hill Climb',
      isBuiltIn: true,
      segments: [
        WorkoutSegment(
          label: 'Warm-up',
          durationSeconds: 180,
          speedKmh: 2.5,
          inclinePercent: 0,
        ),
        WorkoutSegment(
          label: 'Rolling Hill',
          durationSeconds: 240,
          speedKmh: 3.5,
          inclinePercent: 3,
        ),
        WorkoutSegment(
          label: 'Steep Climb',
          durationSeconds: 240,
          speedKmh: 3.2,
          inclinePercent: 6,
        ),
        WorkoutSegment(
          label: 'Summit Push',
          durationSeconds: 180,
          speedKmh: 3.0,
          inclinePercent: 9,
        ),
        WorkoutSegment(
          label: 'Descent',
          durationSeconds: 180,
          speedKmh: 3.5,
          inclinePercent: 3,
        ),
        WorkoutSegment(
          label: 'Cool-down',
          durationSeconds: 180,
          speedKmh: 2.0,
          inclinePercent: 0,
        ),
      ],
    ),
  ];
}

enum WorkoutTickEvent { none, segmentChanged, completed }

class WorkoutTickResult {
  const WorkoutTickResult({
    required this.event,
    this.newSegment,
  });

  final WorkoutTickEvent event;
  final WorkoutSegment? newSegment;
}

class WorkoutRunner {
  WorkoutPlan? activePlan;
  int currentSegmentIndex = 0;
  int segmentRemainingSeconds = 0;
  bool hasCompleted = false;
  String? completedPlanName;

  bool get hasActivePlan => activePlan != null;

  WorkoutSegment? get currentSegment {
    final plan = activePlan;
    if (plan == null || currentSegmentIndex >= plan.segments.length) {
      return null;
    }
    return plan.segments[currentSegmentIndex];
  }

  WorkoutSegment? get nextSegment {
    final plan = activePlan;
    if (plan == null || currentSegmentIndex + 1 >= plan.segments.length) {
      return null;
    }
    return plan.segments[currentSegmentIndex + 1];
  }

  int get totalRemainingSeconds {
    final plan = activePlan;
    if (plan == null) return 0;
    var remaining = segmentRemainingSeconds;
    for (var i = currentSegmentIndex + 1; i < plan.segments.length; i++) {
      remaining += plan.segments[i].durationSeconds;
    }
    return remaining;
  }

  double get progress {
    final plan = activePlan;
    if (plan == null || plan.totalDurationSeconds <= 0) return 0.0;
    final done = plan.totalDurationSeconds - totalRemainingSeconds;
    return (done / plan.totalDurationSeconds).clamp(0.0, 1.0);
  }

  void load(WorkoutPlan plan) {
    if (plan.segments.isEmpty) return;
    activePlan = plan;
    currentSegmentIndex = 0;
    segmentRemainingSeconds = plan.segments.first.durationSeconds;
    hasCompleted = false;
    completedPlanName = null;
  }

  void clear() {
    activePlan = null;
    currentSegmentIndex = 0;
    segmentRemainingSeconds = 0;
    hasCompleted = false;
    completedPlanName = null;
  }

  WorkoutTickResult tick({required bool isBeltRunning}) {
    final plan = activePlan;
    if (!isBeltRunning || plan == null) {
      return const WorkoutTickResult(event: WorkoutTickEvent.none);
    }

    segmentRemainingSeconds--;
    if (segmentRemainingSeconds > 0) {
      return const WorkoutTickResult(event: WorkoutTickEvent.none);
    }

    if (currentSegmentIndex + 1 < plan.segments.length) {
      currentSegmentIndex++;
      final next = plan.segments[currentSegmentIndex];
      segmentRemainingSeconds = next.durationSeconds;
      return WorkoutTickResult(
        event: WorkoutTickEvent.segmentChanged,
        newSegment: next,
      );
    } else {
      hasCompleted = true;
      completedPlanName = plan.name;
      activePlan = null;
      currentSegmentIndex = 0;
      segmentRemainingSeconds = 0;
      return const WorkoutTickResult(event: WorkoutTickEvent.completed);
    }
  }

  WorkoutSegment? skipToNextSegment() {
    final plan = activePlan;
    if (plan == null || currentSegmentIndex + 1 >= plan.segments.length) {
      return null;
    }
    currentSegmentIndex++;
    final next = plan.segments[currentSegmentIndex];
    segmentRemainingSeconds = next.durationSeconds;
    return next;
  }

  /// Fast-forwards the active workout by [seconds] without triggering callbacks.
  void fastForward(int seconds) {
    final plan = activePlan;
    if (plan == null || seconds <= 0) return;
    var left = seconds;
    while (left > 0 && activePlan != null) {
      if (left < segmentRemainingSeconds) {
        segmentRemainingSeconds -= left;
        left = 0;
      } else {
        left -= segmentRemainingSeconds;
        if (currentSegmentIndex + 1 < plan.segments.length) {
          currentSegmentIndex++;
          segmentRemainingSeconds = plan.segments[currentSegmentIndex].durationSeconds;
        } else {
          hasCompleted = true;
          completedPlanName = plan.name;
          activePlan = null;
          currentSegmentIndex = 0;
          segmentRemainingSeconds = 0;
          left = 0;
        }
      }
    }
  }

  static String formatDuration(int totalSeconds) {
    final safe = totalSeconds < 0 ? 0 : totalSeconds;
    final hours = safe ~/ 3600;
    final minutes = (safe % 3600) ~/ 60;
    final seconds = safe % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$mm:$ss';
    }
    return '$mm:$ss';
  }
}
