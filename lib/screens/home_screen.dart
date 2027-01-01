import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../models/treadmill_types.dart';
import '../models/workout_plan.dart';
import '../protocols/kingsmith_protocol.dart';
import '../services/treadmill_ble_controller.dart';
import '../theme/app_theme.dart';
import 'history_view.dart';
import 'settings_sheet.dart';
import 'workout_editor_dialog.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final TreadmillBleController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTab = 0; // 0=Walk, 1=Timers, 2=History
  bool _fineStep = true;

  TreadmillBleController get ble => widget.controller;

  Color _stateColor(BuildContext context, TreadmillRunState state) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    return switch (state) {
      TreadmillRunState.running => cs.primary,
      TreadmillRunState.starting => AppSemanticColors.warningIcon(brightness),
      TreadmillRunState.paused => AppSemanticColors.pauseAmber(brightness),
      TreadmillRunState.stopping => AppSemanticColors.stopRed(brightness),
      TreadmillRunState.error => AppSemanticColors.stopRed(brightness),
      TreadmillRunState.idle => cs.outline,
    };
  }

  void _triggerStart() {
    HapticFeedback.mediumImpact();
    ble.start();
  }

  void _triggerPause() {
    HapticFeedback.mediumImpact();
    ble.pause();
  }

  void _triggerStop() {
    HapticFeedback.heavyImpact();
    ble.stop();
  }

  void _triggerAdjustSpeed(double delta) {
    HapticFeedback.selectionClick();
    ble.adjustSpeed(delta);
  }

  void _triggerPreset(double presetDisplay) {
    HapticFeedback.selectionClick();
    ble.setSpeed(ble.speedUnit.toKmh(presetDisplay));
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(controller: ble),
      ),
    );
  }

  Future<void> _confirmDisconnect(BuildContext context) async {
    final state = ble.telemetry.runState;
    final isActive = state == TreadmillRunState.running ||
        state == TreadmillRunState.starting ||
        state == TreadmillRunState.paused;
    if (!isActive) {
      await ble.disconnect();
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Treadmill is still active'),
        content: const Text(
          'The belt will keep moving if you disconnect without stopping it first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              ble.disconnect();
            },
            child: const Text('Disconnect (Keep Running)'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor:
                  AppSemanticColors.stopRed(Theme.of(context).brightness),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              Navigator.of(dialogContext).pop();
              ble.stopAndDisconnect();
            },
            child: const Text('Stop & Disconnect'),
          ),
        ],
      ),
    );
  }

  Future<void> _showCustomTimerDialog(BuildContext context) async {
    final controller = TextEditingController(text: '25');
    final minutes = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Custom Timer'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Duration (minutes)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final parsed = int.tryParse(controller.text.trim());
              if (parsed != null && parsed > 0) {
                Navigator.of(dialogContext).pop(parsed);
              }
            },
            child: const Text('Set Timer'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (minutes != null && minutes > 0) {
      HapticFeedback.selectionClick();
      await ble.armOrStartQuickTimer(minutes);
      if (mounted) {
        setState(() => _selectedTab = 0);
      }
    }
  }

  Future<void> _openWorkoutEditor({WorkoutPlan? existing}) async {
    final result = await showDialog<WorkoutPlan>(
      context: context,
      builder: (_) => WorkoutEditorDialog(
        initialPlan: existing,
        speedUnit: ble.speedUnit,
        speedRange: ble.speedRange,
        inclineRange: ble.inclineRange,
      ),
    );
    if (result != null) {
      ble.saveCustomWorkout(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ble,
      builder: (context, _) {
        final step = _fineStep ? 0.1 : 0.5;
        final platform = Theme.of(context).platform;
        final isDesktop = platform == TargetPlatform.macOS ||
            platform == TargetPlatform.windows ||
            platform == TargetPlatform.linux;
        final content = LayoutBuilder(
          builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 720;
                return Scaffold(
                  appBar: AppBar(
                    title: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(
                            ble.themePreset.iconAssetPath,
                            width: 28,
                            height: 28,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Flexible(
                          child: Text(
                            'Treadmill Control',
                            style: TextStyle(fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    centerTitle: false,
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.settings_outlined),
                        tooltip: 'Settings',
                        onPressed: _openSettings,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                  bottomNavigationBar: isWide
                      ? null
                      : NavigationBar(
                          selectedIndex: _selectedTab,
                          onDestinationSelected: (i) =>
                              setState(() => _selectedTab = i),
                          destinations: const [
                            NavigationDestination(
                              icon: Icon(Icons.directions_walk_outlined),
                              selectedIcon: Icon(Icons.directions_walk_rounded),
                              label: 'Walk',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.directions_run_outlined),
                              selectedIcon: Icon(Icons.directions_run_rounded),
                              label: 'Workouts',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.history_outlined),
                              selectedIcon: Icon(Icons.history_rounded),
                              label: 'History',
                            ),
                          ],
                        ),
                  body: SafeArea(
                    child: Row(
                      children: [
                        if (isWide)
                          NavigationRail(
                            selectedIndex: _selectedTab,
                            onDestinationSelected: (i) =>
                                setState(() => _selectedTab = i),
                            labelType: NavigationRailLabelType.all,
                            destinations: const [
                              NavigationRailDestination(
                                icon: Icon(Icons.directions_walk_outlined),
                                selectedIcon:
                                    Icon(Icons.directions_walk_rounded),
                                label: Text('Walk'),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.directions_run_outlined),
                                selectedIcon: Icon(Icons.directions_run_rounded),
                                label: Text('Workouts'),
                              ),
                              NavigationRailDestination(
                                icon: Icon(Icons.history_outlined),
                                selectedIcon: Icon(Icons.history_rounded),
                                label: Text('History'),
                              ),
                            ],
                          ),
                        if (isWide) const VerticalDivider(width: 1),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(16),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: isWide ? 980 : 540,
                                ),
                                child: switch (_selectedTab) {
                                  0 => _buildWalkTab(context, isWide: isWide),
                                  1 => _buildTimersTab(context),
                                  _ => HistoryView(controller: ble),
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
        if (!isDesktop) return content;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (ble.isConnected) _triggerStop();
            },
            const SingleActivator(LogicalKeyboardKey.space): () {
              if (_selectedTab != 0) return;
              if (!ble.isConnected ||
                  ble.activeProtocol == TreadmillProtocol.unknown) {
                return;
              }
              if (ble.telemetry.runState == TreadmillRunState.running) {
                _triggerPause();
              } else if (ble.telemetry.runState != TreadmillRunState.starting) {
                _triggerStart();
              }
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              if (_selectedTab != 0) return;
              if (ble.isConnected) _triggerAdjustSpeed(step);
            },
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              if (_selectedTab != 0) return;
              if (ble.isConnected) _triggerAdjustSpeed(-step);
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): () {
              if (_selectedTab != 0) return;
              if (ble.isConnected && ble.inclineRange.isSupported) {
                HapticFeedback.selectionClick();
                ble.adjustIncline(ble.inclineRange.incrementPercent);
              }
            },
            const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): () {
              if (_selectedTab != 0) return;
              if (ble.isConnected && ble.inclineRange.isSupported) {
                HapticFeedback.selectionClick();
                ble.adjustIncline(-ble.inclineRange.incrementPercent);
              }
            },
            const SingleActivator(LogicalKeyboardKey.bracketRight): () {
              if (_selectedTab != 0) return;
              if (ble.isConnected && ble.inclineRange.isSupported) {
                HapticFeedback.selectionClick();
                ble.adjustIncline(ble.inclineRange.incrementPercent);
              }
            },
            const SingleActivator(LogicalKeyboardKey.bracketLeft): () {
              if (_selectedTab != 0) return;
              if (ble.isConnected && ble.inclineRange.isSupported) {
                HapticFeedback.selectionClick();
                ble.adjustIncline(-ble.inclineRange.incrementPercent);
              }
            },
          },
          child: Focus(
            autofocus: true,
            child: content,
          ),
        );
      },
    );
  }

  // MARK: - Tab 0: Walk

  Widget _buildWalkTab(BuildContext context, {required bool isWide}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildConnectionBar(context),
        if (ble.adapterState == BluetoothAdapterState.off ||
            ble.adapterState == BluetoothAdapterState.unauthorized) ...[
          const SizedBox(height: 12),
          _buildBluetoothWarning(context),
        ],
        if (ble.isReconnecting) ...[
          const SizedBox(height: 12),
          _buildReconnectingBanner(context),
        ],
        if (ble.workoutRunner.hasActivePlan ||
            ble.workoutRunner.hasCompleted) ...[
          const SizedBox(height: 12),
          _buildActiveWorkoutBanner(context),
        ],
        if (ble.lastError != null &&
            ble.lastError!.isNotEmpty &&
            !ble.isReconnecting) ...[
          const SizedBox(height: 12),
          _buildErrorBanner(context, ble.lastError!),
        ],
        const SizedBox(height: 14),
        if (!ble.isConnected && !ble.isReconnecting)
          _buildScannerCard(context)
        else if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  children: [
                    _buildSpeedReadoutCard(context, compact: false),
                    const SizedBox(height: 12),
                    _buildPrimaryButtons(context),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 5,
                child: Column(
                  children: [
                    _buildGlanceableStatsGrid(context),
                    if (ble.activeProtocol == TreadmillProtocol.kingSmith &&
                        ble.isConnected) ...[
                      const SizedBox(height: 12),
                      _buildKingSmithModeCard(context),
                    ],
                    const SizedBox(height: 12),
                    _buildSpeedControlsCard(context),
                    if (ble.inclineRange.isSupported) ...[
                      const SizedBox(height: 12),
                      _buildInclineControlsCard(context),
                    ],
                  ],
                ),
              ),
            ],
          )
        else
          Column(
            children: [
              _buildSpeedReadoutCard(context, compact: true),
              const SizedBox(height: 12),
              _buildPrimaryButtons(context),
              const SizedBox(height: 12),
              _buildGlanceableStatsGrid(context),
              if (ble.activeProtocol == TreadmillProtocol.kingSmith &&
                  ble.isConnected) ...[
                const SizedBox(height: 12),
                _buildKingSmithModeCard(context),
              ],
              const SizedBox(height: 12),
              _buildSpeedControlsCard(context),
              if (ble.inclineRange.isSupported) ...[
                const SizedBox(height: 12),
                _buildInclineControlsCard(context),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildConnectionBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final statusColor = ble.isConnected
        ? cs.primary
        : (ble.isConnecting || ble.isReconnecting
            ? AppSemanticColors.warningIcon(brightness)
            : cs.outline);

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: statusColor,
                shape: BoxShape.circle,
                boxShadow: ble.isConnected
                    ? [
                        BoxShadow(
                          color: statusColor.withValues(alpha: 0.55),
                          blurRadius: 8,
                        ),
                      ]
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                ble.isConnected
                    ? (ble.connectedDisplayName ?? 'Treadmill')
                    : (ble.isConnecting
                        ? 'Connecting to ${ble.connectedDisplayName ?? '...'}'
                        : (ble.isReconnecting
                            ? 'Reconnecting...'
                            : 'Bluetooth: ${ble.adapterStateLabel}')),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (ble.isConnected && ble.activeDeviceId != null)
              IconButton(
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Rename device',
                visualDensity: VisualDensity.compact,
                onPressed: () => showRenameDeviceDialog(
                  context,
                  controller: ble,
                  deviceId: ble.activeDeviceId!,
                  defaultName: ble.connectedDeviceName ?? 'Treadmill',
                ),
              ),
            if (ble.isConnecting) ...[
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: ble.disconnect,
                child: const Text('Cancel'),
              ),
            ] else if (ble.isConnected)
              OutlinedButton(
                onPressed: () => _confirmDisconnect(context),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Disconnect'),
              )
            else if (ble.isReconnecting)
              OutlinedButton(
                onPressed: ble.cancelReconnect,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Cancel'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBluetoothWarning(BuildContext context) {
    final isUnauthorized = ble.adapterState == BluetoothAdapterState.unauthorized;
    return Card(
      color: Colors.orange.withValues(alpha: 0.14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.orangeAccent),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                isUnauthorized
                    ? 'Bluetooth permission is denied. Enable Bluetooth access for Treadmill Control in Settings.'
                    : 'Bluetooth is turned off. Turn on Bluetooth to scan for your treadmill.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReconnectingBanner(BuildContext context) {
    final name = ble.reconnectingDeviceName ?? 'treadmill';
    return Card(
      color: Colors.amber.withValues(alpha: 0.16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Reconnecting to $name (${ble.reconnectAttempt}/${ble.maxReconnectAttempts})...',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: ble.cancelReconnect,
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context, String message) {
    return Card(
      color: Colors.red.withValues(alpha: 0.14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              onPressed: () => setState(() => ble.lastError = null),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveWorkoutBanner(BuildContext context) {
    final runner = ble.workoutRunner;
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final warningText = AppSemanticColors.warningBanner(brightness);
    final warningIconColor = AppSemanticColors.warningIcon(brightness);

    if (runner.hasCompleted) {
      return Card(
        color: cs.primary.withValues(alpha: 0.16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Workout Complete — ${runner.completedPlanName ?? 'Timer'}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: ble.dismissWorkoutCompleted,
              ),
            ],
          ),
        ),
      );
    }

    final plan = runner.activePlan;
    if (plan == null) return const SizedBox.shrink();
    final currentSeg = runner.currentSegment;
    final nextSeg = runner.nextSegment;
    final isUpcomingSoon =
        nextSeg != null && runner.segmentRemainingSeconds <= 5;
    final isBeltRunning = ble.telemetry.runState == TreadmillRunState.running;

    return Card(
      color: isUpcomingSoon
          ? Colors.amber.withValues(alpha: 0.16)
          : cs.primaryContainer.withValues(alpha: 0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.timer_rounded,
                  size: 18,
                  color: isUpcomingSoon ? warningIconColor : cs.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    plan.name,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '${WorkoutRunner.formatDuration(runner.totalRemainingSeconds)} left',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: cs.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (plan.isSingleTimer)
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: runner.progress,
                  minHeight: 7,
                  backgroundColor: cs.onSurface.withValues(alpha: 0.12),
                ),
              )
            else
              _SegmentedWorkoutProgressBar(
                plan: plan,
                currentSegmentIndex: runner.currentSegmentIndex,
                segmentRemainingSeconds: runner.segmentRemainingSeconds,
              ),
            if (!plan.isSingleTimer && currentSeg != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        '${runner.currentSegmentIndex + 1}/${plan.segments.length}',
                        currentSeg.label,
                        '${ble.speedUnit.toDisplay(currentSeg.speedKmh).toStringAsFixed(1)} ${ble.speedUnit.label}',
                        if (ble.inclineRange.isSupported &&
                            currentSeg.inclinePercent != null)
                          '${currentSeg.inclinePercent!.toStringAsFixed(currentSeg.inclinePercent!.truncateToDouble() == currentSeg.inclinePercent! ? 0 : 1)}%',
                      ].join(' • '),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    WorkoutRunner.formatDuration(runner.segmentRemainingSeconds),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ),
            ],
            if (nextSeg != null || !isBeltRunning) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      !isBeltRunning
                          ? 'Press Start to begin countdown'
                          : (isUpcomingSoon
                              ? 'Switching in ${runner.segmentRemainingSeconds}s → ${nextSeg.label} (${ble.speedUnit.toDisplay(nextSeg.speedKmh).toStringAsFixed(1)} ${ble.speedUnit.label})'
                              : 'Up next: ${nextSeg!.label} (${ble.speedUnit.toDisplay(nextSeg.speedKmh).toStringAsFixed(1)} ${ble.speedUnit.label})'),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: isUpcomingSoon && isBeltRunning
                                ? warningText
                                : cs.onSurfaceVariant,
                            fontWeight: isUpcomingSoon && isBeltRunning
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (nextSeg != null)
                    TextButton.icon(
                      onPressed: ble.skipWorkoutSegment,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      icon: const Icon(Icons.skip_next_rounded, size: 16),
                      label: const Text('Skip'),
                    ),
                  TextButton.icon(
                    onPressed: ble.cancelWorkout,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 16),
                    label: const Text('Cancel'),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: ble.cancelWorkout,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Cancel'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _signalBars(int rssi, Color activeColor, Color inactiveColor) {
    final strength = rssi >= -60
        ? 4
        : rssi >= -72
            ? 3
            : rssi >= -85
                ? 2
                : 1;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(4, (i) {
        final height = 4.0 + (i * 3.0);
        return Container(
          width: 3,
          height: height,
          margin: const EdgeInsets.only(right: 1.5),
          decoration: BoxDecoration(
            color: i < strength ? activeColor : inactiveColor,
            borderRadius: BorderRadius.circular(1.5),
          ),
        );
      }),
    );
  }

  Widget _buildScannerCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final devices = ble.filteredDevices;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Nearby Treadmills',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                if (ble.isScanning) ...[
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: ble.stopScan,
                    child: const Text('Stop'),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: ble.adapterState == BluetoothAdapterState.on
                        ? ble.startScan
                        : null,
                    icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
                    label: const Text('Scan'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show all BLE devices'),
              value: ble.showAllDevices,
              onChanged: ble.setShowAllDevices,
              dense: true,
            ),
            const SizedBox(height: 8),
            if (devices.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 8),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: cs.primary.withValues(alpha: 0.25),
                            blurRadius: 28,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image.asset(
                          ble.themePreset.iconAssetPath,
                          width: 78,
                          height: 78,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      ble.isScanning
                          ? 'Scanning for treadmills…'
                          : 'Ready to Walk',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      ble.isScanning
                          ? 'Keep your treadmill powered on and nearby.'
                          : 'Control your FitShow, FTMS, KingSmith, Serial, Sole, or Domyos treadmill locally with zero accounts or tracking.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
                    if (ble.savedDisplayName != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Last paired: ${ble.savedDisplayName}',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: ble.adapterState == BluetoothAdapterState.on
                          ? ble.startScan
                          : null,
                      icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
                      label: const Text('Scan for Treadmill'),
                    ),
                    if (!ble.showAllDevices && ble.discoveredDevices.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        '${ble.discoveredDevices.length} other BLE device(s) hidden.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ],
                ),
              )
            else
              ...devices.map(
                (device) {
                  final displayName =
                      ble.displayNameForDevice(device.id, device.name);
                  final isRenamed = displayName != device.name;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: ListTile(
                        onLongPress: () => showRenameDeviceDialog(
                          context,
                          controller: ble,
                          deviceId: device.id,
                          defaultName: device.name,
                        ),
                        leading: Icon(
                          device.isLikelyTreadmill
                              ? Icons.directions_walk_rounded
                              : Icons.bluetooth_rounded,
                          color: device.isLikelyTreadmill
                              ? cs.primary
                              : cs.onSurfaceVariant,
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                displayName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (device.isLikelyTreadmill) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: cs.primaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  'Likely',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: cs.onPrimaryContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        subtitle: Row(
                          children: [
                            _signalBars(
                              device.rssi,
                              cs.primary,
                              cs.outline.withValues(alpha: 0.3),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                [
                                  if (isRenamed) device.name,
                                  '${device.rssi} dBm',
                                  if (device.advertisedServices.isNotEmpty)
                                    device.advertisedServices.join(', '),
                                ].join(' • '),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ],
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: () => ble.connect(device),
                          child: const Text('Connect'),
                        ),
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Connect here — don\'t pair the treadmill\'s Bluetooth speaker in system Bluetooth settings. If the belt ever ignores commands, power-cycle the treadmill.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpeedReadoutCard(BuildContext context, {required bool compact}) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final displaySpeed = ble.speedUnit.toDisplay(ble.telemetry.speedKmh);
    final displayTarget = ble.speedUnit.toDisplay(ble.targetSpeedKmh);
    final maxDisplay = ble.speedUnit.toDisplay(ble.speedRange.maxKmh);
    final maxKmh = ble.speedRange.maxKmh > 0 ? ble.speedRange.maxKmh : 6.0;
    final progress = (ble.telemetry.speedKmh / maxKmh).clamp(0.0, 1.0);
    final targetProgress = (ble.targetSpeedKmh / maxKmh).clamp(0.0, 1.0);
    final showTargetDot = (ble.targetSpeedKmh - ble.telemetry.speedKmh).abs() >= 0.08;
    final gaugeColor = _stateColor(context, ble.telemetry.runState);
    final isRunning = ble.telemetry.runState == TreadmillRunState.running;

    return Card(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, compact ? 12 : 18, 20, compact ? 14 : 20),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  'CURRENT SPEED',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.2,
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                SegmentedButton<SpeedUnit>(
                  segments: SpeedUnit.values
                      .map((u) => ButtonSegment(value: u, label: Text(u.label)))
                      .toList(),
                  selected: {ble.speedUnit},
                  onSelectionChanged: (s) => ble.setSpeedUnit(s.first),
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
            SizedBox(height: compact ? 8 : 14),
            Semantics(
              label:
                  'Current speed ${displaySpeed.toStringAsFixed(1)} ${ble.speedUnit.label}, target ${displayTarget.toStringAsFixed(1)} ${ble.speedUnit.label}',
              child: SizedBox(
                width: compact ? 220 : 254,
                height: compact ? 182 : 216,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: progress),
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  builder: (context, animatedProgress, _) {
                    return CustomPaint(
                      painter: _SpeedGaugePainter(
                        progress: animatedProgress,
                        targetProgress: showTargetDot ? targetProgress : null,
                        trackColor: cs.onSurface.withValues(alpha: 0.10),
                        tickColor: cs.onSurface.withValues(alpha: 0.20),
                        activeColor: gaugeColor,
                        targetDotColor: cs.primary,
                        glowActive: isRunning,
                      ),
                      child: Stack(
                        children: [
                          Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(height: 14),
                                Text(
                                  displaySpeed.toStringAsFixed(1),
                                  style: TextStyle(
                                    fontSize: compact ? 52 : 60,
                                    fontWeight: FontWeight.w800,
                                    height: 1.0,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  ble.speedUnit.label,
                                  style: (compact
                                          ? Theme.of(context).textTheme.titleSmall
                                          : Theme.of(context).textTheme.titleMedium)
                                      ?.copyWith(
                                        color: cs.onSurfaceVariant,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          Positioned(
                            left: 22,
                            bottom: 6,
                            child: Text(
                              '0.0',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                          Positioned(
                            right: 22,
                            bottom: 6,
                            child: Text(
                              maxDisplay.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              ble.inclineRange.isSupported
                  ? '${isRunning ? 'Target' : 'Start speed'}: ${displayTarget.toStringAsFixed(1)} ${ble.speedUnit.label} • Incline: ${ble.telemetry.inclinePercent.toStringAsFixed(ble.inclineRange.incrementPercent < 1 ? 1 : 0)}%'
                  : '${isRunning ? 'Target' : 'Start speed'}: ${displayTarget.toStringAsFixed(1)} ${ble.speedUnit.label}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
            if (ble.isSoftPaused) ...[
              const SizedBox(height: 4),
              Text(
                'Session paused — Resume continues time & restores speed',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppSemanticColors.warningBanner(brightness),
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryButtons(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final disconnected =
        !ble.isConnected || ble.activeProtocol == TreadmillProtocol.unknown;
    final state = ble.telemetry.runState;
    final isRunning = state == TreadmillRunState.running;
    final isStarting = state == TreadmillRunState.starting;
    final isPaused = state == TreadmillRunState.paused;
    final isStopping = state == TreadmillRunState.stopping;

    final canStart = !disconnected && !isRunning && !isStarting && !isStopping;
    final canPause = !disconnected && isRunning;
    final canStop = !disconnected;

    final startLabel = isStarting
        ? 'Starting…'
        : (isRunning ? 'Running' : (isPaused ? 'Resume' : 'Start'));
    final pauseLabel = isPaused ? 'Paused' : 'Pause';
    final stopLabel = isStopping ? 'Stopping…' : 'Stop';

    final buttonTextStyle = Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
        );

    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: canStart ? _triggerStart : null,
            icon: isStarting
                ? SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cs.onSurfaceVariant,
                    ),
                  )
                : Icon(
                    isRunning
                        ? Icons.check_circle_outline_rounded
                        : Icons.play_arrow_rounded,
                  ),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(startLabel),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: cs.primary,
              foregroundColor: cs.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: buttonTextStyle,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: canPause ? _triggerPause : null,
            icon: const Icon(Icons.pause_rounded),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(pauseLabel),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: AppSemanticColors.pauseAmber(brightness),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: buttonTextStyle,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: canStop ? _triggerStop : null,
            icon: isStopping
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.stop_rounded),
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(stopLabel),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: AppSemanticColors.stopRed(brightness),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: buttonTextStyle,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGlanceableStatsGrid(BuildContext context) {
    final unit = ble.speedUnit;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _bigStatTile(
                context,
                icon: Icons.schedule_rounded,
                label: 'TIME',
                value: ble.telemetry.formattedElapsedTime,
                fontSize: 30,
                highlight: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _bigStatTile(
                context,
                icon: Icons.straighten_rounded,
                label: 'DISTANCE (${unit.distanceLabel})',
                value: unit.formatDistance(ble.telemetry.distanceMeters),
                fontSize: 30,
                highlight: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Icon(
                  Icons.speed_rounded,
                  size: 18,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  'PACE (${unit.paceUnitLabel})',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        letterSpacing: 0.7,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const Spacer(),
                Text(
                  unit.formatPace(ble.telemetry.speedKmh),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildKingSmithModeCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.directions_walk_rounded, size: 17, color: cs.primary),
            const SizedBox(width: 8),
            Text(
              'WalkingPad Mode',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const Spacer(),
            SegmentedButton<KingSmithMode>(
              segments: const [
                ButtonSegment(value: KingSmithMode.manual, label: Text('Manual')),
                ButtonSegment(value: KingSmithMode.auto, label: Text('Auto')),
              ],
              selected: {ble.kingSmithMode},
              onSelectionChanged: (s) => ble.setKingSmithMode(s.first),
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bigStatTile(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required double fontSize,
    required bool highlight,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: highlight ? cs.primaryContainer.withValues(alpha: 0.24) : null,
      shape: highlight
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: cs.primary.withValues(alpha: 0.24)),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: highlight ? cs.primary : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: highlight ? cs.primary : cs.onSurfaceVariant,
                          fontSize: 10.5,
                          letterSpacing: 0.6,
                          fontWeight: FontWeight.w700,
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpeedControlsCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final step = _fineStep ? 0.1 : 0.5;
    final minDisplay = ble.speedUnit.toDisplay(ble.speedRange.minKmh);
    final rawMaxDisplay = ble.speedUnit.toDisplay(ble.speedRange.maxKmh);
    final maxDisplay = rawMaxDisplay > minDisplay + 0.2
        ? rawMaxDisplay
        : minDisplay + 1.0;
    final currentDisplay =
        ble.speedUnit.toDisplay(ble.targetSpeedKmh).clamp(minDisplay, maxDisplay);

    final filteredPresets = ble.speedUnit.presets
        .where((p) => p >= minDisplay - 0.05 && p <= maxDisplay + 0.05)
        .toList();
    final presets = filteredPresets.isNotEmpty
        ? filteredPresets
        : ble.speedUnit.presets;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Speed Control',
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: cs.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Target ${currentDisplay.toStringAsFixed(1)} ${ble.speedUnit.label}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('0.1')),
                    ButtonSegment(value: false, label: Text('0.5')),
                  ],
                  selected: {_fineStep},
                  onSelectionChanged: (s) => setState(() => _fineStep = s.first),
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _HoldRepeatButton(
                  enabled: ble.isConnected,
                  semanticLabel: 'Decrease speed',
                  icon: Icons.remove_rounded,
                  onStep: () => _triggerAdjustSpeed(-step),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    children: [
                      Slider(
                        value: currentDisplay,
                        min: minDisplay,
                        max: maxDisplay,
                        onChanged: ble.isConnected
                            ? (v) {
                                final rounded = (v * 10.0).round() / 10.0;
                                ble.setSpeed(
                                  ble.speedUnit.toKmh(rounded),
                                  sendToDevice: false,
                                );
                              }
                            : null,
                        onChangeEnd: ble.isConnected
                            ? (v) {
                                HapticFeedback.selectionClick();
                                final rounded = (v * 10.0).round() / 10.0;
                                ble.setSpeed(ble.speedUnit.toKmh(rounded));
                              }
                            : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${minDisplay.toStringAsFixed(1)} ${ble.speedUnit.label}',
                              style: TextStyle(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            Text(
                              '${maxDisplay.toStringAsFixed(1)} ${ble.speedUnit.label}',
                              style: TextStyle(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _HoldRepeatButton(
                  enabled: ble.isConnected,
                  semanticLabel: 'Increase speed',
                  icon: Icons.add_rounded,
                  onStep: () => _triggerAdjustSpeed(step),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceEvenly,
              children: presets.map((preset) {
                final selected =
                    (ble.speedUnit.toDisplay(ble.targetSpeedKmh) - preset).abs() <
                        0.08;
                return ChoiceChip(
                  label: Text(
                    preset.toStringAsFixed(1),
                    style: const TextStyle(
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  selected: selected,
                  onSelected: ble.isConnected ? (_) => _triggerPreset(preset) : null,
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInclineControlsCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final range = ble.inclineRange;
    final step = range.incrementPercent;
    final decimals = step < 1.0 ? 1 : 0;
    final current = ble.targetInclinePercent.clamp(range.minPercent, range.maxPercent);
    final live = ble.telemetry.inclinePercent;
    final isRamping = ble.telemetry.runState == TreadmillRunState.running &&
        (live - current).abs() >= 0.05;
    final presets = range.presets;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.terrain_rounded, size: 17, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  'Incline Control',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    isRamping
                        ? '${live.toStringAsFixed(decimals)}% → ${current.toStringAsFixed(decimals)}%'
                        : 'Target ${current.toStringAsFixed(decimals)}%',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  '±${step.toStringAsFixed(decimals)}%',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Semantics(
                  button: true,
                  label: 'Decrease incline',
                  child: FilledButton.tonal(
                    onPressed: ble.isConnected
                        ? () {
                            HapticFeedback.selectionClick();
                            ble.adjustIncline(-step);
                          }
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(52, 48),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Icon(Icons.remove_rounded, size: 24),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    children: [
                      Slider(
                        value: current,
                        min: range.minPercent,
                        max: range.maxPercent,
                        divisions: ((range.maxPercent - range.minPercent) / step)
                            .round()
                            .clamp(1, 200),
                        onChanged: ble.isConnected
                            ? (v) => ble.setIncline(v, sendToDevice: false)
                            : null,
                        onChangeEnd: ble.isConnected
                            ? (v) {
                                HapticFeedback.selectionClick();
                                ble.setIncline(v);
                              }
                            : null,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${range.minPercent.toStringAsFixed(decimals)}%',
                              style: TextStyle(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            Text(
                              '${range.maxPercent.toStringAsFixed(decimals)}%',
                              style: TextStyle(
                                fontSize: 10,
                                color: cs.onSurfaceVariant,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Semantics(
                  button: true,
                  label: 'Increase incline',
                  child: FilledButton.tonal(
                    onPressed: ble.isConnected
                        ? () {
                            HapticFeedback.selectionClick();
                            ble.adjustIncline(step);
                          }
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(52, 48),
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Icon(Icons.add_rounded, size: 24),
                  ),
                ),
              ],
            ),
            if (presets.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceEvenly,
                children: presets.map((preset) {
                  final selected = (current - preset).abs() < 0.08;
                  final label = preset == preset.roundToDouble()
                      ? '${preset.round()}%'
                      : '${preset.toStringAsFixed(1)}%';
                  return ChoiceChip(
                    label: Text(
                      label,
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    selected: selected,
                    onSelected: ble.isConnected
                        ? (_) {
                            HapticFeedback.selectionClick();
                            ble.setIncline(preset);
                          }
                        : null,
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // MARK: - Tab 1: Timers & Interval Workouts

  Widget _buildTimersTab(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeId = ble.workoutRunner.activePlan?.id;
    const quickMinutes = [10, 15, 20, 30, 45, 60];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ble.workoutRunner.hasActivePlan ||
            ble.workoutRunner.hasCompleted) ...[
          _buildActiveWorkoutBanner(context),
          const SizedBox(height: 14),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.hourglass_bottom_rounded,
                        size: 18, color: cs.primary),
                    const SizedBox(width: 8),
                    Text(
                      'Quick Countdown Timer',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Counts down while running and stops the belt automatically when time is up.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ...quickMinutes.map((m) {
                      final selected = activeId == 'quick_${m}m';
                      return ChoiceChip(
                        label: Text(
                          '${m}m',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        selected: selected,
                        onSelected: (_) async {
                          HapticFeedback.selectionClick();
                          await ble.armOrStartQuickTimer(m);
                          if (mounted) {
                            setState(() => _selectedTab = 0);
                          }
                        },
                      );
                    }),
                    ActionChip(
                      avatar: const Icon(Icons.edit_outlined, size: 15),
                      label: const Text('Custom…'),
                      onPressed: () => _showCustomTimerDialog(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Text(
              'Interval Workouts',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: () => _openWorkoutEditor(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New Plan'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...ble.allWorkouts.map((plan) {
          final isActive = activeId == plan.id;
          final speeds =
              plan.segments.map((s) => ble.speedUnit.toDisplay(s.speedKmh));
          final minS = speeds.reduce(math.min).toStringAsFixed(1);
          final maxS = speeds.reduce(math.max).toStringAsFixed(1);
          final meta = plan.isSingleTimer
              ? '${plan.formattedTotalDuration} • $minS ${ble.speedUnit.label}'
              : '${plan.formattedTotalDuration} • ${plan.segments.length} intervals • $minS–$maxS ${ble.speedUnit.label}';

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            color: isActive ? cs.primaryContainer.withValues(alpha: 0.35) : null,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              plan.name,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              meta,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: cs.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                            ),
                          ],
                        ),
                      ),
                      if (!plan.isBuiltIn) ...[
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          tooltip: 'Edit',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _openWorkoutEditor(existing: plan),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          tooltip: 'Delete',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            final idx = ble.customWorkouts
                                .indexWhere((w) => w.id == plan.id);
                            final removed = ble.deleteCustomWorkout(plan.id);
                            if (removed == null || !mounted) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text('Deleted "${removed.name}"'),
                                  duration: const Duration(seconds: 4),
                                  action: SnackBarAction(
                                    label: 'Undo',
                                    onPressed: () => ble.restoreCustomWorkout(
                                      removed,
                                      index: idx >= 0 ? idx : null,
                                    ),
                                  ),
                                ),
                              );
                          },
                        ),
                      ],
                      FilledButton(
                        onPressed: () async {
                          HapticFeedback.selectionClick();
                          await ble.armOrStartWorkout(plan);
                          if (mounted) {
                            setState(() => _selectedTab = 0);
                          }
                        },
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        child: Text(isActive ? 'Active' : 'Use'),
                      ),
                    ],
                  ),
                  if (!plan.isSingleTimer) ...[
                    const SizedBox(height: 10),
                    _IntervalProfileBar(segments: plan.segments),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: plan.segments.map((seg) {
                        final mins = seg.durationSeconds ~/ 60;
                        final secs = seg.durationSeconds % 60;
                        final dur = secs == 0 ? '${mins}m' : '${mins}m${secs}s';
                        final spd = ble.speedUnit
                            .toDisplay(seg.speedKmh)
                            .toStringAsFixed(1);
                        final inc = seg.inclinePercent;
                        final incLabel = (inc != null && inc != 0)
                            ? ' • ${inc == inc.roundToDouble() ? inc.round() : inc.toStringAsFixed(1)}%'
                            : '';
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest
                                .withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${seg.label} $dur @ $spd$incLabel',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _SegmentedWorkoutProgressBar extends StatelessWidget {
  const _SegmentedWorkoutProgressBar({
    required this.plan,
    required this.currentSegmentIndex,
    required this.segmentRemainingSeconds,
  });

  final WorkoutPlan plan;
  final int currentSegmentIndex;
  final int segmentRemainingSeconds;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final trackColor = cs.onSurface.withValues(alpha: 0.12);

    return Row(
      children: List.generate(plan.segments.length, (i) {
        final seg = plan.segments[i];
        final fillFraction = i < currentSegmentIndex
            ? 1.0
            : (i == currentSegmentIndex
                ? ((seg.durationSeconds - segmentRemainingSeconds) /
                        seg.durationSeconds)
                    .clamp(0.0, 1.0)
                : 0.0);
        return Expanded(
          flex: seg.durationSeconds.clamp(1, 36000),
          child: Container(
            height: 7,
            margin: EdgeInsets.only(right: i < plan.segments.length - 1 ? 3 : 0),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(4),
            ),
            clipBehavior: Clip.antiAlias,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fillFraction,
              child: Container(
                decoration: BoxDecoration(
                  color: i < currentSegmentIndex
                      ? cs.primary.withValues(alpha: 0.72)
                      : cs.primary,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}

class _IntervalProfileBar extends StatelessWidget {
  const _IntervalProfileBar({required this.segments});

  final List<WorkoutSegment> segments;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxSpeed = segments.fold<double>(
      1.0,
      (m, s) => s.speedKmh > m ? s.speedKmh : m,
    );

    return SizedBox(
      height: 36,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(segments.length, (i) {
          final seg = segments[i];
          final intensity = (seg.speedKmh / maxSpeed).clamp(0.22, 1.0);
          return Expanded(
            flex: seg.durationSeconds.clamp(1, 36000),
            child: Container(
              height: 36 * intensity,
              margin: EdgeInsets.only(right: i < segments.length - 1 ? 3 : 0),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.35 + (intensity * 0.55)),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(5),
                  bottom: Radius.circular(2),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  const _SpeedGaugePainter({
    required this.progress,
    required this.trackColor,
    required this.tickColor,
    required this.activeColor,
    required this.targetDotColor,
    this.targetProgress,
    this.glowActive = false,
  });

  final double progress;
  final double? targetProgress;
  final Color trackColor;
  final Color tickColor;
  final Color activeColor;
  final Color targetDotColor;
  final bool glowActive;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 11.0;
    final center = Offset(size.width / 2, size.height / 2 + 8);
    final radius = math.min(size.width, size.height) / 2 - strokeWidth - 6;
    const startAngle = 150.0 * math.pi / 180.0;
    const sweepTotal = 240.0 * math.pi / 180.0;

    // Subtle tick marks along the outer edge of the arc
    const tickCount = 13;
    final tickPaint = Paint()
      ..color = tickColor
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < tickCount; i++) {
      final t = i / (tickCount - 1);
      final angle = startAngle + sweepTotal * t;
      final isMajor = i % 3 == 0;
      final inner = radius + strokeWidth / 2 + 3;
      final outer = inner + (isMajor ? 6 : 3.5);
      canvas.drawLine(
        Offset(center.dx + math.cos(angle) * inner,
            center.dy + math.sin(angle) * inner),
        Offset(center.dx + math.cos(angle) * outer,
            center.dy + math.sin(angle) * outer),
        tickPaint,
      );
    }

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(rect, startAngle, sweepTotal, false, trackPaint);

    final clampedProgress = progress.clamp(0.0, 1.0);
    if (clampedProgress > 0.005) {
      if (glowActive) {
        final glowPaint = Paint()
          ..color = activeColor.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 4
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
        canvas.drawArc(
          rect,
          startAngle,
          sweepTotal * clampedProgress,
          false,
          glowPaint,
        );
      }

      final activePaint = Paint()
        ..shader = SweepGradient(
          startAngle: startAngle,
          endAngle: startAngle + sweepTotal,
          colors: [
            activeColor.withValues(alpha: 0.6),
            activeColor,
          ],
          transform: const GradientRotation(0),
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * clampedProgress,
        false,
        activePaint,
      );
    }

    // Target speed marker dot
    if (targetProgress != null) {
      final dotAngle = startAngle + sweepTotal * targetProgress!.clamp(0.0, 1.0);
      final dotCenter = Offset(
        center.dx + math.cos(dotAngle) * radius,
        center.dy + math.sin(dotAngle) * radius,
      );
      canvas.drawCircle(
        dotCenter,
        5.5,
        Paint()..color = targetDotColor,
      );
      canvas.drawCircle(
        dotCenter,
        2.5,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.targetProgress != targetProgress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.tickColor != tickColor ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.targetDotColor != targetDotColor ||
        oldDelegate.glowActive != glowActive;
  }
}

class _HoldRepeatButton extends StatefulWidget {
  const _HoldRepeatButton({
    required this.enabled,
    required this.semanticLabel,
    required this.icon,
    required this.onStep,
  });

  final bool enabled;
  final String semanticLabel;
  final IconData icon;
  final VoidCallback onStep;

  @override
  State<_HoldRepeatButton> createState() => _HoldRepeatButtonState();
}

class _HoldRepeatButtonState extends State<_HoldRepeatButton> {
  Timer? _repeatTimer;

  void _startRepeating() {
    if (!widget.enabled) return;
    _repeatTimer?.cancel();
    _repeatTimer = Timer.periodic(const Duration(milliseconds: 180), (_) {
      if (!mounted || !widget.enabled) {
        _stopRepeating();
        return;
      }
      widget.onStep();
    });
  }

  void _stopRepeating() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
  }

  @override
  void didUpdateWidget(covariant _HoldRepeatButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      _stopRepeating();
    }
  }

  @override
  void dispose() {
    _stopRepeating();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        onLongPressStart: widget.enabled ? (_) => _startRepeating() : null,
        onLongPressEnd: (_) => _stopRepeating(),
        onLongPressCancel: _stopRepeating,
        child: FilledButton.tonal(
          onPressed: widget.enabled ? widget.onStep : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size(52, 48),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Icon(widget.icon, size: 24),
        ),
      ),
    );
  }
}
