import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
    await ble.enterDemoMode(
      startRunning: true,
      activePlan: WorkoutPlan.builtInPlans[1], // 20 min Interval Walk
      initialElapsedSeconds: 872, // 14:32
      tickTimer: false,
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
    await ble.enterDemoMode(
      startRunning: true,
      activePlan: WorkoutPlan.builtInPlans[2], // 30 min Pyramid Walk
      initialElapsedSeconds: 615,
      initialSpeedKmh: 4.5,
      tickTimer: false,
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
    await ble.enterDemoMode(
      startRunning: false,
      tickTimer: false,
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
    await ble.enterDemoMode(startRunning: false, tickTimer: false);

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
    await ble.enterDemoMode(
      startRunning: true,
      activePlan: WorkoutPlan.builtInPlans[1], // 20 min Interval Walk
      initialElapsedSeconds: 872, // 14:32
      tickTimer: false,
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
