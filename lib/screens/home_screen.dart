import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';

import '../models/treadmill_types.dart';
import '../models/workout_plan.dart';
import '../services/treadmill_ble_controller.dart';
import 'workout_editor_dialog.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.controller});

  final TreadmillBleController controller;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _fineStep = true;
  bool _inspectorExpanded = false;

  TreadmillBleController get ble => widget.controller;

  IconData get _themeIcon => switch (ble.themeMode) {
        ThemeMode.system => Icons.brightness_auto_rounded,
        ThemeMode.dark => Icons.dark_mode_rounded,
        ThemeMode.light => Icons.light_mode_rounded,
      };

  String get _themeTooltip => switch (ble.themeMode) {
        ThemeMode.system => 'Theme: System (tap to switch)',
        ThemeMode.dark => 'Theme: Dark (tap to switch)',
        ThemeMode.light => 'Theme: Light (tap to switch)',
      };

  Color _stateColor(BuildContext context, TreadmillRunState state) {
    final cs = Theme.of(context).colorScheme;
    return switch (state) {
      TreadmillRunState.running => const Color(0xFF2CC58B),
      TreadmillRunState.starting => Colors.amber.shade400,
      TreadmillRunState.paused => Colors.orange.shade400,
      TreadmillRunState.stopping => Colors.redAccent.shade200,
      TreadmillRunState.error => Colors.redAccent,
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
              backgroundColor: Colors.red.shade700,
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

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ble,
      builder: (context, _) {
        final step = _fineStep ? 0.1 : 0.5;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (ble.isConnected) _triggerStop();
            },
            const SingleActivator(LogicalKeyboardKey.space): () {
              if (!ble.isConnected ||
                  ble.activeProtocol == TreadmillProtocol.unknown) {
                return;
              }
              if (ble.telemetry.runState == TreadmillRunState.running) {
                _triggerPause();
              } else {
                _triggerStart();
              }
            },
            const SingleActivator(LogicalKeyboardKey.arrowUp): () {
              if (ble.isConnected) _triggerAdjustSpeed(step);
            },
            const SingleActivator(LogicalKeyboardKey.arrowDown): () {
              if (ble.isConnected) _triggerAdjustSpeed(-step);
            },
          },
          child: Focus(
            autofocus: true,
            child: Scaffold(
              appBar: AppBar(
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 28,
                        height: 28,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Treadmill Control',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                centerTitle: false,
                actions: [
                  if (ble.isConnected)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: _stateBadge(context, ble.telemetry.runState),
                    ),
                  IconButton(
                    icon: Icon(_themeIcon),
                    tooltip: _themeTooltip,
                    onPressed: ble.cycleThemeMode,
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              body: SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 720;
                    return SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: isWide ? 1040 : 540),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeaderCard(context),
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
                              const SizedBox(height: 16),
                              if (!ble.isConnected && !ble.isReconnecting)
                                _buildScannerCard(context)
                              else if (isWide)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        children: [
                                          _buildSpeedReadoutCard(context),
                                          const SizedBox(height: 12),
                                          _buildPrimaryButtons(context),
                                          const SizedBox(height: 12),
                                          _buildStatsRow(context),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: Column(
                                        children: [
                                          _buildSpeedControlsCard(context),
                                          const SizedBox(height: 12),
                                          _buildTimersAndWorkoutsCard(context),
                                          const SizedBox(height: 12),
                                          _buildSettingsCard(context),
                                        ],
                                      ),
                                    ),
                                  ],
                                )
                              else
                                Column(
                                  children: [
                                    _buildSpeedReadoutCard(context),
                                    const SizedBox(height: 14),
                                    _buildPrimaryButtons(context),
                                    const SizedBox(height: 14),
                                    _buildSpeedControlsCard(context),
                                    const SizedBox(height: 14),
                                    _buildStatsRow(context),
                                    const SizedBox(height: 12),
                                    _buildTimersAndWorkoutsCard(context),
                                    const SizedBox(height: 12),
                                    _buildSettingsCard(context),
                                  ],
                                ),
                              const SizedBox(height: 16),
                              _buildInspectorCard(context),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _stateBadge(BuildContext context, TreadmillRunState state) {
    final color = _stateColor(context, state);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            state.label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final statusColor = ble.isConnected
        ? const Color(0xFF2CC58B)
        : (ble.isConnecting ? Colors.orangeAccent : cs.outline);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 11,
                  height: 11,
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
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ble.connectedDeviceName ?? 'No Treadmill Connected',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ble.isConnected
                            ? 'Connected • ${ble.activeProtocol.shortName}'
                            : (ble.isConnecting
                                ? 'Connecting...'
                                : 'Bluetooth: ${ble.adapterStateLabel}'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                if (ble.isConnecting) ...[
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: ble.disconnect,
                    child: const Text('Cancel'),
                  ),
                ] else if (ble.isConnected)
                  OutlinedButton(
                    onPressed: () => _confirmDisconnect(context),
                    child: const Text('Disconnect'),
                  )
                else if (ble.isReconnecting)
                  OutlinedButton(
                    onPressed: ble.cancelReconnect,
                    child: const Text('Cancel'),
                  ),
              ],
            ),
            if (ble.isConnected && ble.availableProtocols.length > 1) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Text(
                    'Protocol',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SegmentedButton<TreadmillProtocol>(
                      segments: ble.availableProtocols
                          .map(
                            (p) => ButtonSegment(
                              value: p,
                              label: Text(p.shortName),
                            ),
                          )
                          .toList(),
                      selected: {ble.activeProtocol},
                      onSelectionChanged: (s) => ble.selectProtocol(s.first),
                    ),
                  ),
                ],
              ),
            ],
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
                        fontWeight: FontWeight.w600,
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
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      ble.isScanning
                          ? 'Scanning for treadmills...'
                          : 'Tap Scan to find your treadmill',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                    if (!ble.showAllDevices && ble.discoveredDevices.isNotEmpty) ...[
                      const SizedBox(height: 4),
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
                (device) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: ListTile(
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
                              device.name,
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
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Tip: Turn the treadmill on and connect here—don\'t pair the treadmill\'s Bluetooth speaker in system Bluetooth settings. If the belt ever ignores commands, power-cycle the treadmill.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            if (ble.savedDeviceName != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        'Auto-reconnect to ${ble.savedDeviceName}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      value: ble.autoReconnect,
                      onChanged: ble.setAutoReconnect,
                    ),
                  ),
                  TextButton(
                    onPressed: ble.forgetSavedDevice,
                    child: const Text('Forget'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSpeedReadoutCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final displaySpeed = ble.speedUnit.toDisplay(ble.telemetry.speedKmh);
    final displayTarget = ble.speedUnit.toDisplay(ble.targetSpeedKmh);
    final maxKmh = ble.speedRange.maxKmh > 0 ? ble.speedRange.maxKmh : 6.0;
    final progress = (ble.telemetry.speedKmh / maxKmh).clamp(0.0, 1.0);
    final gaugeColor = _stateColor(context, ble.telemetry.runState);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  'CURRENT SPEED',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.2,
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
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
            const SizedBox(height: 10),
            SizedBox(
              width: 230,
              height: 196,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: progress),
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                builder: (context, animatedProgress, _) {
                  return CustomPaint(
                    painter: _SpeedGaugePainter(
                      progress: animatedProgress,
                      trackColor: cs.onSurface.withValues(alpha: 0.1),
                      activeColor: gaugeColor,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(height: 12),
                          Text(
                            displaySpeed.toStringAsFixed(1),
                            style: const TextStyle(
                              fontSize: 66,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            ble.speedUnit.label,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                          ),
                          const SizedBox(height: 8),
                          _stateBadge(context, ble.telemetry.runState),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Text(
              '${ble.telemetry.runState == TreadmillRunState.running ? 'Target' : 'Start speed'}: ${displayTarget.toStringAsFixed(1)} ${ble.speedUnit.label}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
            if (ble.isSoftPaused) ...[
              const SizedBox(height: 6),
              Text(
                'Session paused — Resume continues time & restores speed',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Colors.orange.shade300,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryButtons(BuildContext context) {
    final disabled =
        !ble.isConnected || ble.activeProtocol == TreadmillProtocol.unknown;
    final isPaused = ble.telemetry.runState == TreadmillRunState.paused;

    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: disabled ? null : _triggerStart,
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(isPaused ? 'Resume' : 'Start'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1E9E68),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: disabled ? null : _triggerPause,
            icon: const Icon(Icons.pause_rounded),
            label: const Text('Pause'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.orange.shade700,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            onPressed: disabled ? null : _triggerStop,
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Stop'),
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSpeedControlsCard(BuildContext context) {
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
            Row(
              children: [
                Text(
                  'Speed Control',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const Spacer(),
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
                FilledButton.tonal(
                  onPressed: ble.isConnected ? () => _triggerAdjustSpeed(-step) : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 48),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(Icons.remove_rounded, size: 24),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Slider(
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
                ),
                const SizedBox(width: 8),
                FilledButton.tonal(
                  onPressed: ble.isConnected ? () => _triggerAdjustSpeed(step) : null,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 48),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(Icons.add_rounded, size: 24),
                ),
              ],
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 10),
            Text(
              'Shortcuts: Space (Start/Pause) • Esc (Stop) • ↑/↓ (Speed)',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 10.5,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveWorkoutBanner(BuildContext context) {
    final runner = ble.workoutRunner;
    final cs = Theme.of(context).colorScheme;

    if (runner.hasCompleted) {
      return Card(
        color: const Color(0xFF1E9E68).withValues(alpha: 0.18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Color(0xFF2CC58B)),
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
                  color: isUpcomingSoon ? Colors.amber.shade400 : cs.primary,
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
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: runner.progress,
                minHeight: 6,
                backgroundColor: cs.onSurface.withValues(alpha: 0.1),
              ),
            ),
            if (!plan.isSingleTimer && currentSeg != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${runner.currentSegmentIndex + 1}/${plan.segments.length} • ${currentSeg.label} • ${ble.speedUnit.toDisplay(currentSeg.speedKmh).toStringAsFixed(1)} ${ble.speedUnit.label}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    WorkoutRunner.formatDuration(runner.segmentRemainingSeconds),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ),
            ],
            if (nextSeg != null) ...[
              const SizedBox(height: 4),
              Text(
                isUpcomingSoon
                    ? 'Switching in ${runner.segmentRemainingSeconds}s → ${nextSeg.label} (${ble.speedUnit.toDisplay(nextSeg.speedKmh).toStringAsFixed(1)} ${ble.speedUnit.label})'
                    : 'Up next: ${nextSeg.label} (${ble.speedUnit.toDisplay(nextSeg.speedKmh).toStringAsFixed(1)} ${ble.speedUnit.label})',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: isUpcomingSoon
                          ? Colors.amber.shade300
                          : cs.onSurfaceVariant,
                      fontWeight:
                          isUpcomingSoon ? FontWeight.w700 : FontWeight.w500,
                    ),
              ),
            ],
            if (!isBeltRunning) ...[
              const SizedBox(height: 4),
              Text(
                'Press Start to begin countdown',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (nextSeg != null)
                  TextButton.icon(
                    onPressed: ble.skipWorkoutSegment,
                    icon: const Icon(Icons.skip_next_rounded, size: 16),
                    label: const Text('Skip'),
                  ),
                TextButton.icon(
                  onPressed: ble.cancelWorkout,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ),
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
    }
  }

  Future<void> _openWorkoutEditor({WorkoutPlan? existing}) async {
    final result = await showDialog<WorkoutPlan>(
      context: context,
      builder: (_) => WorkoutEditorDialog(
        initialPlan: existing,
        speedUnit: ble.speedUnit,
        speedRange: ble.speedRange,
      ),
    );
    if (result != null) {
      ble.saveCustomWorkout(result);
    }
  }

  Widget _buildTimersAndWorkoutsCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeId = ble.workoutRunner.activePlan?.id;
    const quickMinutes = [10, 15, 20, 30, 45, 60];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.timer_outlined, size: 18),
                const SizedBox(width: 8),
                Text(
                  'Timers & Interval Workouts',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...quickMinutes.map((m) {
                  final selected = activeId == 'quick_${m}m';
                  return ChoiceChip(
                    label: Text('${m}m'),
                    selected: selected,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      ble.armOrStartQuickTimer(m);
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
            const SizedBox(height: 14),
            ...ble.allWorkouts.map((plan) {
              final isActive = activeId == plan.id;
              final speeds = plan.segments.map((s) => ble.speedUnit.toDisplay(s.speedKmh));
              final minS = speeds.reduce(math.min).toStringAsFixed(1);
              final maxS = speeds.reduce(math.max).toStringAsFixed(1);
              final subtitle = plan.isSingleTimer
                  ? '${plan.formattedTotalDuration} • $minS ${ble.speedUnit.label}'
                  : '${plan.formattedTotalDuration} • ${plan.segments.length} intervals • $minS–$maxS ${ble.speedUnit.label}';

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: isActive
                      ? cs.primaryContainer.withValues(alpha: 0.45)
                      : cs.surfaceContainerHighest.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                  border: isActive
                      ? Border.all(color: cs.primary.withValues(alpha: 0.5))
                      : null,
                ),
                child: ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  title: Text(
                    plan.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!plan.isBuiltIn) ...[
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          tooltip: 'Edit',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _openWorkoutEditor(existing: plan),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 17),
                          tooltip: 'Delete',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ble.deleteCustomWorkout(plan.id),
                        ),
                      ],
                      FilledButton.tonal(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          ble.armOrStartWorkout(plan);
                        },
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: Text(isActive ? 'Active' : 'Use'),
                      ),
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () => _openWorkoutEditor(),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New Interval Workout'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsRow(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _statTile(context, 'TIME', ble.telemetry.formattedElapsedTime),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _statTile(
            context,
            'DIST (${ble.speedUnit.distanceLabel})',
            ble.speedUnit.formatDistance(ble.telemetry.distanceMeters),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _statTile(
            context,
            'PACE (${ble.speedUnit.paceUnitLabel})',
            ble.speedUnit.formatPace(ble.telemetry.speedKmh),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _statTile(context, 'KCAL', '${ble.telemetry.calories}'),
        ),
      ],
    );
  }

  Widget _statTile(BuildContext context, String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                  ),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsCard(BuildContext context) {
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            dense: true,
            title: const Text('Keep screen awake while running'),
            value: ble.keepScreenAwake,
            onChanged: ble.setKeepScreenAwake,
          ),
          const Divider(height: 1),
          SwitchListTile(
            dense: true,
            title: const Text('Auto-reconnect'),
            value: ble.autoReconnect,
            onChanged: ble.setAutoReconnect,
          ),
          const Divider(height: 1),
          SwitchListTile(
            dense: true,
            title: const Text('Release Bluetooth when idle'),
            subtitle: const Text(
              'Frees BLE when idle or backgrounded for easy Mac/phone switching',
              style: TextStyle(fontSize: 11.5),
            ),
            value: ble.releaseWhenIdle,
            onChanged: ble.setReleaseWhenIdle,
          ),
          if (ble.savedDeviceId != null) ...[
            const Divider(height: 1),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: ble.forgetSavedDevice,
                icon: const Icon(Icons.link_off_rounded, size: 16),
                label: const Text('Forget Device'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInspectorCard(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: ExpansionTile(
        initiallyExpanded: _inspectorExpanded,
        onExpansionChanged: (v) => setState(() => _inspectorExpanded = v),
        leading: const Icon(Icons.bug_report_outlined, size: 20),
        title: const Text('BLE Inspector & Log'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  await ble.copyDiagnosticsToClipboard();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Diagnostics copied to clipboard'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Diagnostics'),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: ble.clearLogs,
                child: const Text('Clear Log'),
              ),
            ],
          ),
          if (ble.readableCharacteristics.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                (ble.readableCharacteristics.keys.toList()..sort())
                    .map((k) => '$k: ${ble.readableCharacteristics[k]}')
                    .join('\n'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ],
          if (ble.discoveredGatt.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                ble.discoveredGatt
                    .map(
                      (s) => [
                        'Service ${s.uuid}',
                        ...s.characteristics.map(
                          (c) => '  • ${c.uuid} [${c.properties.join(', ')}]',
                        ),
                      ].join('\n'),
                    )
                    .join('\n'),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            height: 160,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListView.builder(
              itemCount: ble.logs.length,
              itemBuilder: (context, index) {
                final entry = ble.logs[ble.logs.length - 1 - index];
                final t = entry.timestamp;
                final ts =
                    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';
                final color = switch (entry.direction) {
                  'TX' => Colors.lightBlueAccent,
                  'RX' => Colors.greenAccent,
                  'ERR' => Colors.redAccent,
                  _ => cs.onSurfaceVariant,
                };
                return Text(
                  '[$ts] ${entry.direction}: ${entry.message}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: color,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedGaugePainter extends CustomPainter {
  const _SpeedGaugePainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  final double progress;
  final Color trackColor;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 11.0;
    final center = Offset(size.width / 2, size.height / 2 + 8);
    final radius = math.min(size.width, size.height) / 2 - strokeWidth;
    const startAngle = 150.0 * math.pi / 180.0;
    const sweepTotal = 240.0 * math.pi / 180.0;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(rect, startAngle, sweepTotal, false, trackPaint);

    if (progress > 0.005) {
      canvas.drawArc(
        rect,
        startAngle,
        sweepTotal * progress.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpeedGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.activeColor != activeColor;
  }
}
