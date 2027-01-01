import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/treadmill_ble_controller.dart';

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
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Treadmill Control',
          debugShowCheckedModeBanner: false,
          theme: _controller.themePreset.buildTheme(Brightness.light),
          darkTheme: _controller.themePreset.buildTheme(Brightness.dark),
          themeMode: _controller.themeMode,
          home: HomeScreen(controller: _controller),
        );
      },
    );
  }
}
