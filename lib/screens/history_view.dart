import 'package:material_ui/material_ui.dart';

import '../models/workout_history.dart';
import '../models/workout_plan.dart';
import '../services/treadmill_ble_controller.dart';
import '../theme/app_theme.dart';

class HistoryView extends StatelessWidget {
  const HistoryView({super.key, required this.controller});

  final TreadmillBleController controller;

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(dt.year, dt.month, dt.day);
    final time =
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    if (date == today) {
      return 'Today • $time';
    }
    if (date == today.subtract(const Duration(days: 1))) {
      return 'Yesterday • $time';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]} • $time';
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear workout history?'),
        content: const Text(
          'This will permanently remove all saved walk records from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  AppSemanticColors.stopRed(Theme.of(context).brightness),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      controller.clearHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stats = controller.historyStats;
    final unit = controller.speedUnit;
    final records = controller.visibleHistory;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // This Week Summary Card
        Card(
          color: cs.primaryContainer.withValues(alpha: 0.28),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.calendar_today_rounded, size: 16, color: cs.primary),
                    const SizedBox(width: 8),
                    Text(
                      'LAST 7 DAYS',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.1,
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    if (controller.isDemoMode) ...[
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'DEMO DATA',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: cs.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _summaryMetric(context, '${stats.weekWorkouts}', 'Walks'),
                    _summaryMetric(
                      context,
                      WorkoutRunner.formatDuration(stats.weekSeconds),
                      'Time',
                    ),
                    _summaryMetric(
                      context,
                      '${unit.formatDistance(stats.weekDistanceMeters)} ${unit.distanceLabel}',
                      'Distance',
                    ),
                    _summaryMetric(context, '${stats.weekCalories}', 'kcal'),
                  ],
                ),
                const SizedBox(height: 16),
                _SevenDayBarChart(records: records),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // All-Time Compact Strip
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Text(
                  'ALL TIME',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.0,
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      '${stats.totalWorkouts} walks • ${WorkoutRunner.formatDuration(stats.totalSeconds)} • ${unit.formatDistance(stats.totalDistanceMeters)} ${unit.distanceLabel}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(
              'Recent Walks',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const Spacer(),
            if (records.isNotEmpty) ...[
              TextButton.icon(
                onPressed: () async {
                  await controller.copyHistoryCsvToClipboard();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('History CSV copied to clipboard'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                icon: const Icon(Icons.download_outlined, size: 17),
                label: const Text('Export CSV'),
              ),
              TextButton.icon(
                onPressed: () => _confirmClearAll(context),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Clear'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        if (records.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
              child: Column(
                children: [
                  Icon(
                    Icons.history_rounded,
                    size: 48,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No workouts recorded yet',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Walks of 10 seconds or more are saved automatically when you stop or complete a timer.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          )
        else
          ...records.map((r) => _recordCard(context, r)),
      ],
    );
  }

  Widget _summaryMetric(BuildContext context, String value, String label) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recordCard(BuildContext context, WorkoutSessionRecord record) {
    final cs = Theme.of(context).colorScheme;
    final unit = controller.speedUnit;
    final avgDisplay = unit.toDisplay(record.avgSpeedKmh).toStringAsFixed(1);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              record.workoutName,
                              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (record.completedPlan) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: cs.primary.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Completed',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: cs.primary,
                                ),
                              ),
                            ),
                          ],
                          if (record.elevationGainMeters >= 1) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: cs.surfaceContainerHighest
                                    .withValues(alpha: 0.65),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '▲ ${record.elevationGainMeters.round()}m',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatDate(record.startedAt),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  tooltip: 'Delete entry',
                  onPressed: () => controller.deleteHistoryEntry(record.id),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _metricCell(
                  context,
                  Icons.schedule_rounded,
                  WorkoutRunner.formatDuration(record.durationSeconds),
                  'Time',
                ),
                _metricCell(
                  context,
                  Icons.straighten_rounded,
                  '${unit.formatDistance(record.distanceMeters)} ${unit.distanceLabel}',
                  'Distance',
                ),
                _metricCell(
                  context,
                  Icons.speed_rounded,
                  '$avgDisplay ${unit.label}',
                  'Avg',
                ),
                _metricCell(
                  context,
                  Icons.local_fire_department_outlined,
                  '${record.calories}',
                  'kcal',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricCell(
    BuildContext context,
    IconData icon,
    String value,
    String label,
  ) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontSize: 10,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SevenDayBarChart extends StatelessWidget {
  const _SevenDayBarChart({required this.records});

  final List<WorkoutSessionRecord> records;

  static const List<String> _weekdayLabels = [
    'M', 'T', 'W', 'T', 'F', 'S', 'S',
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
    final minutesByDay = List<int>.filled(7, 0);

    for (final r in records) {
      final d = DateTime(r.startedAt.year, r.startedAt.month, r.startedAt.day);
      final diff = today.difference(d).inDays;
      if (diff >= 0 && diff < 7) {
        minutesByDay[6 - diff] += (r.durationSeconds / 60.0).round();
      }
    }

    final maxMinutes = minutesByDay.fold<int>(0, (m, v) => v > m ? v : m);
    final chartMax = maxMinutes < 15 ? 15 : maxMinutes;

    return SizedBox(
      height: 82,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(7, (i) {
          final mins = minutesByDay[i];
          final isToday = i == 6;
          final fraction = mins > 0 ? (mins / chartMax).clamp(0.14, 1.0) : 0.0;
          final barHeight = mins > 0 ? 40.0 * fraction : 4.0;
          final weekday = _weekdayLabels[days[i].weekday - 1];

          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  mins > 0 ? '${mins}m' : '',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: isToday ? cs.primary : cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Container(
                  width: 18,
                  height: barHeight,
                  decoration: BoxDecoration(
                    color: mins > 0
                        ? (isToday
                            ? cs.primary
                            : cs.primary.withValues(alpha: 0.45))
                        : cs.onSurface.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  weekday,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                    color: isToday ? cs.primary : cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}
