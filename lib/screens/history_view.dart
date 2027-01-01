import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/daily_goal.dart';
import '../models/workout_export.dart';
import '../models/workout_history.dart';
import '../models/workout_plan.dart';
import '../services/export_service.dart';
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

  Rect? _originFromContext(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final offset = box.localToGlobal(Offset.zero);
    return offset & box.size;
  }

  void _showSnack(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _exportRecords(
    BuildContext context,
    WorkoutExportFormat format, {
    List<WorkoutSessionRecord>? subset,
    Rect? shareOrigin,
  }) async {
    final list = subset ?? controller.visibleHistory;
    if (list.isEmpty) return;
    final isSingle = subset != null && subset.length == 1;
    final filename = WorkoutExport.filenameFor(
      format,
      now: isSingle ? subset.first.startedAt : null,
      singleWalk: isSingle,
    );
    final content = WorkoutExport.formatRecords(list, format);

    try {
      final result = await ExportService.exportFile(
        filename: filename,
        content: content,
        mimeType: format.mimeType,
        subject: isSingle
            ? subset.first.workoutName
            : 'Treadmill Control History',
        shareOrigin: shareOrigin,
      );
      if (result.saved && result.message != null && context.mounted) {
        _showSnack(context, result.message!);
      }
    } catch (e) {
      if (context.mounted) {
        _showSnack(context, 'Export failed: $e');
      }
    }
  }

  Future<void> _handleImportResult(
    BuildContext context,
    String rawJson,
  ) async {
    final res = controller.importHistoryFromJson(rawJson);
    if (!res.valid) {
      _showSnack(context, 'Could not read backup JSON. Check file format.');
      return;
    }
    if (res.added == 0 && res.skipped > 0) {
      _showSnack(
        context,
        'All ${res.skipped} walk(s) were already in your history.',
      );
      return;
    }
    final dupNote =
        res.skipped > 0 ? ' (${res.skipped} duplicate(s) skipped)' : '';
    _showSnack(context, 'Imported ${res.added} walk(s)$dupNote.');
  }

  Future<void> _openExportSheet(BuildContext context) async {
    final records = controller.visibleHistory;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 520),
      builder: (sheetContext) {
        final cs = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.ios_share_rounded, size: 20, color: cs.primary),
                    const SizedBox(width: 8),
                    Text(
                      'Export & Backup',
                      style: Theme.of(sheetContext)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const Spacer(),
                    Text(
                      controller.isDemoMode
                          ? '${records.length} demo walks'
                          : '${records.length} walk${records.length == 1 ? '' : 's'}',
                      style: Theme.of(sheetContext)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (records.isNotEmpty) ...[
                  _exportFormatTile(
                    sheetContext,
                    format: WorkoutExportFormat.csv,
                    icon: Icons.table_chart_outlined,
                    allowCopy: true,
                  ),
                  const SizedBox(height: 10),
                  _exportFormatTile(
                    sheetContext,
                    format: WorkoutExportFormat.json,
                    icon: Icons.data_object_rounded,
                    allowCopy: true,
                  ),
                  const SizedBox(height: 10),
                  _exportFormatTile(
                    sheetContext,
                    format: WorkoutExportFormat.tcx,
                    icon: Icons.directions_run_rounded,
                    allowCopy: false,
                  ),
                  const SizedBox(height: 16),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                ] else ...[
                  Text(
                    'No walks recorded yet. Restore a previous JSON backup below.',
                    style: Theme.of(sheetContext)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                ],
                Text(
                  'Restore from Backup',
                  style: Theme.of(sheetContext).textTheme.labelMedium?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        try {
                          final raw = await ExportService.pickBackupJsonFile();
                          if (raw == null || !sheetContext.mounted) return;
                          Navigator.of(sheetContext).pop();
                          if (context.mounted) {
                            await _handleImportResult(context, raw);
                          }
                        } catch (e) {
                          if (sheetContext.mounted) {
                            _showSnack(sheetContext, 'Import failed: $e');
                          }
                        }
                      },
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: const Text('Import JSON File'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final data =
                            await Clipboard.getData(Clipboard.kTextPlain);
                        final text = data?.text ?? '';
                        if (!sheetContext.mounted) return;
                        Navigator.of(sheetContext).pop();
                        if (context.mounted) {
                          if (text.trim().isEmpty) {
                            _showSnack(context, 'Clipboard is empty.');
                          } else {
                            await _handleImportResult(context, text);
                          }
                        }
                      },
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      label: const Text('Paste JSON'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _exportFormatTile(
    BuildContext sheetContext, {
    required WorkoutExportFormat format,
    required IconData icon,
    required bool allowCopy,
  }) {
    final cs = Theme.of(sheetContext).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.onSurface.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: cs.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${format.label} (.${format.extension})',
                  style: Theme.of(sheetContext)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  format.description,
                  style: Theme.of(sheetContext)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (allowCopy)
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 18),
              tooltip: 'Copy ${format.extension.toUpperCase()}',
              onPressed: () async {
                await controller.copyHistoryToClipboard(format);
                if (!sheetContext.mounted) return;
                _showSnack(
                  sheetContext,
                  'Copied ${format.extension.toUpperCase()} to clipboard',
                );
              },
            ),
          Builder(
            builder: (btnCtx) => FilledButton(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: () async {
                final origin = _originFromContext(btnCtx);
                await _exportRecords(
                  sheetContext,
                  format,
                  shareOrigin: origin,
                );
              },
              child: const Text('Export'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showGoalPicker(BuildContext context) async {
    const options = [15, 20, 30, 45, 60, 90];
    final selected = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Daily Walk Goal'),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((m) {
            final isCurrent = controller.dailyGoalMinutes == m;
            return ChoiceChip(
              label: Text('$m min'),
              selected: isCurrent,
              onSelected: (_) => Navigator.of(dialogContext).pop(m),
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (selected != null) {
      controller.setDailyGoalMinutes(selected);
    }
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
    final goal = controller.dailyGoalProgress;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DailyGoalCard(
          goal: goal,
          onEditGoal: () => _showGoalPicker(context),
        ),
        const SizedBox(height: 10),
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
            TextButton.icon(
              onPressed: () => _openExportSheet(context),
              icon: const Icon(Icons.ios_share_rounded, size: 17),
              label: const Text('Export'),
            ),
            if (records.isNotEmpty)
              TextButton.icon(
                onPressed: () => _confirmClearAll(context),
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Clear'),
              ),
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
                          if (record.avgHeartRateBpm != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppSemanticColors.stopRed(
                                  Theme.of(context).brightness,
                                ).withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '♥ ${record.avgHeartRateBpm}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppSemanticColors.stopRed(
                                    Theme.of(context).brightness,
                                  ),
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
                Builder(
                  builder: (btnCtx) => IconButton(
                    icon: const Icon(Icons.ios_share_rounded, size: 17),
                    tooltip: 'Export walk (.tcx)',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _exportRecords(
                      context,
                      WorkoutExportFormat.tcx,
                      subset: [record],
                      shareOrigin: _originFromContext(btnCtx),
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  tooltip: 'Delete entry',
                  visualDensity: VisualDensity.compact,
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

class _DailyGoalCard extends StatelessWidget {
  const _DailyGoalCard({
    required this.goal,
    required this.onEditGoal,
  });

  final DailyGoalProgress goal;
  final VoidCallback onEditGoal;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pct = (goal.progress * 100).round();

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              height: 48,
              child: CustomPaint(
                painter: _GoalRingPainter(
                  progress: goal.progress,
                  trackColor: cs.onSurface.withValues(alpha: 0.12),
                  activeColor: cs.primary,
                ),
                child: Center(
                  child: goal.metToday
                      ? Icon(Icons.check_rounded, size: 22, color: cs.primary)
                      : Text(
                          '$pct%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: cs.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${goal.todayMinutes} / ${goal.targetMinutes} min today',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (goal.currentStreakDays > 0)
                        Text(
                          '${goal.currentStreakDays}-day streak',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: cs.primary,
                                fontWeight: FontWeight.w700,
                              ),
                        )
                      else
                        Text(
                          goal.metToday
                              ? 'Goal reached!'
                              : '${(goal.targetMinutes - goal.todayMinutes).clamp(0, 999)} min left',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                        ),
                      if (goal.bestStreakDays > 0)
                        Text(
                          '• Best: ${goal.bestStreakDays}d',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: onEditGoal,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Goal'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalRingPainter extends CustomPainter {
  const _GoalRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    if (progress > 0.005) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GoalRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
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
