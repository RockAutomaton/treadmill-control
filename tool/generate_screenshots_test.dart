// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:treadmill_control/models/treadmill_types.dart';
import 'package:treadmill_control/models/workout_history.dart';
import 'package:treadmill_control/models/workout_plan.dart';
import 'package:treadmill_control/screens/home_screen.dart';
import 'package:treadmill_control/screens/settings_sheet.dart';
import 'package:treadmill_control/services/treadmill_ble_controller.dart';
import 'package:treadmill_control/theme/app_theme.dart';

String _resolveFlutterRoot() {
  final env = Platform.environment['FLUTTER_ROOT'];
  if (env != null && env.isNotEmpty && Directory(env).existsSync()) {
    return env;
  }
  final which = Process.runSync('which', ['flutter']);
  if (which.exitCode == 0) {
    final flutterBin = (which.stdout as String).trim().split('\n').first;
    final resolved = File(flutterBin).resolveSymbolicLinksSync();
    return File(resolved).parent.parent.path;
  }
  throw StateError('Could not locate FLUTTER_ROOT for bundled fonts.');
}

Future<void> _loadSdkFonts() async {
  final root = _resolveFlutterRoot();
  final fontDir = '$root/bin/cache/artifacts/material_fonts';

  final roboto = FontLoader('Roboto');
  for (final name in [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
    'Roboto-Black.ttf',
  ]) {
    final file = File('$fontDir/$name');
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
  }
  await roboto.load();

  final iconsFile = File('$fontDir/MaterialIcons-Regular.otf');
  if (iconsFile.existsSync()) {
    final icons = FontLoader('MaterialIcons');
    final bytes = await iconsFile.readAsBytes();
    icons.addFont(Future.value(ByteData.sublistView(bytes)));
    await icons.load();
  }
}

Widget _buildAppShell({
  required TreadmillBleController controller,
  required Widget home,
  required Brightness brightness,
}) {
  final base = controller.themePreset.buildTheme(brightness);
  final theme = base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: 'Roboto'),
    navigationRailTheme: base.navigationRailTheme.copyWith(
      selectedLabelTextStyle: base.navigationRailTheme.selectedLabelTextStyle
          ?.copyWith(fontFamily: 'Roboto'),
      unselectedLabelTextStyle: base.navigationRailTheme.unselectedLabelTextStyle
          ?.copyWith(fontFamily: 'Roboto'),
    ),
    navigationBarTheme: base.navigationBarTheme.copyWith(
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        return base.navigationBarTheme.labelTextStyle
            ?.resolve(states)
            ?.copyWith(fontFamily: 'Roboto');
      }),
    ),
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme,
    home: home,
  );
}

