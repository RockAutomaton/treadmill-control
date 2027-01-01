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
    final lightScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1F9D6E),
      brightness: Brightness.light,
    );
    final lightTheme = ThemeData(
      useMaterial3: true,
      colorScheme: lightScheme,
      scaffoldBackgroundColor: const Color(0xFFF3F7F5),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF3F7F5),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.06)),
        ),
      ),
    );

    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF2CC58B),
      brightness: Brightness.dark,
      surface: const Color(0xFF131E1A),
    );
    final darkTheme = ThemeData(
      useMaterial3: true,
      colorScheme: darkScheme,
      scaffoldBackgroundColor: const Color(0xFF0B1210),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0B1210),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF131E1A),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: const Color(0xFF2CC58B).withValues(alpha: 0.12)),
        ),
      ),
    );

    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'Treadmill Control',
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: _controller.themeMode,
          home: HomeScreen(controller: _controller),
        );
      },
    );
  }
}
