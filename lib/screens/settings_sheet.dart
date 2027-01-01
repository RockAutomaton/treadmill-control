import 'package:material_ui/material_ui.dart';

import '../models/device_profile.dart';
import '../models/treadmill_types.dart';
import '../services/treadmill_ble_controller.dart';
import '../theme/app_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final TreadmillBleController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final isDark = Theme.of(context).brightness == Brightness.dark;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Settings'),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _sectionHeader(context, 'Appearance & Units'),
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Brightness',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 8),
                              SegmentedButton<ThemeMode>(
                                segments: const [
                                  ButtonSegment(
                                    value: ThemeMode.system,
                                    icon: Icon(Icons.brightness_auto_rounded, size: 16),
                                    label: Text('System'),
                                  ),
                                  ButtonSegment(
                                    value: ThemeMode.dark,
                                    icon: Icon(Icons.dark_mode_rounded, size: 16),
                                    label: Text('Dark'),
                                  ),
                                  ButtonSegment(
                                    value: ThemeMode.light,
                                    icon: Icon(Icons.light_mode_rounded, size: 16),
                                    label: Text('Light'),
                                  ),
                                ],
                                selected: {controller.themeMode},
                                onSelectionChanged: (s) =>
                                    controller.setThemeMode(s.first),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Color Theme',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 10),
                              LayoutBuilder(
                                builder: (context, constraints) {
                                  final crossAxisCount =
                                      constraints.maxWidth >= 500 ? 3 : 2;
                                  final itemWidth = (constraints.maxWidth -
                                          (crossAxisCount - 1) * 10) /
                                      crossAxisCount;
                                  return Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    children: AppThemePreset.values.map((preset) {
                                      final selected =
                                          controller.themePreset == preset;
                                      return SizedBox(
                                        width: itemWidth,
                                        child: _ThemeSwatchCard(
                                          preset: preset,
                                          selected: selected,
                                          onTap: () =>
                                              controller.setThemePreset(preset),
                                        ),
                                      );
                                    }).toList(),
                                  );
                                },
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Speed & Distance Units',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 8),
                              SegmentedButton<SpeedUnit>(
                                segments: SpeedUnit.values
                                    .map(
                                      (u) => ButtonSegment(
                                        value: u,
                                        label: Text(u.label),
                                      ),
                                    )
                                    .toList(),
                                selected: {controller.speedUnit},
                                onSelectionChanged: (s) =>
                                    controller.setSpeedUnit(s.first),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      _sectionHeader(context, 'Bluetooth & Power'),
                      const SizedBox(height: 8),
                      Card(
                        child: Column(
                          children: [
                            SwitchListTile(
                              title: const Text('Keep screen awake while running'),
                              value: controller.keepScreenAwake,
                              onChanged: controller.setKeepScreenAwake,
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: const Text('Auto-reconnect'),
                              value: controller.autoReconnect,
                              onChanged: controller.setAutoReconnect,
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: const Text('Release Bluetooth when idle'),
                              subtitle: const Text(
                                'Frees BLE when idle or backgrounded for easy Mac/phone switching',
                              ),
                              value: controller.releaseWhenIdle,
                              onChanged: controller.setReleaseWhenIdle,
                            ),
                            const Divider(height: 1),
                            SwitchListTile(
                              title: const Text('Demo Mode'),
                              subtitle: const Text(
                                'Try the app with simulated telemetry without a treadmill connected',
                              ),
                              value: controller.isDemoMode,
                              onChanged: (enabled) {
                                if (enabled) {
                                  controller.enterDemoMode(startRunning: false);
                                } else {
                                  controller.exitDemoMode();
                                }
                              },
                            ),
                            if (controller.isDemoMode) ...[
                              const Divider(height: 1),
                              SwitchListTile(
                                title: const Text(
                                  'Simulate incline treadmill (0–12%)',
                                ),
                                subtitle: const Text(
                                  'Preview incline controls, hill intervals, and elevation gain',
                                ),
                                value: controller.demoSimulateIncline,
                                onChanged: controller.setDemoSimulateIncline,
                              ),
                              const Divider(height: 1),
                              SwitchListTile(
                                title: const Text(
                                  'Simulate heart rate monitor',
                                ),
                                subtitle: const Text(
                                  'Preview live BPM, heart rate zones, and TCX heart rate export',
                                ),
                                value: controller.demoSimulateHeartRate,
                                onChanged: controller.setDemoSimulateHeartRate,
                              ),
                            ],
                            if (controller.savedDeviceId != null) ...[
                              const Divider(height: 1),
                              ListTile(
                                leading: const Icon(Icons.link_off_rounded),
                                title: Text(
                                  'Forget ${controller.savedDeviceName ?? 'Saved Device'}',
                                ),
                                onTap: controller.forgetSavedDevice,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),
                      _sectionHeader(context, 'Heart Rate Monitor (0x180D)'),
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (controller.isHrConnected)
                                Row(
                                  children: [
                                    Icon(
                                      Icons.favorite_rounded,
                                      color: AppSemanticColors.stopRed(
                                        Theme.of(context).brightness,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        '${controller.connectedHrName ?? 'HR Strap'} • ${controller.liveHeartRateBpm ?? '--'} bpm',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    OutlinedButton(
                                      onPressed: controller.disconnectHr,
                                      child: const Text('Disconnect'),
                                    ),
                                  ],
                                )
                              else ...[
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Pair a Bluetooth chest strap or watch to log live BPM & heart rate zones.',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(color: cs.onSurfaceVariant),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    FilledButton.tonalIcon(
                                      onPressed: controller.isScanningHr
                                          ? controller.stopHrScan
                                          : controller.startHrScan,
                                      icon: Icon(
                                        controller.isScanningHr
                                            ? Icons.stop_rounded
                                            : Icons.favorite_border_rounded,
                                        size: 16,
                                      ),
                                      label: Text(
                                        controller.isScanningHr ? 'Stop' : 'Scan HR',
                                      ),
                                    ),
                                  ],
                                ),
                                if (controller.discoveredHrDevices.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  ...controller.discoveredHrDevices.map(
                                    (dev) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      leading: const Icon(Icons.favorite_outline_rounded),
                                      title: Text(dev.name),
                                      subtitle: Text('${dev.rssi} dBm'),
                                      trailing: FilledButton.tonal(
                                        onPressed: () => controller.connectHr(dev),
                                        child: const Text('Connect'),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (controller.isConnected &&
                          controller.availableProtocols.length > 1) ...[
                        const SizedBox(height: 20),
                        _sectionHeader(context, 'Active Protocol'),
                        const SizedBox(height: 8),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  'Switch only if your treadmill ignores commands on the detected protocol.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant),
                                ),
                                const SizedBox(height: 10),
                                SegmentedButton<TreadmillProtocol>(
                                  segments: controller.availableProtocols
                                      .map(
                                        (p) => ButtonSegment(
                                          value: p,
                                          label: Text(p.shortName),
                                        ),
                                      )
                                      .toList(),
                                  selected: {controller.activeProtocol},
                                  onSelectionChanged: (s) =>
                                      controller.selectProtocol(s.first),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (controller.isConnected &&
                          !controller.isDemoMode &&
                          controller.savedDeviceId != null) ...[
                        const SizedBox(height: 20),
                        _sectionHeader(context, 'Device Profile & Quirks'),
                        const SizedBox(height: 8),
                        Builder(
                          builder: (context) {
                            final profile = controller.activeDeviceProfile ??
                                DeviceProfile(deviceId: controller.savedDeviceId!);
                            return Card(
                              child: Column(
                                children: [
                                  SwitchListTile(
                                    title: const Text('Hardware reports mph'),
                                    subtitle: const Text(
                                      'Convert consoles that send mph numbers in a km/h field',
                                    ),
                                    value: profile.hardwareReportsMph,
                                    onChanged: (v) =>
                                        controller.updateActiveDeviceProfile(
                                      profile.copyWith(hardwareReportsMph: v),
                                    ),
                                  ),
                                  const Divider(height: 1),
                                  SwitchListTile(
                                    title: const Text('Force soft-pause'),
                                    subtitle: const Text(
                                      'Skip native pause opcodes and stop belt while keeping time',
                                    ),
                                    value: profile.forceSoftPause,
                                    onChanged: (v) =>
                                        controller.updateActiveDeviceProfile(
                                      profile.copyWith(forceSoftPause: v),
                                    ),
                                  ),
                                  const Divider(height: 1),
                                  SwitchListTile(
                                    title: const Text('Disable incline controls'),
                                    value: profile.disableIncline,
                                    onChanged: (v) =>
                                        controller.updateActiveDeviceProfile(
                                      profile.copyWith(disableIncline: v),
                                    ),
                                  ),
                                  if (profile.hasOverrides) ...[
                                    const Divider(height: 1),
                                    ListTile(
                                      leading: const Icon(Icons.restore_rounded),
                                      title: const Text('Reset Device Profile'),
                                      onTap: controller.resetActiveDeviceProfile,
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 20),
                      _sectionHeader(context, 'Keyboard Shortcuts'),
                      const SizedBox(height: 8),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Wrap(
                            spacing: 16,
                            runSpacing: 10,
                            children: const [
                              _ShortcutHint(keys: 'Space', label: 'Start / Pause'),
                              _ShortcutHint(keys: 'Esc', label: 'Stop'),
                              _ShortcutHint(keys: '↑ / ↓', label: 'Adjust Speed'),
                              _ShortcutHint(keys: 'Shift + ↑/↓', label: 'Incline'),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      _sectionHeader(context, 'Advanced'),
                      const SizedBox(height: 8),
                      Card(
                        child: SwitchListTile(
                          title: const Text('Show BLE Diagnostics'),
                          subtitle: const Text(
                            'Inspect GATT services, raw hex logs, and record remote',
                          ),
                          value: controller.showDiagnostics,
                          onChanged: controller.setShowDiagnostics,
                        ),
                      ),
                      if (controller.showDiagnostics) ...[
                        const SizedBox(height: 20),
                        _sectionHeader(context, 'BLE Inspector & Log'),
                        const SizedBox(height: 8),
                        Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      await controller
                                          .copyDiagnosticsToClipboard();
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Diagnostics copied to clipboard',
                                          ),
                                          duration: Duration(seconds: 2),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy_rounded, size: 16),
                                    label: const Text('Copy Diagnostics'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: controller.isRecordingRemote
                                        ? null
                                        : () {
                                            controller.startRemoteRecording(
                                              onComplete: (_) {
                                                if (!context.mounted) return;
                                                ScaffoldMessenger.of(context)
                                                    .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Remote capture copied to clipboard',
                                                    ),
                                                    duration:
                                                        Duration(seconds: 3),
                                                  ),
                                                );
                                              },
                                            );
                                          },
                                    icon: const Icon(
                                      Icons.fiber_manual_record_rounded,
                                      size: 14,
                                    ),
                                    label: Text(
                                      controller.isRecordingRemote
                                          ? 'Recording… ${controller.remoteRecordSecondsLeft}s'
                                          : 'Record Remote (15s)',
                                    ),
                                  ),
                                  OutlinedButton(
                                    onPressed: controller.clearLogs,
                                    child: const Text('Clear Log'),
                                  ),
                                ],
                              ),
                              if (controller
                                  .readableCharacteristics.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerLowest,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: SelectableText(
                                    (controller.readableCharacteristics.keys
                                            .toList()
                                          ..sort())
                                        .map(
                                          (k) =>
                                              '$k: ${controller.readableCharacteristics[k]}',
                                        )
                                        .join('\n'),
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                              if (controller.discoveredGatt.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerLowest,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: SelectableText(
                                    controller.discoveredGatt
                                        .map(
                                          (s) => [
                                            'Service ${s.uuid}',
                                            ...s.characteristics.map(
                                              (c) =>
                                                  '  • ${c.uuid} [${c.properties.join(', ')}]',
                                            ),
                                          ].join('\n'),
                                        )
                                        .join('\n'),
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 10),
                              Container(
                                width: double.infinity,
                                height: 220,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerLowest,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: controller.logs.isEmpty
                                    ? Center(
                                        child: Text(
                                          'No log entries yet',
                                          style: TextStyle(
                                            color: cs.onSurfaceVariant,
                                            fontSize: 12,
                                          ),
                                        ),
                                      )
                                    : ListView.builder(
                                        itemCount: controller.logs.length,
                                        itemBuilder: (context, index) {
                                          final entry = controller.logs[
                                              controller.logs.length - 1 - index];
                                          final t = entry.timestamp;
                                          final ts =
                                              '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';
                                          final color = switch (entry.direction) {
                                            'TX' => isDark
                                                ? Colors.lightBlueAccent
                                                : Colors.blue.shade700,
                                            'RX' => isDark
                                                ? Colors.greenAccent
                                                : Colors.green.shade800,
                                            'ERR' => isDark
                                                ? Colors.redAccent
                                                : Colors.red.shade700,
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
                        ),
                      ),
                      ],
                      const SizedBox(height: 22),
                      Center(
                        child: Text(
                          'Treadmill Control v1.2.0 • 100% local, zero tracking • MIT License',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _sectionHeader(BuildContext context, String title) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
          ),
    );
  }
}

class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final AppThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: selected
          ? cs.primary.withValues(alpha: isDark ? 0.16 : 0.10)
          : cs.surfaceContainerHighest.withValues(alpha: isDark ? 0.45 : 0.55),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? cs.primary
                  : cs.onSurface.withValues(alpha: 0.08),
              width: selected ? 1.8 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                    width: 1,
                  ),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    stops: const [0.48, 0.52],
                    colors: [preset.previewSurface, preset.previewPrimary],
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  preset.label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: cs.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortcutHint extends StatelessWidget {
  const _ShortcutHint({required this.keys, required this.label});

  final String keys;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.onSurface.withValues(alpha: 0.12)),
          ),
          child: Text(
            keys,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
        ),
      ],
    );
  }
}