Future<void> _setSurface(
  WidgetTester tester,
  Size logicalSize, {
  double devicePixelRatio = 2.0,
}) async {
  tester.view.devicePixelRatio = devicePixelRatio;
  tester.view.physicalSize = Size(
    logicalSize.width * devicePixelRatio,
    logicalSize.height * devicePixelRatio,
  );
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _precacheLogo(WidgetTester tester, String assetPath) async {
  final ctx = tester.element(find.byType(MaterialApp));
  await tester.runAsync(() async {
    await precacheImage(AssetImage(assetPath), ctx);
  });
}

List<WorkoutSessionRecord> _sampleHistory() {
  final now = DateTime.now();
  return [
    WorkoutSessionRecord(
      id: 'walk_1',
      startedAt: now.subtract(const Duration(hours: 3)),
      endedAt: now.subtract(const Duration(hours: 2, minutes: 30)),
      durationSeconds: 1800,
      distanceMeters: 2150,
      calories: 118,
      avgSpeedKmh: 4.3,
      maxSpeedKmh: 5.0,
      workoutName: '30 min Pyramid Walk',
      completedPlan: true,
    ),
    WorkoutSessionRecord(
      id: 'walk_2',
      startedAt: now.subtract(const Duration(days: 1, hours: 2)),
      endedAt: now.subtract(const Duration(days: 1, hours: 1, minutes: 40)),
      durationSeconds: 1200,
      distanceMeters: 1240,
      calories: 68,
      avgSpeedKmh: 3.7,
      maxSpeedKmh: 4.5,
      workoutName: '20 min Interval Walk',
      completedPlan: true,
    ),
    WorkoutSessionRecord(
      id: 'walk_3',
      startedAt: now.subtract(const Duration(days: 2, hours: 5)),
      endedAt: now.subtract(const Duration(days: 2, hours: 4, minutes: 20)),
      durationSeconds: 2400,
      distanceMeters: 2400,
      calories: 132,
      avgSpeedKmh: 3.6,
      maxSpeedKmh: 4.0,
      workoutName: 'Free Walk',
    ),
    WorkoutSessionRecord(
      id: 'walk_4',
      startedAt: now.subtract(const Duration(days: 3, hours: 4)),
      endedAt: now.subtract(const Duration(days: 3, hours: 3, minutes: 30)),
      durationSeconds: 1800,
      distanceMeters: 1650,
      calories: 91,
      avgSpeedKmh: 3.3,
      maxSpeedKmh: 3.5,
      workoutName: '30 min Steady Walk',
      completedPlan: true,
    ),
    WorkoutSessionRecord(
      id: 'walk_5',
      startedAt: now.subtract(const Duration(days: 5, hours: 6)),
      endedAt: now.subtract(const Duration(days: 5, hours: 5, minutes: 45)),
      durationSeconds: 900,
      distanceMeters: 780,
      calories: 43,
      avgSpeedKmh: 3.1,
      maxSpeedKmh: 3.6,
      workoutName: '15 min Timer',
      completedPlan: true,
    ),
    WorkoutSessionRecord(
      id: 'walk_6',
      startedAt: now.subtract(const Duration(days: 6, hours: 3)),
      endedAt: now.subtract(const Duration(days: 6, hours: 2, minutes: 25)),
      durationSeconds: 2100,
      distanceMeters: 1960,
      calories: 108,
      avgSpeedKmh: 3.4,
      maxSpeedKmh: 4.2,
      workoutName: 'Free Walk',
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadSdkFonts();
  });

  testWidgets('mobile-walk-dark', (tester) async {
    await _setSurface(tester, const Size(412, 860));
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.setThemePreset(AppThemePreset.emerald);
    ble.seedPreviewState(
      deviceName: 'FS-C3FD07',
      activePlan: WorkoutPlan.builtInPlans[1], // 20 min Interval Walk
      fastForwardSeconds: 872, // 14:32
      targetSpeed: 3.5,
      previewTelemetry: const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.5,
        elapsedSeconds: 872,
        distanceMeters: 848,
        calories: 47,
      ),
      previewHistory: _sampleHistory(),
    );

    await tester.pumpWidget(
      _buildAppShell(
        controller: ble,
        home: HomeScreen(controller: ble),
        brightness: Brightness.dark,
      ),
    );
    await _precacheLogo(tester, ble.themePreset.iconAssetPath);
    await tester.pump(const Duration(milliseconds: 500));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/screenshots/mobile-walk-dark.png'),
    );
  });

  testWidgets('mobile-timers-ocean', (tester) async {
    await _setSurface(tester, const Size(412, 860));
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.setThemePreset(AppThemePreset.ocean);
    ble.seedPreviewState(
      deviceName: 'FS-C3FD07',
      activePlan: WorkoutPlan.builtInPlans[2], // 30 min Pyramid Walk
      fastForwardSeconds: 615,
      targetSpeed: 4.5,
      previewTelemetry: const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 4.5,
        elapsedSeconds: 615,
        distanceMeters: 769,
        calories: 42,
      ),
      previewHistory: _sampleHistory(),
    );

    await tester.pumpWidget(
      _buildAppShell(
        controller: ble,
        home: HomeScreen(controller: ble),
        brightness: Brightness.dark,
      ),
    );
    await _precacheLogo(tester, ble.themePreset.iconAssetPath);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Workouts'));
    await tester.pump(const Duration(milliseconds: 400));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/screenshots/mobile-timers-ocean.png'),
    );
  });

  testWidgets('mobile-history-light', (tester) async {
    await _setSurface(tester, const Size(412, 860));
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.setThemePreset(AppThemePreset.violet);
    ble.seedPreviewState(
      deviceName: 'FS-C3FD07',
      previewHistory: _sampleHistory(),
    );

    await tester.pumpWidget(
      _buildAppShell(
        controller: ble,
        home: HomeScreen(controller: ble),
        brightness: Brightness.light,
      ),
    );
    await _precacheLogo(tester, ble.themePreset.iconAssetPath);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('History'));
    await tester.pump(const Duration(milliseconds: 400));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/screenshots/mobile-history-light.png'),
    );
  });

  testWidgets('mobile-settings-themes', (tester) async {
    await _setSurface(tester, const Size(412, 860));
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.setThemeMode(ThemeMode.dark);
    ble.setThemePreset(AppThemePreset.emerald);
    ble.seedPreviewState(
      deviceName: 'FS-C3FD07',
      previewHistory: _sampleHistory(),
    );

    await tester.pumpWidget(
      _buildAppShell(
        controller: ble,
        home: SettingsScreen(controller: ble),
        brightness: Brightness.dark,
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/screenshots/mobile-settings-themes.png'),
    );
  });

  testWidgets('desktop-dashboard', (tester) async {
    await _setSurface(tester, const Size(1060, 740));
    final ble = TreadmillBleController(enableBle: false);
    addTearDown(ble.dispose);
    ble.setThemePreset(AppThemePreset.emerald);
    ble.seedPreviewState(
      deviceName: 'FS-C3FD07',
      activePlan: WorkoutPlan.builtInPlans[1], // 20 min Interval Walk
      fastForwardSeconds: 872, // 14:32
      targetSpeed: 3.5,
      previewTelemetry: const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.5,
        elapsedSeconds: 872,
        distanceMeters: 848,
        calories: 47,
      ),
      previewHistory: _sampleHistory(),
    );

    await tester.pumpWidget(
      _buildAppShell(
        controller: ble,
        home: HomeScreen(controller: ble),
        brightness: Brightness.dark,
      ),
    );
    await _precacheLogo(tester, ble.themePreset.iconAssetPath);
    await tester.pump(const Duration(milliseconds: 500));

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../docs/screenshots/desktop-dashboard.png'),
    );
  });
}
