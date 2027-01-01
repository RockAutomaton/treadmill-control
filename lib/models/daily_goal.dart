import 'workout_history.dart';

class DailyGoalProgress {
  const DailyGoalProgress({
    required this.targetMinutes,
    required this.todaySeconds,
    required this.currentStreakDays,
    required this.bestStreakDays,
  });

  final int targetMinutes;
  final int todaySeconds;
  final int currentStreakDays;
  final int bestStreakDays;

  int get targetSeconds => targetMinutes * 60;

  double get progress => targetSeconds <= 0
      ? 0.0
      : (todaySeconds / targetSeconds).clamp(0.0, 1.0);

  bool get metToday => targetSeconds > 0 && todaySeconds >= targetSeconds;

  int get todayMinutes => todaySeconds ~/ 60;

  static DailyGoalProgress compute(
    List<WorkoutSessionRecord> records, {
    required int targetMinutes,
    int activeSessionSeconds = 0,
    DateTime? now,
  }) {
    final ref = now ?? DateTime.now();
    final today = DateTime.utc(ref.year, ref.month, ref.day);
    final goalSeconds = targetMinutes <= 0 ? 1800 : targetMinutes * 60;

    final secondsByDay = <DateTime, int>{};
    for (final r in records) {
      final d = DateTime.utc(r.startedAt.year, r.startedAt.month, r.startedAt.day);
      secondsByDay[d] = (secondsByDay[d] ?? 0) + r.durationSeconds;
    }
    if (activeSessionSeconds > 0) {
      secondsByDay[today] = (secondsByDay[today] ?? 0) + activeSessionSeconds;
    }

    final todaySeconds = secondsByDay[today] ?? 0;

    final qualifiedDays = secondsByDay.entries
        .where((e) => e.value >= goalSeconds)
        .map((e) => e.key)
        .toList()
      ..sort();

    final qualifiedSet = qualifiedDays.toSet();

    // Current streak: count backwards from today if met today, otherwise from yesterday
    var currentStreak = 0;
    var cursor = qualifiedSet.contains(today)
        ? today
        : today.subtract(const Duration(days: 1));
    while (qualifiedSet.contains(cursor)) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    // Best streak across all recorded history
    var bestStreak = 0;
    var running = 0;
    DateTime? prev;
    for (final day in qualifiedDays) {
      if (prev != null && day.difference(prev).inDays == 1) {
        running++;
      } else {
        running = 1;
      }
      if (running > bestStreak) bestStreak = running;
      prev = day;
    }

    return DailyGoalProgress(
      targetMinutes: targetMinutes,
      todaySeconds: todaySeconds,
      currentStreakDays: currentStreak,
      bestStreakDays: bestStreak,
    );
  }
}
