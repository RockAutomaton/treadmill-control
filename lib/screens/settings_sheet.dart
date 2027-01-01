import 'package:material_ui/material_ui.dart';

import '../models/treadmill_types.dart';
import '../services/treadmill_ble_controller.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final TreadmillBleController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Settings & Diagnostics'),
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Appearance & Units',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Theme',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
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
                          onSelectionChanged: (s) => controller.setThemeMode(s.first),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Speed & Distance Units',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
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
                          onSelectionChanged: (s) => controller.setSpeedUnit(s.first),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Bluetooth & Power',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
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
                const SizedBox(height: 18),
                Text(
                  'BLE Inspector & Log',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            OutlinedButton.icon(
                              onPressed: () async {
                                await controller.copyDiagnosticsToClipboard();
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
                              onPressed: controller.clearLogs,
                              child: const Text('Clear Log'),
                            ),
                          ],
                        ),
                        if (controller.readableCharacteristics.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: cs.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: SelectableText(
                              (controller.readableCharacteristics.keys.toList()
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
                              borderRadius: BorderRadius.circular(8),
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
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: ListView.builder(
                            itemCount: controller.logs.length,
                            itemBuilder: (context, index) {
                              final entry = controller
                                  .logs[controller.logs.length - 1 - index];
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
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
