import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/treadmill_ble_controller.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TreadmillControlApp());
}

class TreadmillControlApp extends StatefulWidget {
  const TreadmillControlApp({super.key});

  @override
  State<TreadmillControlApp> createState() => _TreadmillControlAppState();
}

class _TreadmillControlAppState extends State<TreadmillControlApp>
    with WidgetsBindingObserver {
  late final TreadmillBleController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = TreadmillBleController();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _controller.handleAppLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<(ThemeMode, AppThemePreset)>(
      valueListenable: _controller.themeNotifier,
      builder: (context, themeState, _) {
        final (mode, preset) = themeState;
        return MaterialApp(
          title: 'Treadmill Control',
          debugShowCheckedModeBanner: false,
          theme: preset.buildTheme(Brightness.light),
          darkTheme: preset.buildTheme(Brightness.dark),
          themeMode: mode,
          home: HomeScreen(controller: _controller),
        );
      },
    );
  }
}
