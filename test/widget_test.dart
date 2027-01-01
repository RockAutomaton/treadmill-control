import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:treadmill_control/models/treadmill_types.dart';
import 'package:treadmill_control/models/workout_history.dart';
import 'package:treadmill_control/screens/history_view.dart';
import 'package:treadmill_control/screens/home_screen.dart';
import 'package:treadmill_control/screens/settings_sheet.dart';
import 'package:treadmill_control/screens/workout_editor_dialog.dart';
import 'package:treadmill_control/services/treadmill_ble_controller.dart';

void main() {
  testWidgets('HomeScreen renders Walk/Workouts/History tabs and 0.0 gauge min label', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.seedPreviewState(
      protocol: TreadmillProtocol.ftms,
      protocols: const [TreadmillProtocol.ftms],
      previewSpeedRange: const SpeedRange(minKmh: 1.0, maxKmh: 6.0, incrementKmh: 0.1),
      previewTelemetry: const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.0,
      ),
      targetSpeed: 3.0,
    );

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(controller: ble)),
    );
    await tester.pump();

    expect(find.text('Walk'), findsOneWidget);
    expect(find.text('Workouts'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('0.0'), findsOneWidget);
  });

  testWidgets('Keyboard shortcuts are scoped to Walk tab while Escape stops globally', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.seedPreviewState(
      protocol: TreadmillProtocol.ftms,
      protocols: const [TreadmillProtocol.ftms],
      previewSpeedRange: const SpeedRange(minKmh: 1.0, maxKmh: 6.0, incrementKmh: 0.1),
      previewTelemetry: const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.0,
      ),
      targetSpeed: 3.0,
    );

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(controller: ble)),
    );
    await tester.pump();

    // On Walk tab, ArrowUp increases speed by 0.1
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(ble.targetSpeedKmh, closeTo(3.1, 0.001));

    // Switch to History tab
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();

    // ArrowUp and Space must NOT change speed or run state off the Walk tab
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(ble.targetSpeedKmh, closeTo(3.1, 0.001));
    expect(ble.telemetry.runState, TreadmillRunState.running);

    // Escape still triggers emergency Stop from History tab
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(ble.telemetry.runState, TreadmillRunState.stopping);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('Keyboard shortcuts are disabled on mobile and hidden in Settings', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.seedPreviewState(
      protocol: TreadmillProtocol.ftms,
      protocols: const [TreadmillProtocol.ftms],
      previewSpeedRange: const SpeedRange(minKmh: 1.0, maxKmh: 6.0, incrementKmh: 0.1),
      previewTelemetry: const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.0,
      ),
      targetSpeed: 3.0,
    );

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(controller: ble)),
    );
    await tester.pump();

    expect(find.byType(CallbackShortcuts), findsNothing);
    // ArrowUp, Space, and Escape must not trigger app keyboard shortcuts on mobile.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(ble.targetSpeedKmh, closeTo(3.0, 0.001));

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(ble.telemetry.runState, TreadmillRunState.running);

    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(controller: ble)),
    );
    await tester.pump();

    expect(find.text('Keyboard Shortcuts'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Settings shows Keyboard Shortcuts on desktop', (tester) async {
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(controller: ble)),
    );
    await tester.pump();

    expect(find.text('Keyboard Shortcuts'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('Rename device button updates displayed name via dialog', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.seedPreviewState(
      deviceId: 'dev_123',
      deviceName: 'FS-C3FD07',
      protocol: TreadmillProtocol.fitShow,
      protocols: const [TreadmillProtocol.fitShow],
    );

    await tester.pumpWidget(
      MaterialApp(home: HomeScreen(controller: ble)),
    );
    await tester.pump();

    expect(find.text('FS-C3FD07'), findsOneWidget);
    await tester.tap(find.byTooltip('Rename device'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'Desk Pad');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(ble.connectedDeviceName, 'FS-C3FD07');
    expect(ble.connectedDisplayName, 'Desk Pad');
    expect(find.text('Desk Pad'), findsOneWidget);
  });

  testWidgets('HistoryView delete shows Undo SnackBar and restores walk', (tester) async {
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.seedPreviewState(
      previewHistory: [
        WorkoutSessionRecord(
          id: 'hist_1',
          startedAt: DateTime.now().subtract(const Duration(hours: 1)),
          endedAt: DateTime.now().subtract(const Duration(minutes: 30)),
          durationSeconds: 1800,
          distanceMeters: 2000,
          calories: 110,
          avgSpeedKmh: 4.0,
          maxSpeedKmh: 4.5,
          workoutName: 'Morning Stroll',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HistoryView(controller: ble),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Morning Stroll'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete entry'));
    await tester.pumpAndSettle();

    expect(ble.workoutHistory, isEmpty);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(ble.workoutHistory, hasLength(1));
    expect(ble.workoutHistory.first.workoutName, 'Morning Stroll');
  });

  testWidgets('WorkoutEditorDialog rejects non-digit input in Min and Sec fields', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WorkoutEditorDialog(
            speedUnit: SpeedUnit.kmh,
            speedRange: SpeedRange(minKmh: 1.0, maxKmh: 6.0, incrementKmh: 0.1),
          ),
        ),
      ),
    );
    await tester.pump();

    final minField = find.widgetWithText(TextField, 'Min').first;
    final secField = find.widgetWithText(TextField, 'Sec').first;

    await tester.enterText(minField, '12abc!');
    await tester.enterText(secField, '3x4');
    await tester.pump();

    expect(tester.widget<TextField>(minField).controller!.text, '12');
    expect(tester.widget<TextField>(secField).controller!.text, '34');
  });
}
