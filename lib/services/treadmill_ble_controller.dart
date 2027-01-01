import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models/daily_goal.dart';
import '../models/device_profile.dart';
import '../models/treadmill_types.dart';
import '../models/workout_export.dart';
import '../models/workout_history.dart';
import '../models/workout_plan.dart';
import '../models/workout_session_tracker.dart';
import '../protocols/domyos_protocol.dart';
import '../protocols/fitshow_protocol.dart';
import '../protocols/ftms_protocol.dart';
import '../protocols/kingsmith_protocol.dart';
import '../protocols/protocol_registry.dart';
import '../protocols/serial_ffe0_protocol.dart';
import '../protocols/sole_protocol.dart';
import '../theme/app_theme.dart';
import 'app_icon_bridge.dart';
import 'menubar_bridge.dart';

class DiscoveredTreadmill {
  const DiscoveredTreadmill({
    required this.device,
    required this.name,
    required this.rssi,
    required this.advertisedServices,
    required this.isLikelyTreadmill,
  });

  final BluetoothDevice device;
  final String name;
  final int rssi;
  final List<String> advertisedServices;
  final bool isLikelyTreadmill;

  String get id => device.remoteId.str;
}

class TreadmillBleController extends ChangeNotifier {
  TreadmillBleController({bool enableBle = true}) : _enableBle = enableBle {
    if (enableBle) {
      _menuBar.setActionHandler(_handleMenuBarAction);
      _init();
    }
  }

  final bool _enableBle;
  final MenuBarBridge _menuBar = MenuBarBridge();

  static const String _prefSpeedUnit = 'speed_unit';
  static const String _prefAutoReconnect = 'auto_reconnect';
  static const String _prefSavedDeviceId = 'saved_device_id';
  static const String _prefSavedDeviceName = 'saved_device_name';
  static const String _prefKeepScreenAwake = 'keep_screen_awake';
  static const String _prefReleaseWhenIdle = 'release_when_idle';
  static const String _prefThemeMode = 'theme_mode';
  static const String _prefThemePreset = 'theme_preset';
  static const String _prefCustomWorkouts = 'custom_workouts';
  static const String _prefWorkoutHistory = 'workout_history';
  static const String _prefDeviceProfiles = 'device_profiles';
  static const String _prefDailyGoalMinutes = 'daily_goal_minutes';
  static const String _prefShowDiagnostics = 'show_diagnostics';
  static const int _maxHistoryEntries = 200;
  static const List<int> _reconnectDelaysSec = [1, 2, 4, 8, 12, 15];
  static const Duration _watchdogTimeout = Duration(seconds: 5);
  static const Duration _passiveWatchdogTimeout = Duration(seconds: 8);
  static const Duration _idleReleaseTimeout = Duration(minutes: 2);
  static const int _maxLogEntries = 200;
  static const double _kmPerMile = 1.609344;

  final ValueNotifier<(ThemeMode, AppThemePreset)> themeNotifier =
      ValueNotifier<(ThemeMode, AppThemePreset)>(
    (ThemeMode.system, AppThemePreset.emerald),
  );

  @visibleForTesting
  Future<void> Function(
    String service,
    String charUuid,
    List<int> bytes,
    String label,
  )? debugWriteHandler;

  Future<void> _writeQueue = Future<void>.value();
  SpeedRange _hardwareSpeedRange = SpeedRange.defaultRange;

  BluetoothAdapterState adapterState = BluetoothAdapterState.unknown;
  bool isScanning = false;
  bool isConnected = false;
  bool isConnecting = false;
  bool isReconnecting = false;
  int reconnectAttempt = 0;
  int get maxReconnectAttempts => _reconnectDelaysSec.length;
  String? reconnectingDeviceName;
  bool showAllDevices = false;
  bool showDiagnostics = false;
  bool autoReconnect = true;
  bool releaseWhenIdle = false;
  bool keepScreenAwake = true;
  ThemeMode themeMode = ThemeMode.system;
  AppThemePreset themePreset = AppThemePreset.emerald;
  String? connectedDeviceName;
  String? savedDeviceId;
  String? savedDeviceName;
  List<TreadmillProtocol> availableProtocols = [];
  TreadmillProtocol activeProtocol = TreadmillProtocol.unknown;
  TreadmillTelemetry telemetry = const TreadmillTelemetry();
  double targetSpeedKmh = 2.0;
  SpeedRange speedRange = SpeedRange.defaultRange;
  double targetInclinePercent = 0.0;
  InclineRange inclineRange = InclineRange.unsupported;
  KingSmithMode kingSmithMode = KingSmithMode.manual;
  int dailyGoalMinutes = 30;
  Map<String, DeviceProfile> deviceProfiles = {};
  DeviceProfile? get activeDeviceProfile =>
      savedDeviceId != null ? deviceProfiles[savedDeviceId] : null;
  DailyGoalProgress get dailyGoalProgress => DailyGoalProgress.compute(
        workoutHistory,
        targetMinutes: dailyGoalMinutes,
        activeSessionSeconds: telemetry.runState == TreadmillRunState.running ||
                telemetry.runState == TreadmillRunState.paused
            ? _session.totalElapsedSeconds
            : 0,
      );

  // Record Remote (15s raw RX diagnostics capture)
  bool isRecordingRemote = false;
  int remoteRecordSecondsLeft = 0;

  SpeedUnit speedUnit = SpeedUnit.kmh;
  List<GattServiceInfo> discoveredGatt = [];
  Map<String, String> readableCharacteristics = {};
  final WorkoutRunner workoutRunner = WorkoutRunner();
  List<WorkoutPlan> customWorkouts = [];
  List<WorkoutPlan> get allWorkouts => [...WorkoutPlan.builtInPlans, ...customWorkouts];
  List<WorkoutSessionRecord> workoutHistory = [];
  WorkoutHistoryStats get historyStats =>
      WorkoutHistoryStats.fromRecords(workoutHistory);
  List<BleLogEntry> logs = [];
  String? lastError;

  final Map<String, DiscoveredTreadmill> _discoveredById = {};
  final Map<String, Map<String, BluetoothCharacteristic>> _chars = {};
  final Map<String, List<int>> _lastLoggedRx = {};
  final List<StreamSubscription<List<int>>> _notifySubs = [];

  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<bool>? _isScanningSub;
  StreamSubscription<BluetoothConnectionState>? _connStateSub;

  BluetoothDevice? _activeDevice;
  String? _connectingDeviceId;
  SharedPreferences? _prefs;
  Timer? _pollTimer;
  Timer? _watchdogTimer;
  Timer? _clockTickTimer;
  Timer? _workoutTimer;
  Timer? _fitShowStartFallbackTimer;
  Timer? _fitShowPauseFallbackTimer;
  Timer? _ftmsStartFallbackTimer;
  Timer? _reconnectTimer;
  Timer? _idleReleaseTimer;
  Timer? _remoteRecordTimer;
  bool _ftmsRetriedAfterReset = false;
  bool _triedAndroidLocationFallback = false;
  DateTime? _lastRxAt;
  DateTime? _pollingStartedAt;
  bool _sawConnectedEvent = false;
  bool _hasSyncedRunningSpeed = false;
  bool _hasSyncedInitialIncline = false;
  bool _hasReceivedTelemetry = false;
  bool _isDraggingIncline = false;
  double? _lastTelemetryInclinePercent;
  DateTime? _lastUserInclineCommandAt;
  bool _userDisconnected = false;
  bool _ftmsControlGranted = false;
  bool _ftmsSupportsInclineTarget = false;
  InclineRange? _ftmsInclineRange;
  InclineRange? _fitShowInclineRange;
  bool _pendingFtmsStart = false;
  bool _fitShowSupportsPauseV11 = false;
  final WorkoutSessionTracker _session = WorkoutSessionTracker();
  bool get isSoftPaused => _session.isSoftPaused;
  bool _fitShowHardwarePauseUnsupported = false;
  int _fitShowPauseStage = 0; // 0=none, 1=tried 0x06, 2=tried 0x0A
  double? _pausedResumeSpeedKmh;
  double? _fitShowPendingTargetSpeedKmh;
  DateTime? _sessionStartedAt;
  double _sessionMaxSpeedKmh = 0;
  double _sessionSpeedSum = 0;
  int _sessionSpeedSamples = 0;
  double _sessionElevationGainMeters = 0;
  double _sessionMaxInclinePercent = 0;
  double _lastElevationDistanceMeters = 0;
  String? _sessionWorkoutName;
  bool _sessionRecorded = false;
  bool _disposed = false;
  int _activationGeneration = 0;

  List<DiscoveredTreadmill> get discoveredDevices =>
      _discoveredById.values.toList(growable: false);

  List<DiscoveredTreadmill> get filteredDevices {
    final list = showAllDevices
        ? _discoveredById.values.toList()
        : _discoveredById.values.where((d) => d.isLikelyTreadmill).toList();
    list.sort((a, b) {
      if (a.isLikelyTreadmill != b.isLikelyTreadmill) {
        return a.isLikelyTreadmill ? -1 : 1;
      }
      return b.rssi.compareTo(a.rssi);
    });
    return list;
  }

  String get adapterStateLabel => switch (adapterState) {
        BluetoothAdapterState.on => 'Powered On',
        BluetoothAdapterState.off => 'Powered Off',
        BluetoothAdapterState.unauthorized => 'Permission Denied',
        BluetoothAdapterState.unavailable => 'Unavailable',
        BluetoothAdapterState.turningOn => 'Turning On...',
        BluetoothAdapterState.turningOff => 'Turning Off...',
        BluetoothAdapterState.unknown => 'Initializing...',
      };

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    speedUnit = SpeedUnit.fromStorage(_prefs?.getString(_prefSpeedUnit));
    autoReconnect = _prefs?.getBool(_prefAutoReconnect) ?? true;
    releaseWhenIdle = _prefs?.getBool(_prefReleaseWhenIdle) ?? false;
    keepScreenAwake = _prefs?.getBool(_prefKeepScreenAwake) ?? true;
    customWorkouts = WorkoutPlan.decodeList(_prefs?.getString(_prefCustomWorkouts));
    workoutHistory = WorkoutSessionRecord.decodeList(_prefs?.getString(_prefWorkoutHistory));
    deviceProfiles = DeviceProfile.decodeMap(_prefs?.getString(_prefDeviceProfiles));
    dailyGoalMinutes = _prefs?.getInt(_prefDailyGoalMinutes) ?? 30;
    showDiagnostics = _prefs?.getBool(_prefShowDiagnostics) ?? false;
    final storedTheme = _prefs?.getString(_prefThemeMode);
    themeMode = switch (storedTheme) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
    themePreset = AppThemePreset.fromStorage(_prefs?.getString(_prefThemePreset));
    unawaited(AppIconBridge.applyThemeIcon(themePreset));
    savedDeviceId = _prefs?.getString(_prefSavedDeviceId);
    savedDeviceName = _prefs?.getString(_prefSavedDeviceName);
    _notify();

    _adapterSub = FlutterBluePlus.adapterState.listen((state) {
      adapterState = state;
      _log('INFO', 'Bluetooth state: $adapterStateLabel');
      if (state == BluetoothAdapterState.on) {
        _attemptAutoReconnect();
      }
      _notify();
    });

    _isScanningSub = FlutterBluePlus.isScanning.listen((scanning) {
      isScanning = scanning;
      _notify();
    });

    _scanSub = FlutterBluePlus.scanResults.listen((results) {
      for (final result in results) {
        final advName = result.advertisementData.advName.trim();
        final platformName = result.device.platformName.trim();
        final id = result.device.remoteId.str;
        final existing = _discoveredById[id];

        final name = advName.isNotEmpty
            ? advName
            : (platformName.isNotEmpty
                ? platformName
                : (existing?.name ?? 'Unnamed Device'));

        final services = <String>{
          ...?existing?.advertisedServices,
          ...result.advertisementData.serviceUuids
              .map((g) => normalizeBleUuid(g.str)),
        }.toList()
          ..sort();

        final likely = TreadmillDiscovery.isLikelyTreadmill(
          name: name,
          advertisedServiceUuids: services,
        );

        final entry = DiscoveredTreadmill(
          device: result.device,
          name: name,
          rssi: result.rssi,
          advertisedServices: services,
          isLikelyTreadmill: likely,
        );
        _discoveredById[id] = entry;

        if (autoReconnect &&
            !_userDisconnected &&
            !isConnected &&
            !isConnecting &&
            id == savedDeviceId) {
          _log('INFO', 'Found saved treadmill during scan; connecting...');
          unawaited(connect(entry));
        }
      }
      _notify();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelTimers();
    final device = _activeDevice;
    if (device != null) {
      unawaited(device.disconnect().catchError((_) {}));
    }
    _remoteRecordTimer?.cancel();
    _adapterSub?.cancel();
    _scanSub?.cancel();
    _isScanningSub?.cancel();
    _connStateSub?.cancel();
    _cancelNotifySubs();
    themeNotifier.dispose();
    unawaited(_setWakelockEnabled(false));
    super.dispose();
  }

  void handleAppLifecycleState(AppLifecycleState state) {
    if (!releaseWhenIdle ||
        !isConnected ||
        telemetry.runState != TreadmillRunState.idle) {
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _log('INFO', 'Released Bluetooth while idle in background');
      unawaited(disconnect());
    }
  }

  void _syncIdleReleaseTimer() {
    final shouldCountDown = releaseWhenIdle &&
        isConnected &&
        telemetry.runState == TreadmillRunState.idle;
    if (!shouldCountDown) {
      _idleReleaseTimer?.cancel();
      _idleReleaseTimer = null;
      return;
    }
    if (_idleReleaseTimer != null) return;
    _idleReleaseTimer = Timer(_idleReleaseTimeout, () {
      _idleReleaseTimer = null;
      if (releaseWhenIdle &&
          isConnected &&
          telemetry.runState == TreadmillRunState.idle) {
        _log('INFO', 'Released Bluetooth after 2m idle');
        unawaited(disconnect());
      }
    });
  }

  void _syncWakelock() {
    final shouldStayAwake = keepScreenAwake &&
        isConnected &&
        (telemetry.runState == TreadmillRunState.running ||
            telemetry.runState == TreadmillRunState.starting);
    unawaited(_setWakelockEnabled(shouldStayAwake));
  }

  Future<void> _setWakelockEnabled(bool enabled) async {
    try {
      if (enabled) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {
      // Unsupported platforms or widget tests
    }
  }

  void _syncClockTicker() {
    final shouldTick = isConnected &&
        telemetry.runState == TreadmillRunState.running &&
        !_session.isSoftPaused;
    if (!shouldTick) {
      _clockTickTimer?.cancel();
      _clockTickTimer = null;
      return;
    }
    if (_clockTickTimer != null) return;
    _clockTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final updated = _session.tick(telemetry);
      if (updated != null) {
        telemetry = updated;
        _notify();
      }
    });
  }

  void _syncWorkoutTimer() {
    final shouldRun = workoutRunner.hasActivePlan && isConnected;
    if (!shouldRun) {
      _workoutTimer?.cancel();
      _workoutTimer = null;
      return;
    }
    if (_workoutTimer != null) return;
    _workoutTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final isRunning =
          telemetry.runState == TreadmillRunState.running && !_session.isSoftPaused;
      final res = workoutRunner.tick(isBeltRunning: isRunning);
      switch (res.event) {
        case WorkoutTickEvent.none:
          if (isRunning) _notify();
        case WorkoutTickEvent.segmentChanged:
          final seg = res.newSegment!;
          HapticFeedback.mediumImpact();
          final incText = (inclineRange.isSupported && seg.inclinePercent != null)
              ? ', ${seg.inclinePercent!.toStringAsFixed(1)}%'
              : '';
          _log(
            'INFO',
            'Interval → ${seg.label} (${seg.speedKmh.toStringAsFixed(1)} km/h$incText)',
          );
          if (inclineRange.isSupported && seg.inclinePercent != null) {
            unawaited(setIncline(seg.inclinePercent!));
          }
          unawaited(setSpeed(seg.speedKmh));
          _notify();
        case WorkoutTickEvent.completed:
          HapticFeedback.heavyImpact();
          _log(
            'INFO',
            'Workout completed: ${workoutRunner.completedPlanName}; stopping treadmill',
          );
          unawaited(stop(preserveWorkoutCompletion: true));
      }
    });
  }

  Future<void> _handleMenuBarAction(String action, dynamic arg) async {
    switch (action) {
      case 'start':
        if (isConnected) await start();
      case 'pause':
        if (isConnected) await pause();
      case 'stop':
        if (isConnected) await stop();
      case 'adjustSpeed':
        if (isConnected && arg is num) {
          await adjustSpeed(arg.toDouble());
        }
    }
  }

  void _syncMenuBar() {
    if (!_enableBle) return;
    final state = telemetry.runState;
    final speedVal = state == TreadmillRunState.running
        ? telemetry.speedKmh
        : targetSpeedKmh;
    final displaySpeed = speedUnit.toDisplay(speedVal).toStringAsFixed(1);
    final canStart = isConnected &&
        activeProtocol != TreadmillProtocol.unknown &&
        state != TreadmillRunState.running &&
        state != TreadmillRunState.starting &&
        state != TreadmillRunState.stopping;
    _menuBar.updateState(
      connected: isConnected,
      deviceName: connectedDisplayName,
      runStateLabel: state.label,
      canStart: canStart,
      isRunning: state == TreadmillRunState.running,
      isPaused: state == TreadmillRunState.paused,
      speedLabel: '$displaySpeed ${speedUnit.label}',
      unitLabel: speedUnit.label,
      elapsed: telemetry.formattedElapsedTime,
    );
  }

  void _notify() {
    themeNotifier.value = (themeMode, themePreset);
    _syncWakelock();
    _syncIdleReleaseTimer();
    _syncClockTicker();
    _syncWorkoutTimer();
    _syncMenuBar();
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _log(String direction, String message) {
    logs.add(BleLogEntry(direction: direction, message: message));
    if (logs.length > _maxLogEntries) {
      logs.removeRange(0, logs.length - _maxLogEntries);
    }
  }

  void saveCustomWorkout(WorkoutPlan plan) {
    final idx = customWorkouts.indexWhere((w) => w.id == plan.id);
    if (idx >= 0) {
      customWorkouts[idx] = plan;
    } else {
      customWorkouts.add(plan);
    }
    unawaited(_prefs?.setString(_prefCustomWorkouts, WorkoutPlan.encodeList(customWorkouts)));
    _log('INFO', 'Saved workout: ${plan.name}');
    _notify();
  }

  WorkoutPlan? deleteCustomWorkout(String id) {
    final idx = customWorkouts.indexWhere((w) => w.id == id);
    if (idx < 0) return null;
    final removed = customWorkouts.removeAt(idx);
    if (workoutRunner.activePlan?.id == id) {
      workoutRunner.clear();
    }
    unawaited(_prefs?.setString(_prefCustomWorkouts, WorkoutPlan.encodeList(customWorkouts)));
    _log('INFO', 'Deleted workout: ${removed.name}');
    _notify();
    return removed;
  }

  void restoreCustomWorkout(WorkoutPlan plan, {int? index}) {
    if (customWorkouts.any((w) => w.id == plan.id)) return;
    if (index != null && index >= 0 && index <= customWorkouts.length) {
      customWorkouts.insert(index, plan);
    } else {
      customWorkouts.add(plan);
    }
    unawaited(_prefs?.setString(_prefCustomWorkouts, WorkoutPlan.encodeList(customWorkouts)));
    _log('INFO', 'Restored workout: ${plan.name}');
    _notify();
  }

  Future<void> armOrStartWorkout(WorkoutPlan plan) async {
    workoutRunner.load(plan);
    final first = plan.segments.first;
    final firstSpeed = speedRange.clamp(first.speedKmh);
    final alreadyRunning =
        isConnected && telemetry.runState == TreadmillRunState.running;
    if (!alreadyRunning || !plan.isSingleTimer) {
      targetSpeedKmh = (firstSpeed * 10.0).round() / 10.0;
    }
    if (inclineRange.isSupported && first.inclinePercent != null) {
      targetInclinePercent = inclineRange.snap(first.inclinePercent!);
    }
    _log('INFO', 'Loaded workout: ${plan.name} (${plan.formattedTotalDuration})');
    _notify();
    if (alreadyRunning && !plan.isSingleTimer) {
      if (inclineRange.isSupported && first.inclinePercent != null) {
        await setIncline(targetInclinePercent);
      }
      await setSpeed(targetSpeedKmh);
    }
  }

  Future<void> armOrStartQuickTimer(int minutes) async {
    final speed = (isConnected &&
            telemetry.runState == TreadmillRunState.running &&
            telemetry.speedKmh >= speedRange.minKmh)
        ? telemetry.speedKmh
        : targetSpeedKmh;
    await armOrStartWorkout(
      WorkoutPlan.quickTimer(minutes: minutes, speedKmh: speed),
    );
  }

  Future<void> skipWorkoutSegment() async {
    final next = workoutRunner.skipToNextSegment();
    if (next == null) return;
    targetSpeedKmh = (speedRange.clamp(next.speedKmh) * 10.0).round() / 10.0;
    if (inclineRange.isSupported && next.inclinePercent != null) {
      targetInclinePercent = inclineRange.snap(next.inclinePercent!);
    }
    _log('INFO', 'Skipped to interval: ${next.label} (${targetSpeedKmh.toStringAsFixed(1)} km/h)');
    _notify();
    if (isConnected && telemetry.runState == TreadmillRunState.running) {
      if (inclineRange.isSupported && next.inclinePercent != null) {
        await setIncline(targetInclinePercent);
      }
      await setSpeed(targetSpeedKmh);
    }
  }

  void cancelWorkout() {
    workoutRunner.clear();
    _workoutTimer?.cancel();
    _workoutTimer = null;
    _log('INFO', 'Cancelled workout timer');
    _notify();
  }

  void dismissWorkoutCompleted() {
    workoutRunner.clear();
    _notify();
  }

  void clearLogs() {
    logs.clear();
    _lastLoggedRx.clear();
    _notify();
  }

  void setShowAllDevices(bool value) {
    showAllDevices = value;
    _notify();
  }

  void setShowDiagnostics(bool value) {
    showDiagnostics = value;
    unawaited(_prefs?.setBool(_prefShowDiagnostics, value));
    _notify();
  }

  void setSpeedUnit(SpeedUnit unit) {
    speedUnit = unit;
    unawaited(_prefs?.setString(_prefSpeedUnit, unit.label));
    _notify();
  }

  void setAutoReconnect(bool value) {
    autoReconnect = value;
    unawaited(_prefs?.setBool(_prefAutoReconnect, value));
    _notify();
  }

  void setReleaseWhenIdle(bool value) {
    releaseWhenIdle = value;
    unawaited(_prefs?.setBool(_prefReleaseWhenIdle, value));
    _notify();
  }

  void setKeepScreenAwake(bool value) {
    keepScreenAwake = value;
    unawaited(_prefs?.setBool(_prefKeepScreenAwake, value));
    _notify();
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    final stored = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
    unawaited(_prefs?.setString(_prefThemeMode, stored));
    _notify();
  }

  void setThemePreset(AppThemePreset preset) {
    themePreset = preset;
    unawaited(_prefs?.setString(_prefThemePreset, preset.storageKey));
    if (_enableBle) {
      unawaited(AppIconBridge.applyThemeIcon(preset));
    }
    _notify();
  }

  void cycleThemeMode() {
    setThemeMode(switch (themeMode) {
      ThemeMode.system => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
    });
  }

  void setDailyGoalMinutes(int minutes) {
    dailyGoalMinutes = minutes.clamp(5, 360);
    unawaited(_prefs?.setInt(_prefDailyGoalMinutes, dailyGoalMinutes));
    _notify();
  }

  String? get activeDeviceId =>
      _activeDevice?.remoteId.str ?? _connectingDeviceId ?? savedDeviceId;

  String displayNameForDevice(String deviceId, String fallbackName) {
    final custom = deviceProfiles[deviceId]?.customName?.trim();
    return (custom != null && custom.isNotEmpty) ? custom : fallbackName;
  }

  String? get connectedDisplayName {
    final raw = connectedDeviceName;
    if (raw == null) return null;
    final id = activeDeviceId;
    return id != null ? displayNameForDevice(id, raw) : raw;
  }

  String? get savedDisplayName {
    final id = savedDeviceId;
    if (id == null) return savedDeviceName;
    return displayNameForDevice(id, savedDeviceName ?? 'Saved Device');
  }

  void renameDevice(String deviceId, String? newName) {
    if (deviceId.isEmpty) return;
    final trimmed = newName?.trim();
    final existing =
        deviceProfiles[deviceId] ?? DeviceProfile(deviceId: deviceId);
    final updated = (trimmed == null || trimmed.isEmpty)
        ? existing.copyWith(clearCustomName: true)
        : existing.copyWith(customName: trimmed);
    updateActiveDeviceProfile(updated);
  }

  void updateActiveDeviceProfile(DeviceProfile profile) {
    if (profile.deviceId.isEmpty) return;
    if (profile.hasOverrides) {
      deviceProfiles[profile.deviceId] = profile;
    } else {
      deviceProfiles.remove(profile.deviceId);
    }
    unawaited(
      _prefs?.setString(
        _prefDeviceProfiles,
        DeviceProfile.encodeMap(deviceProfiles),
      ),
    );
    _syncActiveInclineRange();
    _syncActiveSpeedRange();
    _log('INFO', 'Updated device profile for ${connectedDeviceName ?? profile.deviceId}');
    _notify();
  }

  void resetActiveDeviceProfile() {
    final id = savedDeviceId;
    if (id == null) return;
    deviceProfiles.remove(id);
    unawaited(
      _prefs?.setString(
        _prefDeviceProfiles,
        DeviceProfile.encodeMap(deviceProfiles),
      ),
    );
    _syncActiveInclineRange();
    _syncActiveSpeedRange();
    _log('INFO', 'Reset device profile to defaults');
    _notify();
  }

  Future<void> setKingSmithMode(KingSmithMode mode) async {
    kingSmithMode = mode;
    _notify();
    if (!isConnected || activeProtocol != TreadmillProtocol.kingSmith) return;
    await _write(
      mode == KingSmithMode.auto
          ? KingSmithProtocol.autoModeCommand()
          : KingSmithProtocol.manualModeCommand(),
      service: KingSmithProtocol.serviceUuid,
      charUuid: KingSmithProtocol.writeUuid,
      label: mode == KingSmithMode.auto ? 'KingSmith Auto Mode' : 'KingSmith Manual Mode',
    );
  }

  Future<void> startRemoteRecording({
    void Function(String report)? onComplete,
  }) async {
    if (isRecordingRemote) return;
    _lastLoggedRx.clear();
    isRecordingRemote = true;
    remoteRecordSecondsLeft = 15;
    _log(
      'INFO',
      'REMOTE CAPTURE STARTED (15s) — press Start, Speed+, Speed-, Stop on your remote',
    );
    _notify();

    _remoteRecordTimer?.cancel();
    _remoteRecordTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      remoteRecordSecondsLeft--;
      if (remoteRecordSecondsLeft <= 0) {
        timer.cancel();
        _remoteRecordTimer = null;
        isRecordingRemote = false;
        remoteRecordSecondsLeft = 0;
        _log('INFO', 'REMOTE CAPTURE COMPLETE');
        final report = buildDiagnosticsReport();
        unawaited(Clipboard.setData(ClipboardData(text: report)));
        onComplete?.call(report);
      }
      _notify();
    });
  }

  void _resetSessionRecordTracking() {
    _sessionStartedAt = null;
    _sessionMaxSpeedKmh = 0;
    _sessionSpeedSum = 0;
    _sessionSpeedSamples = 0;
    _sessionElevationGainMeters = 0;
    _sessionMaxInclinePercent = 0;
    _lastElevationDistanceMeters = 0;
    _sessionWorkoutName = null;
    _sessionRecorded = false;
  }

  SpeedRange _effectiveSpeedRange() {
    var effective = _hardwareSpeedRange;
    if (activeDeviceProfile?.hardwareReportsMph == true) {
      effective = SpeedRange.safe(
        minKmh: effective.minKmh * _kmPerMile,
        maxKmh: effective.maxKmh * _kmPerMile,
        incrementKmh: effective.incrementKmh * _kmPerMile,
      );
    }
    final customMax = activeDeviceProfile?.customMaxSpeedKmh;
    if (customMax != null && customMax > effective.minKmh) {
      effective = SpeedRange.safe(
        minKmh: effective.minKmh,
        maxKmh: customMax,
        incrementKmh: effective.incrementKmh,
      );
    }
    return effective;
  }

  SpeedRange _hardwareCommandSpeedRange() {
    if (activeDeviceProfile?.hardwareReportsMph == true) {
      return SpeedRange.safe(
        minKmh: speedRange.minKmh / _kmPerMile,
        maxKmh: speedRange.maxKmh / _kmPerMile,
        incrementKmh: speedRange.incrementKmh / _kmPerMile,
      );
    }
    return speedRange;
  }

  void _syncActiveSpeedRange() {
    speedRange = _effectiveSpeedRange();
    targetSpeedKmh = speedRange.clamp(targetSpeedKmh);
  }

  void _syncActiveInclineRange() {
    if (activeDeviceProfile?.disableIncline == true) {
      inclineRange = InclineRange.unsupported;
      targetInclinePercent = 0.0;
      return;
    }
    if (activeProtocol == TreadmillProtocol.ftms) {
      inclineRange = (_ftmsSupportsInclineTarget && _ftmsInclineRange != null)
          ? _ftmsInclineRange!
          : InclineRange.unsupported;
    } else if (activeProtocol == TreadmillProtocol.fitShow ||
        activeProtocol == TreadmillProtocol.serialFfe0 ||
        activeProtocol == TreadmillProtocol.sole) {
      inclineRange = _fitShowInclineRange ?? InclineRange.unsupported;
    } else if (activeProtocol == TreadmillProtocol.domyos) {
      inclineRange = const InclineRange(
        minPercent: 0,
        maxPercent: 10,
        incrementPercent: 1.0,
      );
    } else {
      inclineRange = InclineRange.unsupported;
    }
    targetInclinePercent =
        inclineRange.isSupported ? inclineRange.snap(targetInclinePercent) : 0.0;
    if (inclineRange.isSupported) {
      _syncTargetInclineFromTelemetry();
    }
  }

  void _recordCurrentSessionIfEligible({required bool completedPlan}) {
    final duration = _session.totalElapsedSeconds;
    if (_sessionRecorded || duration < 10) return;

    final avgSpeed = _sessionSpeedSamples > 0
        ? _sessionSpeedSum / _sessionSpeedSamples
        : (_session.totalDistanceMeters > 0
            ? (_session.totalDistanceMeters / 1000.0) / (duration / 3600.0)
            : 0.0);
    final distanceMeters = _session.totalDistanceMeters > 0
        ? _session.totalDistanceMeters
        : (avgSpeed > 0 ? (avgSpeed * 1000.0 / 3600.0) * duration : 0.0);
    final now = DateTime.now();
    final startedAt =
        _sessionStartedAt ?? now.subtract(Duration(seconds: duration));
    final record = WorkoutSessionRecord(
      id: 'walk_${now.microsecondsSinceEpoch}',
      startedAt: startedAt,
      endedAt: now,
      durationSeconds: duration,
      distanceMeters: distanceMeters,
      calories: _session.totalCalories,
      avgSpeedKmh: avgSpeed,
      maxSpeedKmh: _sessionMaxSpeedKmh > avgSpeed ? _sessionMaxSpeedKmh : avgSpeed,
      workoutName: _sessionWorkoutName ??
          workoutRunner.completedPlanName ??
          workoutRunner.activePlan?.name ??
          'Free Walk',
      completedPlan: completedPlan,
      elevationGainMeters: _sessionElevationGainMeters,
      maxInclinePercent: _sessionMaxInclinePercent,
    );
    _sessionRecorded = true;
    workoutHistory.insert(0, record);
    if (workoutHistory.length > _maxHistoryEntries) {
      workoutHistory.removeRange(_maxHistoryEntries, workoutHistory.length);
    }
    unawaited(
      _prefs?.setString(
        _prefWorkoutHistory,
        WorkoutSessionRecord.encodeList(workoutHistory),
      ),
    );
    _log(
      'INFO',
      'Saved workout to history (${WorkoutRunner.formatDuration(duration)})',
    );
  }

  WorkoutSessionRecord? deleteHistoryEntry(String id) {
    final idx = workoutHistory.indexWhere((r) => r.id == id);
    if (idx < 0) return null;
    final removed = workoutHistory.removeAt(idx);
    unawaited(
      _prefs?.setString(
        _prefWorkoutHistory,
        WorkoutSessionRecord.encodeList(workoutHistory),
      ),
    );
    _notify();
    return removed;
  }

  void restoreHistoryEntry(WorkoutSessionRecord record, {int? index}) {
    if (workoutHistory.any((r) => r.id == record.id)) return;
    if (index != null && index >= 0 && index <= workoutHistory.length) {
      workoutHistory.insert(index, record);
    } else {
      workoutHistory.insert(0, record);
      workoutHistory.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    }
    if (workoutHistory.length > _maxHistoryEntries) {
      workoutHistory.removeRange(_maxHistoryEntries, workoutHistory.length);
    }
    unawaited(
      _prefs?.setString(
        _prefWorkoutHistory,
        WorkoutSessionRecord.encodeList(workoutHistory),
      ),
    );
    _notify();
  }

  void clearHistory() {
    workoutHistory.clear();
    unawaited(_prefs?.remove(_prefWorkoutHistory));
    _log('INFO', 'Cleared workout history');
    _notify();
  }

  String exportHistoryCsv() => WorkoutSessionRecord.toCsv(workoutHistory);

  String formatHistory(
    WorkoutExportFormat format, {
    List<WorkoutSessionRecord>? records,
  }) =>
      WorkoutExport.formatRecords(records ?? workoutHistory, format);

  Future<void> copyHistoryToClipboard(
    WorkoutExportFormat format, {
    List<WorkoutSessionRecord>? records,
  }) async {
    await Clipboard.setData(
      ClipboardData(text: formatHistory(format, records: records)),
    );
    _log('INFO', 'Copied workout history ${format.extension.toUpperCase()} to clipboard');
    _notify();
  }

  Future<void> copyHistoryCsvToClipboard() async {
    await copyHistoryToClipboard(WorkoutExportFormat.csv);
  }

  ({int added, int skipped, bool valid}) importHistoryFromJson(String rawJson) {
    final parsed = WorkoutExport.parseBackupJson(rawJson);
    if (parsed == null) {
      return (added: 0, skipped: 0, valid: false);
    }
    final result = WorkoutExport.mergeRecords(
      existing: workoutHistory,
      incoming: parsed,
      maxEntries: _maxHistoryEntries,
    );
    workoutHistory = result.merged;
    unawaited(
      _prefs?.setString(
        _prefWorkoutHistory,
        WorkoutSessionRecord.encodeList(workoutHistory),
      ),
    );
    _log(
      'INFO',
      'Imported ${result.added} walk(s) (${result.skipped} duplicate(s) skipped)',
    );
    _notify();
    return (added: result.added, skipped: result.skipped, valid: true);
  }

  /// Seeds controller state for widget tests and screenshot generation only.
  @visibleForTesting
  void seedPreviewState({
    String? deviceId,
    String deviceName = 'FS-C3FD07',
    TreadmillProtocol protocol = TreadmillProtocol.fitShow,
    List<TreadmillProtocol>? protocols,
    TreadmillTelemetry? previewTelemetry,
    double? targetSpeed,
    SpeedRange? previewSpeedRange,
    InclineRange? previewInclineRange,
    double? targetIncline,
    WorkoutPlan? activePlan,
    int fastForwardSeconds = 0,
    List<WorkoutSessionRecord>? previewHistory,
    bool connected = true,
  }) {
    _cancelTimers();
    isConnected = connected;
    isConnecting = false;
    isReconnecting = false;
    if (deviceId != null) {
      savedDeviceId = deviceId;
      savedDeviceName = deviceName;
    }
    connectedDeviceName = connected ? deviceName : null;
    availableProtocols =
        protocols ?? [protocol, if (protocol != TreadmillProtocol.ftms) TreadmillProtocol.ftms];
    activeProtocol = protocol;
    _hardwareSpeedRange = previewSpeedRange ??
        const SpeedRange(minKmh: 1.0, maxKmh: 6.0, incrementKmh: 0.1);
    inclineRange = previewInclineRange ?? InclineRange.unsupported;
    _syncActiveSpeedRange();
    targetSpeedKmh = speedRange.clamp(targetSpeed ?? 3.2);
    targetInclinePercent = inclineRange.isSupported
        ? inclineRange.snap(targetIncline ?? 0.0)
        : 0.0;
    _session.reset();
    _resetSessionRecordTracking();
    _hasSyncedRunningSpeed = false;
    _hasSyncedInitialIncline = previewTelemetry != null;
    _hasReceivedTelemetry = previewTelemetry != null;
    _isDraggingIncline = false;
    _lastTelemetryInclinePercent = previewTelemetry?.inclinePercent;
    _lastUserInclineCommandAt = null;

    if (activePlan != null) {
      workoutRunner.load(activePlan);
      if (fastForwardSeconds > 0) {
        workoutRunner.fastForward(fastForwardSeconds);
      }
      if (!activePlan.isSingleTimer &&
          workoutRunner.currentSegment != null &&
          targetSpeed == null) {
        targetSpeedKmh = speedRange.clamp(workoutRunner.currentSegment!.speedKmh);
      }
      if (inclineRange.isSupported &&
          workoutRunner.currentSegment?.inclinePercent != null &&
          targetIncline == null) {
        targetInclinePercent =
            inclineRange.snap(workoutRunner.currentSegment!.inclinePercent!);
      }
    } else {
      workoutRunner.clear();
    }

    if (previewTelemetry != null) {
      telemetry = _session.applyTelemetry(previewTelemetry);
    } else {
      telemetry = const TreadmillTelemetry();
    }

    if (previewHistory != null) {
      workoutHistory = List<WorkoutSessionRecord>.from(previewHistory);
    }

    lastError = null;
    _notify();
  }

  @visibleForTesting
  void handleCharacteristicValueForTest(
    String service,
    String charUuid,
    List<int> data,
  ) =>
      _handleValue(service, charUuid, data);

  Future<void> forgetSavedDevice() async {
    savedDeviceId = null;
    savedDeviceName = null;
    await _prefs?.remove(_prefSavedDeviceId);
    await _prefs?.remove(_prefSavedDeviceName);
    _log('INFO', 'Forgot saved device');
    _notify();
  }

  Future<bool> _ensurePermissions() async {
    if (!Platform.isAndroid) return true;
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();

    final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? false;
    final connectOk = statuses[Permission.bluetoothConnect]?.isGranted ?? false;
    if (!scanOk || !connectOk) {
      lastError = 'Bluetooth permissions are required to scan and connect.';
      _log('ERR', 'Android Bluetooth permission denied');
      _notify();
      return false;
    }
    return true;
  }

  Future<void> startScan() async {
    if (!await _ensurePermissions()) return;
    if (adapterState != BluetoothAdapterState.on) {
      lastError = 'Bluetooth is $adapterStateLabel';
      _log('ERR', 'Cannot scan: Bluetooth is $adapterStateLabel');
      _notify();
      return;
    }
    lastError = null;
    _discoveredById.clear();
    _notify();
    _log('INFO', 'Started BLE scan');
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 15));
      _triedAndroidLocationFallback = false;
    } catch (e) {
      final errText = e.toString().toLowerCase();
      if (Platform.isAndroid &&
          !_triedAndroidLocationFallback &&
          errText.contains('location')) {
        _triedAndroidLocationFallback = true;
        final status = await Permission.locationWhenInUse.request();
        if (status.isGranted) {
          _log('INFO', 'Granted Android location permission; retrying BLE scan');
          await startScan();
          return;
        }
        lastError =
            'Android 11 and older require Location permission for Bluetooth scanning.';
      } else {
        lastError = 'Scan error: $e';
      }
      _log('ERR', 'Scan error: $e');
      _notify();
    }
  }

  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
      _log('INFO', 'Stopped BLE scan');
    } catch (_) {}
  }

  Future<void> connect(DiscoveredTreadmill target) async {
    if (!await _ensurePermissions()) return;
    await stopScan();
    lastError = null;
    _userDisconnected = false;
    _sawConnectedEvent = false;
    _hasSyncedRunningSpeed = false;
    isReconnecting = false;
    reconnectAttempt = 0;
    reconnectingDeviceName = null;
    isConnecting = true;
    _connectingDeviceId = target.id;
    connectedDeviceName = target.name;
    _activeDevice = target.device;
    _notify();

    await _connStateSub?.cancel();
    _connStateSub = target.device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.connected) {
        _sawConnectedEvent = true;
        return;
      }
      if (state == BluetoothConnectionState.disconnected &&
          _sawConnectedEvent &&
          isConnected) {
        _log('INFO', 'Unexpected disconnect');
        _handleUnexpectedDisconnect(reason: 'Connection lost — reconnecting...');
      }
    });

    _log('INFO', 'Connecting to ${target.name} (${target.id})');
    try {
      await target.device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 12),
      );
      if (_disposed || _userDisconnected) return;
      _sawConnectedEvent = true;
      await _onConnected(target.device, target.name);
    } catch (e) {
      lastError = 'Connection failed: $e';
      _log('ERR', 'Failed to connect: $e');
      _resetConnectionState();
    }
  }

  Future<void> _onConnected(BluetoothDevice device, String fallbackName) async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    isConnecting = false;
    isReconnecting = false;
    reconnectAttempt = 0;
    reconnectingDeviceName = null;
    isConnected = true;
    lastError = null;
    _lastRxAt = DateTime.now();
    _pollingStartedAt = null;
    _hasSyncedRunningSpeed = false;
    _hasSyncedInitialIncline = false;
    _hasReceivedTelemetry = false;
    _isDraggingIncline = false;
    _lastTelemetryInclinePercent = null;
    _lastUserInclineCommandAt = null;
    final name = device.platformName.trim().isNotEmpty
        ? device.platformName.trim()
        : fallbackName;
    connectedDeviceName = name;
    _connectingDeviceId = null;
    savedDeviceId = device.remoteId.str;
    savedDeviceName = name;
    unawaited(_prefs?.setString(_prefSavedDeviceId, savedDeviceId!));
    unawaited(_prefs?.setString(_prefSavedDeviceName, savedDeviceName!));

    _chars.clear();
    discoveredGatt = [];
    readableCharacteristics = {};
    _lastLoggedRx.clear();
    telemetry = const TreadmillTelemetry();
    _log('INFO', 'Connected to $name. Discovering services...');
    _notify();

    try {
      final services = await device.discoverServices();
      final gattList = <GattServiceInfo>[];
      for (final svc in services) {
        final sUuid = normalizeBleUuid(svc.uuid.str);
        final charMap = _chars.putIfAbsent(sUuid, () => {});
        final charInfos = <GattCharacteristicInfo>[];
        for (final ch in svc.characteristics) {
          final cUuid = normalizeBleUuid(ch.uuid.str);
          charMap[cUuid] = ch;
          charInfos.add(GattCharacteristicInfo(
            uuid: cUuid,
            properties: _propertyNames(ch.properties),
          ));
        }
        gattList.add(GattServiceInfo(uuid: sUuid, characteristics: charInfos));
      }
      discoveredGatt = gattList;
      _log(
        'INFO',
        'Discovered ${services.length} service(s): ${gattList.map((s) => s.uuid).join(', ')}',
      );
      await _detectProtocols();
    } catch (e) {
      lastError = 'Service discovery failed: $e';
      _log('ERR', 'Service discovery error: $e');
      _notify();
    }
  }

  Future<void> stopAndDisconnect() async {
    if (isConnected) {
      await stop();
      await Future<void>.delayed(const Duration(milliseconds: 350));
    }
    await disconnect();
  }

  void cancelReconnect() {
    _userDisconnected = true;
    unawaited(stopScan());
    _log('INFO', 'Cancelled auto-reconnect');
    _resetConnectionState();
  }

  Future<void> disconnect() async {
    _recordCurrentSessionIfEligible(completedPlan: false);
    _userDisconnected = true;
    _cancelTimers();
    await _cancelNotifySubs();
    final device = _activeDevice;
    if (device != null) {
      _log('INFO', 'Disconnecting from ${connectedDeviceName ?? device.remoteId.str}');
      try {
        await device.disconnect();
      } catch (_) {}
    }
    _resetConnectionState();
  }

  void _handleUnexpectedDisconnect({String? reason}) {
    final device = _activeDevice;
    if (!autoReconnect || _userDisconnected || device == null) {
      _resetConnectionState();
      return;
    }
    if (isReconnecting) return;

    _activationGeneration++;
    _pollTimer?.cancel();
    _pollTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _clockTickTimer?.cancel();
    _clockTickTimer = null;
    _workoutTimer?.cancel();
    _workoutTimer = null;
    _fitShowStartFallbackTimer?.cancel();
    _fitShowStartFallbackTimer = null;
    _fitShowPauseFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer = null;
    _ftmsStartFallbackTimer?.cancel();
    _ftmsStartFallbackTimer = null;
    _idleReleaseTimer?.cancel();
    _idleReleaseTimer = null;
    unawaited(_cancelNotifySubs());

    isConnected = false;
    isConnecting = false;
    isReconnecting = true;
    reconnectAttempt = 0;
    reconnectingDeviceName = connectedDisplayName ?? savedDisplayName ?? 'Treadmill';
    if (reason != null) {
      lastError = reason;
    }
    _notify();
    _scheduleNextReconnectAttempt();
  }

  void _scheduleNextReconnectAttempt() {
    if (_disposed || _userDisconnected || !isReconnecting || !autoReconnect) {
      return;
    }
    if (reconnectAttempt >= _reconnectDelaysSec.length) {
      _log('ERR', 'Auto-reconnect exhausted after $reconnectAttempt attempts');
      lastError = 'Could not reconnect to treadmill. Tap Scan to retry.';
      _resetConnectionState();
      return;
    }
    final delaySec = _reconnectDelaysSec[reconnectAttempt];
    reconnectAttempt++;
    _log(
      'INFO',
      'Reconnect attempt $reconnectAttempt/$maxReconnectAttempts in ${delaySec}s...',
    );
    _notify();

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delaySec), () async {
      if (_disposed || _userDisconnected || !isReconnecting) return;
      final device = _activeDevice;
      if (device == null || adapterState != BluetoothAdapterState.on) {
        _scheduleNextReconnectAttempt();
        return;
      }

      try {
        _sawConnectedEvent = false;
        await device.connect(
          license: License.nonprofit,
          timeout: const Duration(seconds: 8),
        );
        if (_disposed || _userDisconnected) return;
        _sawConnectedEvent = true;
        await _onConnected(device, reconnectingDeviceName ?? 'Treadmill');
      } catch (e) {
        _log('ERR', 'Direct reconnect #$reconnectAttempt failed: $e');
        if (savedDeviceId != null) {
          try {
            await FlutterBluePlus.startScan(timeout: const Duration(seconds: 6));
          } catch (_) {}
        }
        _scheduleNextReconnectAttempt();
      }
    });
  }

  void _attemptAutoReconnect() {
    if (!autoReconnect ||
        isConnected ||
        isConnecting ||
        isReconnecting ||
        _userDisconnected ||
        savedDeviceId == null ||
        adapterState != BluetoothAdapterState.on) {
      return;
    }
    _log('INFO', 'Auto-reconnect: scanning for ${savedDeviceName ?? savedDeviceId}');
    unawaited(startScan());
  }

  void _resetConnectionState() {
    _activationGeneration++;
    _cancelTimers();
    unawaited(_cancelNotifySubs());
    isConnected = false;
    isConnecting = false;
    isReconnecting = false;
    reconnectAttempt = 0;
    reconnectingDeviceName = null;
    connectedDeviceName = null;
    _connectingDeviceId = null;
    _activeDevice = null;
    _sawConnectedEvent = false;
    _hasSyncedRunningSpeed = false;
    _hasSyncedInitialIncline = false;
    _hasReceivedTelemetry = false;
    _isDraggingIncline = false;
    _lastTelemetryInclinePercent = null;
    _lastUserInclineCommandAt = null;
    _lastRxAt = null;
    _pollingStartedAt = null;
    availableProtocols = [];
    activeProtocol = TreadmillProtocol.unknown;
    _chars.clear();
    discoveredGatt = [];
    readableCharacteristics = {};
    _lastLoggedRx.clear();
    telemetry = const TreadmillTelemetry();
    _hardwareSpeedRange = SpeedRange.defaultRange;
    speedRange = SpeedRange.defaultRange;
    inclineRange = InclineRange.unsupported;
    targetInclinePercent = 0.0;
    _ftmsControlGranted = false;
    _ftmsRetriedAfterReset = false;
    _ftmsSupportsInclineTarget = false;
    _ftmsInclineRange = null;
    _fitShowInclineRange = null;
    _pendingFtmsStart = false;
    _fitShowSupportsPauseV11 = false;
    _session.reset();
    _resetSessionRecordTracking();
    workoutRunner.clear();
    _fitShowHardwarePauseUnsupported = false;
    _fitShowPauseStage = 0;
    _pausedResumeSpeedKmh = null;
    _fitShowPendingTargetSpeedKmh = null;
    _notify();
  }

  void _cancelTimers() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _clockTickTimer?.cancel();
    _clockTickTimer = null;
    _workoutTimer?.cancel();
    _workoutTimer = null;
    _fitShowStartFallbackTimer?.cancel();
    _fitShowStartFallbackTimer = null;
    _fitShowPauseFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer = null;
    _ftmsStartFallbackTimer?.cancel();
    _ftmsStartFallbackTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _idleReleaseTimer?.cancel();
    _idleReleaseTimer = null;
  }

  Future<void> _cancelNotifySubs() async {
    for (final sub in _notifySubs) {
      await sub.cancel();
    }
    _notifySubs.clear();
  }

  Future<void> selectProtocol(
    TreadmillProtocol proto, {
    bool persist = true,
  }) async {
    if (proto == activeProtocol) return;
    _activationGeneration++;
    _cancelTimers();
    await _cancelNotifySubs();
    _ftmsControlGranted = false;
    _pendingFtmsStart = false;
    _fitShowSupportsPauseV11 = false;
    _session.reset();
    _fitShowHardwarePauseUnsupported = false;
    _fitShowPauseStage = 0;
    _pausedResumeSpeedKmh = null;
    _fitShowPendingTargetSpeedKmh = null;
    _hasSyncedRunningSpeed = false;
    _hasSyncedInitialIncline = false;
    _hasReceivedTelemetry = false;
    _isDraggingIncline = false;
    _lastTelemetryInclinePercent = null;
    _lastUserInclineCommandAt = null;
    activeProtocol = proto;
    lastError = null;
    if (persist && savedDeviceId != null && proto != TreadmillProtocol.unknown) {
      final existing =
          deviceProfiles[savedDeviceId!] ?? DeviceProfile(deviceId: savedDeviceId!);
      deviceProfiles[savedDeviceId!] = existing.copyWith(preferredProtocol: proto);
      unawaited(
        _prefs?.setString(
          _prefDeviceProfiles,
          DeviceProfile.encodeMap(deviceProfiles),
        ),
      );
    }
    _syncActiveInclineRange();
    _syncActiveSpeedRange();
    _log('INFO', 'Switched active protocol to ${proto.displayName}');
    _notify();
    await _activateProtocol(proto);
  }

  Future<void> _detectProtocols() async {
    final servicesMap = <String, Set<String>>{};
    _chars.forEach((svc, map) {
      servicesMap[svc] = map.keys.toSet();
    });

    final profile = activeDeviceProfile;
    final found = ProtocolRegistry.detectProtocols(
      deviceName: connectedDeviceName ?? '',
      servicesAndChars: servicesMap,
      preferredProtocol: profile?.preferredProtocol,
    );

    // Read FTMS speed/incline ranges & features up front when available
    await _readIfReadable(FtmsProtocol.serviceUuid, FtmsProtocol.speedRangeUuid);
    await _readIfReadable(FtmsProtocol.serviceUuid, FtmsProtocol.inclineRangeUuid);
    await _readIfReadable(FtmsProtocol.serviceUuid, FtmsProtocol.featureUuid);
    await _readIfReadable('180A', '2A29');
    await _readIfReadable('180A', '2A24');
    await _readIfReadable('180A', '2A25');

    availableProtocols = found;
    activeProtocol = found.isNotEmpty ? found.first : TreadmillProtocol.unknown;
    _syncActiveInclineRange();
    _syncActiveSpeedRange();
    _log(
      'INFO',
      'Detected protocols: ${found.isEmpty ? 'None' : found.map((p) => p.shortName).join(', ')}; using ${activeProtocol.shortName}',
    );
    _notify();
    await _activateProtocol(activeProtocol);
  }

  Future<void> _readIfReadable(String service, String charUuid) async {
    final ch = _chars[service]?[charUuid];
    if (ch == null || !ch.properties.read) return;
    try {
      final data = await ch.read();
      _handleValue(service, charUuid, data);
    } catch (e) {
      _log('ERR', 'Read $service/$charUuid failed: $e');
    }
  }

  Future<void> _subscribe(String service, String charUuid) async {
    final ch = _chars[service]?[charUuid];
    if (ch == null || (!ch.properties.notify && !ch.properties.indicate)) {
      return;
    }
    try {
      final sub = ch.onValueReceived.listen(
        (data) => _handleValue(service, charUuid, data),
      );
      _notifySubs.add(sub);
      await ch.setNotifyValue(true);
      _log('INFO', 'Notifications enabled on $charUuid');
    } catch (e) {
      _log('ERR', 'Notify error on $charUuid: $e');
    }
  }

  Future<void> _activateProtocol(TreadmillProtocol proto) async {
    final gen = _activationGeneration;
    _pollTimer?.cancel();
    _pollTimer = null;

    switch (proto) {
      case TreadmillProtocol.fitShow:
        await _subscribe(FitShowProtocol.serviceUuid, FitShowProtocol.notifyUuid);
        if (gen != _activationGeneration || !isConnected) return;
        final initSequence = <(List<int>, String)>[
          (FitShowProtocol.initUserCommand(), 'FitShow Init User'),
          (FitShowProtocol.infoModelCommand(), 'FitShow Init Model'),
          (FitShowProtocol.infoSpeedCommand(), 'FitShow Query Speed Range'),
          (FitShowProtocol.infoInclineCommand(), 'FitShow Query Incline/Pause'),
        ];
        for (final (bytes, label) in initSequence) {
          if (gen != _activationGeneration || !isConnected) return;
          await _write(
            bytes,
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: label,
          );
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        if (gen != _activationGeneration || !isConnected) return;
        _log('INFO', 'Started FitShow polling (0.5s)');
        _pollingStartedAt = DateTime.now();
        _lastRxAt = DateTime.now();
        _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (!isConnected || activeProtocol != TreadmillProtocol.fitShow) return;
          if (_checkWatchdog()) return;
          unawaited(_write(
            FitShowProtocol.statusPollCommand(),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Poll',
            logTx: false,
          ));
        });

      case TreadmillProtocol.ftms:
        await _subscribe(FtmsProtocol.serviceUuid, FtmsProtocol.treadmillDataUuid);
        await _subscribe(FtmsProtocol.serviceUuid, FtmsProtocol.machineStatusUuid);
        await _subscribe(FtmsProtocol.serviceUuid, FtmsProtocol.controlPointUuid);
        if (gen != _activationGeneration || !isConnected) return;
        _pollingStartedAt = DateTime.now();
        _lastRxAt = DateTime.now();
        _watchdogTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!isConnected ||
              activeProtocol != TreadmillProtocol.ftms ||
              telemetry.runState != TreadmillRunState.running) {
            return;
          }
          _checkWatchdog(timeout: _passiveWatchdogTimeout);
        });
        await _write(
          FtmsProtocol.requestControlCommand(),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Request Control',
        );

      case TreadmillProtocol.kingSmith:
        await _subscribe(KingSmithProtocol.serviceUuid, KingSmithProtocol.notifyUuid);
        if (gen != _activationGeneration || !isConnected) return;
        _log('INFO', 'Started KingSmith polling (1.0s)');
        _pollingStartedAt = DateTime.now();
        _lastRxAt = DateTime.now();
        _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!isConnected || activeProtocol != TreadmillProtocol.kingSmith) return;
          if (_checkWatchdog()) return;
          unawaited(_write(
            KingSmithProtocol.queryStatusCommand(),
            service: KingSmithProtocol.serviceUuid,
            charUuid: KingSmithProtocol.writeUuid,
            label: 'KingSmith Poll',
            logTx: false,
          ));
        });

      case TreadmillProtocol.serialFfe0:
        await _subscribe(
          SerialFfe0Protocol.serviceUuid,
          SerialFfe0Protocol.notifyUuid,
        );
        if (gen != _activationGeneration || !isConnected) return;
        final writeChar = _chars[SerialFfe0Protocol.serviceUuid]
                    ?[SerialFfe0Protocol.altWriteUuid] !=
                null
            ? SerialFfe0Protocol.altWriteUuid
            : SerialFfe0Protocol.writeUuid;
        for (final (bytes, label) in <(List<int>, String)>[
          (SerialFfe0Protocol.initUserCommand(), 'Serial Init User'),
          (SerialFfe0Protocol.infoModelCommand(), 'Serial Init Model'),
          (SerialFfe0Protocol.infoSpeedCommand(), 'Serial Query Speed'),
          (SerialFfe0Protocol.infoInclineCommand(), 'Serial Query Incline'),
        ]) {
          if (gen != _activationGeneration || !isConnected) return;
          await _write(
            bytes,
            service: SerialFfe0Protocol.serviceUuid,
            charUuid: writeChar,
            label: label,
          );
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
        if (gen != _activationGeneration || !isConnected) return;
        _pollingStartedAt = DateTime.now();
        _lastRxAt = DateTime.now();
        _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (!isConnected || activeProtocol != TreadmillProtocol.serialFfe0) return;
          if (_checkWatchdog()) return;
          unawaited(_write(
            SerialFfe0Protocol.statusPollCommand(),
            service: SerialFfe0Protocol.serviceUuid,
            charUuid: writeChar,
            label: 'Serial Poll',
            logTx: false,
          ));
        });

      case TreadmillProtocol.sole:
        await _subscribe(SoleProtocol.serviceUuid, SoleProtocol.notifyUuid);
        if (gen != _activationGeneration || !isConnected) return;
        await _write(
          SoleProtocol.deviceInfoCommand(),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole DeviceInfo',
        );
        _pollingStartedAt = DateTime.now();
        _lastRxAt = DateTime.now();
        _watchdogTimer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!isConnected ||
              activeProtocol != TreadmillProtocol.sole ||
              telemetry.runState != TreadmillRunState.running) {
            return;
          }
          _checkWatchdog(timeout: _passiveWatchdogTimeout);
        });

      case TreadmillProtocol.domyos:
        await _subscribe(DomyosProtocol.serviceUuid, DomyosProtocol.notifyUuid);
        if (gen != _activationGeneration || !isConnected) return;
        await _write(
          DomyosProtocol.initCommand(),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Init',
        );
        _pollingStartedAt = DateTime.now();
        _lastRxAt = DateTime.now();
        _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (!isConnected || activeProtocol != TreadmillProtocol.domyos) return;
          if (_checkWatchdog()) return;
          unawaited(_write(
            DomyosProtocol.pollCommand(),
            service: DomyosProtocol.serviceUuid,
            charUuid: DomyosProtocol.writeUuid,
            label: 'Domyos Poll',
            logTx: false,
          ));
        });

      case TreadmillProtocol.unknown:
        _log('INFO', 'No known protocol matched. Use BLE Inspector to copy diagnostics.');
    }
    _notify();
  }

  // MARK: - Controls

  Future<void> start() async {
    if (!isConnected) return;
    lastError = null;
    final gen = _activationGeneration;

    final wasSoftPaused = _session.isSoftPaused;
    if (wasSoftPaused) {
      _session.beginResume();
      if (_pausedResumeSpeedKmh != null) {
        targetSpeedKmh = speedRange.clamp(_pausedResumeSpeedKmh!);
        _pausedResumeSpeedKmh = null;
      }
    } else if (workoutRunner.hasActivePlan &&
        workoutRunner.currentSegment != null &&
        !workoutRunner.activePlan!.isSingleTimer) {
      final seg = workoutRunner.currentSegment!;
      targetSpeedKmh = (speedRange.clamp(seg.speedKmh) * 10.0).round() / 10.0;
      if (inclineRange.isSupported && seg.inclinePercent != null) {
        targetInclinePercent = inclineRange.snap(seg.inclinePercent!);
      }
    }

    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        _fitShowPauseFallbackTimer?.cancel();
        _fitShowPauseFallbackTimer = null;
        _fitShowPauseStage = 0;
        final shouldResume = !wasSoftPaused &&
            telemetry.runState == TreadmillRunState.paused &&
            _fitShowSupportsPauseV11;
        _fitShowStartFallbackTimer?.cancel();
        final requestedSpeed = targetSpeedKmh;
        final requestedHwSpeed = _toHardwareSpeed(requestedSpeed);
        final requestedHwRange = _hardwareCommandSpeedRange();
        final requestedIncline =
            inclineRange.isSupported ? targetInclinePercent.round() : 0;
        _fitShowPendingTargetSpeedKmh = requestedSpeed;
        telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
        _notify();

        if (shouldResume) {
          await _write(
            FitShowProtocol.resumeV11Command(),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Resume',
          );
        } else {
          await _write(
            FitShowProtocol.startCommand(),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Start',
          );
          await Future<void>.delayed(const Duration(milliseconds: 200));
          if (_disposed ||
              gen != _activationGeneration ||
              !isConnected ||
              activeProtocol != TreadmillProtocol.fitShow ||
              telemetry.runState != TreadmillRunState.starting) {
            return;
          }
          await _write(
            FitShowProtocol.setTargetSpeedCommand(
              requestedHwSpeed,
              incline: requestedIncline,
              range: requestedHwRange,
            ),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Run ${requestedSpeed.toStringAsFixed(1)} km/h',
          );
          _fitShowStartFallbackTimer = Timer(const Duration(milliseconds: 2500), () {
            if (_disposed ||
                gen != _activationGeneration ||
                !isConnected ||
                activeProtocol != TreadmillProtocol.fitShow ||
                telemetry.runState != TreadmillRunState.starting) {
              return;
            }
            _log('INFO', 'Still in START state after 2.5s; trying Resume (0x53 0x09)');
            unawaited(_write(
              FitShowProtocol.resumeV11Command(),
              service: FitShowProtocol.serviceUuid,
              charUuid: FitShowProtocol.writeUuid,
              label: 'FitShow Start Fallback',
            ));
          });
        }

      case TreadmillProtocol.ftms:
        if (_ftmsControlGranted) {
          await _sendFtmsStartSequence();
        } else {
          _pendingFtmsStart = true;
          await _write(
            FtmsProtocol.requestControlCommand(),
            service: FtmsProtocol.serviceUuid,
            charUuid: FtmsProtocol.controlPointUuid,
            label: 'FTMS Request Control',
          );
          _ftmsStartFallbackTimer?.cancel();
          _ftmsStartFallbackTimer = Timer(const Duration(milliseconds: 250), () {
            if (_pendingFtmsStart &&
                !_disposed &&
                gen == _activationGeneration &&
                isConnected &&
                activeProtocol == TreadmillProtocol.ftms) {
              _log('INFO', 'FTMS control response timed out; sending Start anyway');
              unawaited(_sendFtmsStartSequence());
            }
          });
        }

      case TreadmillProtocol.kingSmith:
        telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
        _notify();
        await _write(
          kingSmithMode == KingSmithMode.auto
              ? KingSmithProtocol.autoModeCommand()
              : KingSmithProtocol.manualModeCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: kingSmithMode == KingSmithMode.auto
              ? 'KingSmith Auto Mode'
              : 'KingSmith Manual Mode',
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (_disposed ||
            gen != _activationGeneration ||
            !isConnected ||
            activeProtocol != TreadmillProtocol.kingSmith ||
            telemetry.runState != TreadmillRunState.starting) {
          return;
        }
        await _write(
          KingSmithProtocol.startCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Start',
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (_disposed ||
            gen != _activationGeneration ||
            !isConnected ||
            activeProtocol != TreadmillProtocol.kingSmith ||
            telemetry.runState != TreadmillRunState.starting) {
          return;
        }
        await _write(
          KingSmithProtocol.setSpeedCommand(
            _toHardwareSpeed(targetSpeedKmh),
            range: _hardwareCommandSpeedRange(),
          ),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );

      case TreadmillProtocol.serialFfe0:
        final writeChar = _serialFfe0WriteChar;
        telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
        _notify();
        await _write(
          SerialFfe0Protocol.startCommand(),
          service: SerialFfe0Protocol.serviceUuid,
          charUuid: writeChar,
          label: 'Serial Start',
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (_disposed ||
            gen != _activationGeneration ||
            !isConnected ||
            activeProtocol != TreadmillProtocol.serialFfe0 ||
            telemetry.runState != TreadmillRunState.starting) {
          return;
        }
        await _write(
          SerialFfe0Protocol.setTargetSpeedCommand(
            _toHardwareSpeed(targetSpeedKmh),
            incline: inclineRange.isSupported ? targetInclinePercent.round() : 0,
            range: _hardwareCommandSpeedRange(),
          ),
          service: SerialFfe0Protocol.serviceUuid,
          charUuid: writeChar,
          label: 'Serial Run ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );

      case TreadmillProtocol.sole:
        telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
        _notify();
        await _write(
          SoleProtocol.startCommand(),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole Start',
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (_disposed ||
            gen != _activationGeneration ||
            !isConnected ||
            activeProtocol != TreadmillProtocol.sole ||
            telemetry.runState != TreadmillRunState.starting) {
          return;
        }
        await _write(
          SoleProtocol.setSpeedCommand(
            _toHardwareSpeed(targetSpeedKmh),
            range: _hardwareCommandSpeedRange(),
          ),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );

      case TreadmillProtocol.domyos:
        telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
        _notify();
        await _write(
          DomyosProtocol.startCommand(),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Start',
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (_disposed ||
            gen != _activationGeneration ||
            !isConnected ||
            activeProtocol != TreadmillProtocol.domyos ||
            telemetry.runState != TreadmillRunState.starting) {
          return;
        }
        await _write(
          DomyosProtocol.setTargetCommand(
            _toHardwareSpeed(targetSpeedKmh),
            inclineRange.isSupported ? targetInclinePercent : 0,
            speedRange: _hardwareCommandSpeedRange(),
            inclineRange: inclineRange.isSupported
                ? inclineRange
                : const InclineRange(minPercent: 0, maxPercent: 10, incrementPercent: 1),
          ),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Target ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );

      case TreadmillProtocol.unknown:
        lastError = 'No supported protocol detected.';
        _notify();
    }
  }

  Future<void> _sendFtmsStartSequence() async {
    final gen = _activationGeneration;
    _pendingFtmsStart = false;
    _ftmsStartFallbackTimer?.cancel();
    telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
    _notify();
    await _write(
      FtmsProtocol.startOrResumeCommand(),
      service: FtmsProtocol.serviceUuid,
      charUuid: FtmsProtocol.controlPointUuid,
      label: 'FTMS Start',
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (_disposed ||
        gen != _activationGeneration ||
        !isConnected ||
        activeProtocol != TreadmillProtocol.ftms ||
        telemetry.runState != TreadmillRunState.starting) {
      return;
    }
    await _write(
      FtmsProtocol.setTargetSpeedCommand(
        _toHardwareSpeed(targetSpeedKmh),
        range: _hardwareCommandSpeedRange(),
      ),
      service: FtmsProtocol.serviceUuid,
      charUuid: FtmsProtocol.controlPointUuid,
      label: 'FTMS Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
    );
    if (inclineRange.isSupported && targetInclinePercent != 0) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (_disposed ||
          gen != _activationGeneration ||
          !isConnected ||
          activeProtocol != TreadmillProtocol.ftms ||
          telemetry.runState != TreadmillRunState.starting) {
        return;
      }
      await _write(
        FtmsProtocol.setTargetInclinationCommand(
          targetInclinePercent,
          range: inclineRange,
        ),
        service: FtmsProtocol.serviceUuid,
        charUuid: FtmsProtocol.controlPointUuid,
        label: 'FTMS Incline ${targetInclinePercent.toStringAsFixed(1)}%',
      );
    }
  }

  Future<void> pause() async {
    if (!isConnected) return;
    _fitShowStartFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer = null;
    _fitShowPendingTargetSpeedKmh = null;
    _pausedResumeSpeedKmh = telemetry.speedKmh >= speedRange.minKmh
        ? telemetry.speedKmh
        : targetSpeedKmh;

    final forceSoft = activeDeviceProfile?.forceSoftPause == true;

    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        if (_fitShowHardwarePauseUnsupported || forceSoft) {
          await _triggerFitShowSoftPause();
          return;
        }
        telemetry = telemetry.copyWith(runState: TreadmillRunState.paused);
        _notify();
        if (_fitShowSupportsPauseV11) {
          _fitShowPauseStage = 2;
          await _write(
            FitShowProtocol.pauseCommand(supportsV11: true),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Pause (v1.1)',
          );
          _fitShowPauseFallbackTimer = Timer(
            const Duration(milliseconds: 600),
            _advanceFitShowPauseFallback,
          );
        } else {
          _fitShowPauseStage = 1;
          await _write(
            FitShowProtocol.pauseCommand(supportsV11: false),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Pause (0x06)',
          );
          _fitShowPauseFallbackTimer = Timer(
            const Duration(milliseconds: 450),
            _advanceFitShowPauseFallback,
          );
        }
      case TreadmillProtocol.ftms:
        if (forceSoft) {
          await _triggerSoftPause(
            stopBytes: FtmsProtocol.stopCommand(),
            service: FtmsProtocol.serviceUuid,
            charUuid: FtmsProtocol.controlPointUuid,
            label: 'FTMS Soft-Pause Stop',
          );
          return;
        }
        telemetry = telemetry.copyWith(runState: TreadmillRunState.paused);
        _notify();
        await _write(
          FtmsProtocol.pauseCommand(),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Pause',
        );
      case TreadmillProtocol.kingSmith:
        await _triggerSoftPause(
          stopBytes: KingSmithProtocol.stopCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Soft-Pause Stop',
        );
      case TreadmillProtocol.serialFfe0:
        if (forceSoft) {
          await _triggerSoftPause(
            stopBytes: SerialFfe0Protocol.stopCommand(),
            service: SerialFfe0Protocol.serviceUuid,
            charUuid: _serialFfe0WriteChar,
            label: 'Serial Soft-Pause Stop',
          );
          return;
        }
        telemetry = telemetry.copyWith(runState: TreadmillRunState.paused);
        _notify();
        await _write(
          SerialFfe0Protocol.pauseCommand(supportsV11: _fitShowSupportsPauseV11),
          service: SerialFfe0Protocol.serviceUuid,
          charUuid: _serialFfe0WriteChar,
          label: 'Serial Pause',
        );
      case TreadmillProtocol.sole:
        if (forceSoft) {
          await _triggerSoftPause(
            stopBytes: SoleProtocol.stopCommand(),
            service: SoleProtocol.serviceUuid,
            charUuid: SoleProtocol.writeUuid,
            label: 'Sole Soft-Pause Stop',
          );
          return;
        }
        telemetry = telemetry.copyWith(runState: TreadmillRunState.paused);
        _notify();
        await _write(
          SoleProtocol.pauseCommand(),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole Pause',
        );
      case TreadmillProtocol.domyos:
        await _triggerSoftPause(
          stopBytes: DomyosProtocol.stopCommand(),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Soft-Pause Stop',
        );
      case TreadmillProtocol.unknown:
        break;
    }
  }

  void _advanceFitShowPauseFallback() {
    if (!isConnected ||
        activeProtocol != TreadmillProtocol.fitShow ||
        _fitShowPauseStage == 0) {
      return;
    }
    if (_fitShowPauseStage == 1) {
      _fitShowPauseStage = 2;
      _log('INFO', 'FitShow Pause (0x06) ignored; trying v1.1 Pause (0x0A)');
      unawaited(_write(
        FitShowProtocol.pauseCommand(supportsV11: true),
        service: FitShowProtocol.serviceUuid,
        charUuid: FitShowProtocol.writeUuid,
        label: 'FitShow Pause Fallback (0x0A)',
      ));
      _fitShowPauseFallbackTimer = Timer(
        const Duration(milliseconds: 550),
        _advanceFitShowPauseFallback,
      );
    } else {
      _fitShowPauseStage = 0;
      _fitShowHardwarePauseUnsupported = true;
      _log(
        'INFO',
        'FitShow hardware Pause unsupported; falling back to Stop (Resume will restore speed)',
      );
      unawaited(_triggerFitShowSoftPause());
    }
  }

  Future<void> _triggerFitShowSoftPause() => _triggerSoftPause(
        stopBytes: FitShowProtocol.stopCommand(),
        service: FitShowProtocol.serviceUuid,
        charUuid: FitShowProtocol.writeUuid,
        label: 'FitShow Soft-Pause Stop',
      );

  Future<void> _triggerSoftPause({
    required List<int> stopBytes,
    required String service,
    required String charUuid,
    required String label,
  }) async {
    _pausedResumeSpeedKmh ??= telemetry.speedKmh >= speedRange.minKmh
        ? telemetry.speedKmh
        : targetSpeedKmh;
    _session.beginSoftPause();
    telemetry = telemetry.copyWith(
      runState: TreadmillRunState.paused,
      speedKmh: 0,
      elapsedSeconds: _session.totalElapsedSeconds,
      distanceMeters: _session.totalDistanceMeters,
      calories: _session.totalCalories,
    );
    _log(
      'INFO',
      '${activeProtocol.shortName} Pause (soft-pause via Stop; session time ${telemetry.formattedElapsedTime} preserved)',
    );
    _notify();
    await _write(
      stopBytes,
      service: service,
      charUuid: charUuid,
      label: label,
    );
  }

  Future<void> stop({bool preserveWorkoutCompletion = false}) async {
    if (!isConnected) return;
    _recordCurrentSessionIfEligible(completedPlan: preserveWorkoutCompletion);
    _pendingFtmsStart = false;
    _ftmsStartFallbackTimer?.cancel();
    _fitShowStartFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer = null;
    _fitShowPauseStage = 0;
    _fitShowPendingTargetSpeedKmh = null;
    _hasSyncedRunningSpeed = false;
    _hasSyncedInitialIncline = false;
    _hasReceivedTelemetry = false;
    _isDraggingIncline = false;
    _lastTelemetryInclinePercent = null;
    _lastUserInclineCommandAt = null;
    if (!preserveWorkoutCompletion) {
      workoutRunner.clear();
    }
    _pausedResumeSpeedKmh = null;
    _fitShowPendingTargetSpeedKmh = null;
    targetInclinePercent = 0.0;
    telemetry = const TreadmillTelemetry(runState: TreadmillRunState.stopping);
    _notify();

    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        await _write(
          FitShowProtocol.stopCommand(),
          service: FitShowProtocol.serviceUuid,
          charUuid: FitShowProtocol.writeUuid,
          label: 'FitShow Stop',
        );
      case TreadmillProtocol.ftms:
        await _write(
          FtmsProtocol.stopCommand(),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Stop',
        );
      case TreadmillProtocol.kingSmith:
        await _write(
          KingSmithProtocol.stopCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Stop',
        );
      case TreadmillProtocol.serialFfe0:
        await _write(
          SerialFfe0Protocol.stopCommand(),
          service: SerialFfe0Protocol.serviceUuid,
          charUuid: _serialFfe0WriteChar,
          label: 'Serial Stop',
        );
      case TreadmillProtocol.sole:
        await _write(
          SoleProtocol.stopCommand(),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole Stop',
        );
      case TreadmillProtocol.domyos:
        await _write(
          DomyosProtocol.stopCommand(),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Stop',
        );
      case TreadmillProtocol.unknown:
        break;
    }
  }

  Future<void> setSpeed(double kmh, {bool sendToDevice = true}) async {
    final clamped = speedRange.clamp(kmh);
    targetSpeedKmh = (clamped * 10.0).round() / 10.0;
    if (telemetry.runState == TreadmillRunState.starting &&
        activeProtocol == TreadmillProtocol.fitShow) {
      _fitShowPendingTargetSpeedKmh = targetSpeedKmh;
    }
    _notify();
    if (!sendToDevice ||
        !isConnected ||
        telemetry.runState != TreadmillRunState.running) {
      return;
    }

    final hwSpeed = _toHardwareSpeed(targetSpeedKmh);
    final hwRange = _hardwareCommandSpeedRange();
    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        await _write(
          FitShowProtocol.setTargetSpeedCommand(
            hwSpeed,
            incline: inclineRange.isSupported
                ? targetInclinePercent.round()
                : telemetry.inclinePercent.round(),
            range: hwRange,
          ),
          service: FitShowProtocol.serviceUuid,
          charUuid: FitShowProtocol.writeUuid,
          label: 'FitShow Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.ftms:
        await _write(
          FtmsProtocol.setTargetSpeedCommand(hwSpeed, range: hwRange),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.kingSmith:
        await _write(
          KingSmithProtocol.setSpeedCommand(hwSpeed, range: hwRange),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.serialFfe0:
        await _write(
          SerialFfe0Protocol.setTargetSpeedCommand(
            hwSpeed,
            incline: inclineRange.isSupported ? targetInclinePercent.round() : 0,
            range: hwRange,
          ),
          service: SerialFfe0Protocol.serviceUuid,
          charUuid: _serialFfe0WriteChar,
          label: 'Serial Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.sole:
        await _write(
          SoleProtocol.setSpeedCommand(hwSpeed, range: hwRange),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.domyos:
        await _write(
          DomyosProtocol.setTargetCommand(
            hwSpeed,
            inclineRange.isSupported ? targetInclinePercent : 0,
            speedRange: hwRange,
            inclineRange: inclineRange.isSupported
                ? inclineRange
                : const InclineRange(minPercent: 0, maxPercent: 10, incrementPercent: 1),
          ),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.unknown:
        break;
    }
  }

  Future<void> adjustSpeed(double deltaDisplay) async {
    final currentDisplay = speedUnit.toDisplay(targetSpeedKmh);
    final nextDisplay = (currentDisplay + deltaDisplay).clamp(0.0, 99.0);
    await setSpeed(speedUnit.toKmh(nextDisplay));
  }

  Future<void> setIncline(double percent, {bool sendToDevice = true}) async {
    if (!inclineRange.isSupported) return;
    targetInclinePercent = inclineRange.snap(percent);
    _isDraggingIncline = !sendToDevice;
    _lastUserInclineCommandAt = DateTime.now();
    _notify();
    if (!sendToDevice ||
        !isConnected ||
        telemetry.runState != TreadmillRunState.running) {
      return;
    }

    final hwSpeed = _toHardwareSpeed(targetSpeedKmh);
    final hwRange = _hardwareCommandSpeedRange();
    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        await _write(
          FitShowProtocol.setTargetSpeedCommand(
            hwSpeed,
            incline: targetInclinePercent.round(),
            range: hwRange,
          ),
          service: FitShowProtocol.serviceUuid,
          charUuid: FitShowProtocol.writeUuid,
          label:
              'FitShow Incline ${targetInclinePercent.round()}% (${targetSpeedKmh.toStringAsFixed(1)} km/h)',
        );
      case TreadmillProtocol.ftms:
        await _write(
          FtmsProtocol.setTargetInclinationCommand(
            targetInclinePercent,
            range: inclineRange,
          ),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Incline ${targetInclinePercent.toStringAsFixed(1)}%',
        );
      case TreadmillProtocol.serialFfe0:
        await _write(
          SerialFfe0Protocol.setTargetSpeedCommand(
            hwSpeed,
            incline: targetInclinePercent.round(),
            range: hwRange,
          ),
          service: SerialFfe0Protocol.serviceUuid,
          charUuid: _serialFfe0WriteChar,
          label: 'Serial Incline ${targetInclinePercent.round()}%',
        );
      case TreadmillProtocol.sole:
        await _write(
          SoleProtocol.setInclineCommand(
            targetInclinePercent,
            range: inclineRange,
          ),
          service: SoleProtocol.serviceUuid,
          charUuid: SoleProtocol.writeUuid,
          label: 'Sole Incline ${targetInclinePercent.round()}%',
        );
      case TreadmillProtocol.domyos:
        await _write(
          DomyosProtocol.setTargetCommand(
            hwSpeed,
            targetInclinePercent,
            speedRange: hwRange,
            inclineRange: inclineRange,
          ),
          service: DomyosProtocol.serviceUuid,
          charUuid: DomyosProtocol.writeUuid,
          label: 'Domyos Incline ${targetInclinePercent.round()}%',
        );
      case TreadmillProtocol.kingSmith:
      case TreadmillProtocol.unknown:
        break;
    }
  }

  String get _serialFfe0WriteChar =>
      _chars[SerialFfe0Protocol.serviceUuid]?[SerialFfe0Protocol.altWriteUuid] !=
              null
          ? SerialFfe0Protocol.altWriteUuid
          : SerialFfe0Protocol.writeUuid;

  double _toHardwareSpeed(double kmh) {
    if (activeDeviceProfile?.hardwareReportsMph == true) {
      return kmh / _kmPerMile;
    }
    return kmh;
  }

  double _fromHardwareSpeed(double raw) {
    if (activeDeviceProfile?.hardwareReportsMph == true) {
      return raw * _kmPerMile;
    }
    return raw;
  }

  Future<void> adjustIncline(double delta) async {
    if (!inclineRange.isSupported) return;
    await setIncline(targetInclinePercent + delta);
  }

  Future<void> _write(
    List<int> bytes, {
    required String service,
    required String charUuid,
    required String label,
    bool logTx = true,
  }) {
    final task = _writeQueue.then(
      (_) => _performWrite(
        bytes,
        service: service,
        charUuid: charUuid,
        label: label,
        logTx: logTx,
      ),
    );
    _writeQueue = task.catchError((_) {});
    return task;
  }

  Future<void> _performWrite(
    List<int> bytes, {
    required String service,
    required String charUuid,
    required String label,
    bool logTx = true,
  }) async {
    final normService = service.toUpperCase();
    final normChar = charUuid.toUpperCase();
    final testHandler = debugWriteHandler;
    if (testHandler != null) {
      if (logTx) {
        _log('TX', '[$label] $normChar (test): ${hexString(bytes)}');
        _notify();
      }
      try {
        await testHandler(normService, normChar, List<int>.from(bytes), label);
      } catch (e) {
        _log('ERR', 'Write failed on $normChar: $e');
        lastError = 'Write failed: $e';
        _notify();
      }
      return;
    }

    final ch = _chars[normService]?[normChar];
    if (ch == null) {
      _log('ERR', '$label: characteristic $normService/$normChar not found');
      _notify();
      return;
    }
    final withoutResponse = !ch.properties.write;
    if (logTx) {
      final mode = withoutResponse ? 'no-resp' : 'resp';
      _log('TX', '[$label] $normChar ($mode): ${hexString(bytes)}');
      _notify();
    }
    try {
      await ch.write(bytes, withoutResponse: withoutResponse);
    } catch (e) {
      _log('ERR', 'Write failed on $normChar: $e');
      lastError = 'Write failed: $e';
      _notify();
    }
  }

  bool _checkWatchdog({Duration timeout = _watchdogTimeout}) {
    final ref = _lastRxAt ?? _pollingStartedAt;
    if (ref == null) return false;
    if (DateTime.now().difference(ref) > timeout) {
      _log(
        'ERR',
        'Connection stalled (no response for ${timeout.inSeconds}s); reconnecting...',
      );
      final device = _activeDevice;
      _handleUnexpectedDisconnect(reason: 'Connection stalled — reconnecting...');
      if (device != null) {
        unawaited(device.disconnect().catchError((_) {}));
      }
      return true;
    }
    return false;
  }

  void _syncTargetSpeedIfJoiningRunningBelt() {
    if (_hasSyncedRunningSpeed) return;
    if (telemetry.runState == TreadmillRunState.running &&
        telemetry.speedKmh >= speedRange.minKmh &&
        _fitShowPendingTargetSpeedKmh == null) {
      _hasSyncedRunningSpeed = true;
      targetSpeedKmh = (telemetry.speedKmh * 10.0).round() / 10.0;
    }
  }

  void _syncTargetInclineFromTelemetry({DateTime? now}) {
    if (!inclineRange.isSupported || !_hasReceivedTelemetry || _isDraggingIncline) {
      return;
    }
    final reported = inclineRange.snap(telemetry.inclinePercent);

    // Initial sync on connect / incline range discovery (running OR idle)
    if (!_hasSyncedInitialIncline) {
      if (_lastUserInclineCommandAt == null) {
        targetInclinePercent = reported;
      }
      _hasSyncedInitialIncline = true;
      _lastTelemetryInclinePercent = reported;
      return;
    }

    // While ramping after an app incline command, don't yank slider back.
    if (_lastUserInclineCommandAt != null) {
      if ((reported - targetInclinePercent).abs() < 0.05) {
        _lastUserInclineCommandAt = null;
        _lastTelemetryInclinePercent = reported;
        return;
      }
      final elapsed = (now ?? DateTime.now()).difference(_lastUserInclineCommandAt!);
      if (elapsed < const Duration(seconds: 15)) {
        _lastTelemetryInclinePercent = reported;
        return;
      }
      _lastUserInclineCommandAt = null;
    }

    // Follow external incline changes (physical treadmill buttons / remote)
    if (_lastTelemetryInclinePercent == null ||
        (reported - _lastTelemetryInclinePercent!).abs() >= 0.05) {
      targetInclinePercent = reported;
    }
    _lastTelemetryInclinePercent = reported;
  }

  void _handleValue(String service, String charUuid, List<int> data) {
    final prevState = telemetry.runState;
    _lastRxAt = DateTime.now();
    final key = '$service/$charUuid';
    final isStreaming = key == 'FFF0/FFF1' || key == '1826/2ACD';
    final isFitShowNonStatus =
        key == 'FFF0/FFF1' && data.length >= 2 && data[1] != 0x51;

    final prev = _lastLoggedRx[key];
    final changed = prev == null || !listEquals(prev, data);
    if (isRecordingRemote || !isStreaming || isFitShowNonStatus || changed) {
      _lastLoggedRx[key] = List<int>.from(data);
      _log('RX', '$key: ${hexString(data)}');
    }

    if (service == '180A') {
      readableCharacteristics[key] = _formatReadable(data);
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.featureUuid) {
      final desc = FtmsProtocol.decodeFeatures(data);
      _ftmsSupportsInclineTarget = FtmsProtocol.supportsInclineTarget(data);
      readableCharacteristics[key] = desc;
      _syncActiveInclineRange();
      _log('INFO', 'FTMS Features: $desc');
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.speedRangeUuid) {
      final decoded = FtmsProtocol.decodeSupportedSpeedRange(data);
      if (decoded != null) {
        _hardwareSpeedRange = decoded;
        _syncActiveSpeedRange();
        _log(
          'INFO',
          'FTMS Speed Range: ${speedRange.minKmh.toStringAsFixed(2)}–${speedRange.maxKmh.toStringAsFixed(2)} km/h',
        );
      }
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.inclineRangeUuid) {
      final decoded = FtmsProtocol.decodeSupportedInclineRange(data);
      if (decoded != null) {
        _ftmsInclineRange = decoded;
        _syncActiveInclineRange();
        _log(
          'INFO',
          'FTMS Incline Range: ${decoded.minPercent.toStringAsFixed(1)}–${decoded.maxPercent.toStringAsFixed(1)}% (step ${decoded.incrementPercent.toStringAsFixed(1)})',
        );
      }
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.treadmillDataUuid) {
      final decoded = FtmsProtocol.decodeTreadmillData(
        data,
        telemetry.copyWith(speedKmh: _toHardwareSpeed(telemetry.speedKmh)),
      );
      telemetry = _session.applyTelemetry(
        decoded.copyWith(speedKmh: _fromHardwareSpeed(decoded.speedKmh)),
      );
      _hasReceivedTelemetry = true;
      _syncTargetSpeedIfJoiningRunningBelt();
      _syncTargetInclineFromTelemetry();
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.machineStatusUuid) {
      final state = FtmsProtocol.decodeMachineStatus(data);
      if (state != null) {
        telemetry = telemetry.copyWith(
          runState: state,
          speedKmh: state == TreadmillRunState.idle ? 0 : telemetry.speedKmh,
        );
      }
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.controlPointUuid) {
      final resp = FtmsProtocol.decodeControlPointResponse(data);
      if (resp != null) {
        final desc = FtmsProtocol.resultDescription(resp.resultCode);
        _log(
          'INFO',
          'FTMS CP resp op=0x${resp.requestOpCode.toRadixString(16).padLeft(2, '0').toUpperCase()} -> $desc',
        );
        if (resp.requestOpCode == FtmsProtocol.opRequestControl &&
            resp.resultCode == FtmsProtocol.resultSuccess) {
          _ftmsControlGranted = true;
          _ftmsRetriedAfterReset = false;
          if (_pendingFtmsStart) {
            unawaited(_sendFtmsStartSequence());
          }
        } else if (resp.requestOpCode == FtmsProtocol.opRequestControl &&
            resp.resultCode == FtmsProtocol.resultOperationFailed &&
            !_ftmsRetriedAfterReset) {
          _ftmsRetriedAfterReset = true;
          _log('INFO', 'FTMS Request Control failed; sending Reset (0x01) and retrying...');
          unawaited(() async {
            await _write(
              FtmsProtocol.resetCommand(),
              service: FtmsProtocol.serviceUuid,
              charUuid: FtmsProtocol.controlPointUuid,
              label: 'FTMS Reset',
            );
            await Future<void>.delayed(const Duration(milliseconds: 250));
            if (isConnected && activeProtocol == TreadmillProtocol.ftms) {
              await _write(
                FtmsProtocol.requestControlCommand(),
                service: FtmsProtocol.serviceUuid,
                charUuid: FtmsProtocol.controlPointUuid,
                label: 'FTMS Request Control (Retry)',
              );
            }
          }());
        } else if ((resp.requestOpCode == FtmsProtocol.opRequestControl ||
                resp.requestOpCode == FtmsProtocol.opStartOrResume) &&
            resp.resultCode == FtmsProtocol.resultControlNotPermitted) {
          final fallback = availableProtocols.contains(TreadmillProtocol.fitShow)
              ? TreadmillProtocol.fitShow
              : availableProtocols
                  .where((p) => p != TreadmillProtocol.ftms)
                  .firstOrNull;
          if (fallback != null) {
            _log(
              'INFO',
              'FTMS control locked (Control Not Permitted); switching to ${fallback.displayName}',
            );
            lastError = null;
            _pendingFtmsStart = false;
            final profile = activeDeviceProfile;
            if (profile != null &&
                profile.preferredProtocol == TreadmillProtocol.ftms) {
              updateActiveDeviceProfile(
                profile.copyWith(clearPreferredProtocol: true),
              );
            }
            _notify();
            unawaited(selectProtocol(fallback));
            return;
          }
          lastError =
              'Treadmill denied Bluetooth control (Control Not Permitted). Make sure no other app is connected, or power-cycle the treadmill.';
        } else if (resp.resultCode != FtmsProtocol.resultSuccess) {
          lastError =
              'Treadmill rejected op 0x${resp.requestOpCode.toRadixString(16).padLeft(2, '0').toUpperCase()}: $desc';
        }
      }
    } else if (service == FitShowProtocol.serviceUuid &&
        charUuid == FitShowProtocol.notifyUuid) {
      // Handle FitShow 0x53 control acknowledgements / rejections immediately
      if (data.length == 4 &&
          data[0] == 0x02 &&
          data[1] == 0x53 &&
          data[2] == 0x53 &&
          data[3] == 0x03 &&
          _fitShowPauseStage > 0) {
        _fitShowPauseFallbackTimer?.cancel();
        _fitShowPauseFallbackTimer = null;
        _advanceFitShowPauseFallback();
        return;
      }
      if (data.length >= 5 &&
          data[0] == 0x02 &&
          data[1] == 0x53 &&
          (data[2] == 0x06 || data[2] == 0x0A) &&
          _fitShowPauseStage > 0) {
        _fitShowPauseFallbackTimer?.cancel();
        _fitShowPauseFallbackTimer = null;
        _fitShowPauseStage = 0;
        if (data[2] == 0x0A) {
          _fitShowSupportsPauseV11 = true;
        }
        _notify();
        return;
      }

      final info = FitShowProtocol.decodeInfoFrame(data);
      if (info is FitShowSpeedRangeInfo) {
        _hardwareSpeedRange = info.range;
        _syncActiveSpeedRange();
        _log(
          'INFO',
          'FitShow Speed Range: ${speedRange.minKmh.toStringAsFixed(1)}–${speedRange.maxKmh.toStringAsFixed(1)} km/h',
        );
      } else if (info is FitShowInclineInfo) {
        _fitShowSupportsPauseV11 = info.supportsPauseV11;
        _fitShowInclineRange = info.maxIncline > info.minIncline
            ? InclineRange.safe(
                minPercent: info.minIncline.toDouble(),
                maxPercent: info.maxIncline.toDouble(),
                incrementPercent: 1.0,
              )
            : InclineRange.unsupported;
        _syncActiveInclineRange();
        _log(
          'INFO',
          'FitShow Incline: ${info.minIncline}–${info.maxIncline}, v1.1 Pause: ${info.supportsPauseV11}',
        );
      } else {
        final decoded = FitShowProtocol.decodeFrame(
          data,
          telemetry.copyWith(speedKmh: _toHardwareSpeed(telemetry.speedKmh)),
        );
        if (decoded != null) {
          if (decoded.runState == TreadmillRunState.paused) {
            _fitShowPauseFallbackTimer?.cancel();
            _fitShowPauseFallbackTimer = null;
            _fitShowPauseStage = 0;
          }
          if (_session.isSoftPaused &&
              decoded.runState == TreadmillRunState.running) {
            _pausedResumeSpeedKmh = null;
          }
          telemetry = _session.applyTelemetry(
            decoded.copyWith(speedKmh: _fromHardwareSpeed(decoded.speedKmh)),
          );
          _hasReceivedTelemetry = true;
          _syncTargetInclineFromTelemetry();

          if (telemetry.runState == TreadmillRunState.running) {
            _fitShowStartFallbackTimer?.cancel();
            final pending = _fitShowPendingTargetSpeedKmh;
            if (pending != null) {
              _fitShowPendingTargetSpeedKmh = null;
              _hasSyncedRunningSpeed = true;
              if ((telemetry.speedKmh - pending).abs() >= 0.1) {
                unawaited(setSpeed(pending));
              }
            } else {
              _syncTargetSpeedIfJoiningRunningBelt();
            }
          } else if (telemetry.runState == TreadmillRunState.idle ||
              telemetry.runState == TreadmillRunState.stopping ||
              telemetry.runState == TreadmillRunState.error) {
            _fitShowStartFallbackTimer?.cancel();
            _fitShowPendingTargetSpeedKmh = null;
          }
        }
      }
    } else if (service == KingSmithProtocol.serviceUuid &&
        charUuid == KingSmithProtocol.notifyUuid) {
      final decoded = KingSmithProtocol.decodeStatusFrame(data, telemetry);
      if (decoded != null) {
        telemetry = _session.applyTelemetry(
          decoded.copyWith(speedKmh: _fromHardwareSpeed(decoded.speedKmh)),
        );
        _hasReceivedTelemetry = true;
        _syncTargetSpeedIfJoiningRunningBelt();
        _syncTargetInclineFromTelemetry();
      }
    } else if (service == SerialFfe0Protocol.serviceUuid &&
        (charUuid == SerialFfe0Protocol.notifyUuid ||
            charUuid == SerialFfe0Protocol.altWriteUuid)) {
      final info = SerialFfe0Protocol.decodeInfoFrame(data);
      if (info is FitShowSpeedRangeInfo) {
        _hardwareSpeedRange = info.range;
        _syncActiveSpeedRange();
      } else if (info is FitShowInclineInfo) {
        _fitShowInclineRange = info.maxIncline > info.minIncline
            ? InclineRange.safe(
                minPercent: info.minIncline.toDouble(),
                maxPercent: info.maxIncline.toDouble(),
                incrementPercent: 1.0,
              )
            : InclineRange.unsupported;
        _syncActiveInclineRange();
      } else {
        final decoded = SerialFfe0Protocol.decodeFrame(data, telemetry);
        if (decoded != null) {
          telemetry = _session.applyTelemetry(
            decoded.copyWith(speedKmh: _fromHardwareSpeed(decoded.speedKmh)),
          );
          _hasReceivedTelemetry = true;
          _syncTargetSpeedIfJoiningRunningBelt();
          _syncTargetInclineFromTelemetry();
        }
      }
    } else if (service == SoleProtocol.serviceUuid &&
        charUuid == SoleProtocol.notifyUuid) {
      if (activeProtocol == TreadmillProtocol.domyos) {
        final decoded = DomyosProtocol.decodeStatusFrame(data, telemetry);
        if (decoded != null) {
          telemetry = _session.applyTelemetry(
            decoded.copyWith(speedKmh: _fromHardwareSpeed(decoded.speedKmh)),
          );
          _hasReceivedTelemetry = true;
          _syncTargetSpeedIfJoiningRunningBelt();
          _syncTargetInclineFromTelemetry();
        }
      } else {
        final info = SoleProtocol.decodeDeviceInfo(data);
        if (info != null) {
          _hardwareSpeedRange = info.speedRange;
          _syncActiveSpeedRange();
          _fitShowInclineRange = info.inclineRange;
          _syncActiveInclineRange();
          _log(
            'INFO',
            'Sole DeviceInfo: ${speedRange.minKmh}–${speedRange.maxKmh} km/h, incline 0–${info.inclineRange.maxPercent}%',
          );
        } else {
          final decoded = SoleProtocol.decodeWorkoutData(data, telemetry);
          if (decoded != null) {
            telemetry = _session.applyTelemetry(
              decoded.copyWith(speedKmh: _fromHardwareSpeed(decoded.speedKmh)),
            );
            _hasReceivedTelemetry = true;
            _syncTargetSpeedIfJoiningRunningBelt();
            _syncTargetInclineFromTelemetry();
          }
        }
      }
    }

    if (telemetry.runState == TreadmillRunState.running &&
        telemetry.speedKmh > 0) {
      _sessionStartedAt ??= DateTime.now();
      _sessionRecorded = false;
      _sessionWorkoutName ??= workoutRunner.activePlan?.name ?? 'Free Walk';
      if (telemetry.speedKmh > _sessionMaxSpeedKmh) {
        _sessionMaxSpeedKmh = telemetry.speedKmh;
      }
      if (telemetry.inclinePercent > _sessionMaxInclinePercent) {
        _sessionMaxInclinePercent = telemetry.inclinePercent;
      }
      final deltaDist = telemetry.distanceMeters - _lastElevationDistanceMeters;
      if (deltaDist > 0 && deltaDist < 50 && telemetry.inclinePercent > 0) {
        _sessionElevationGainMeters +=
            deltaDist * (telemetry.inclinePercent / 100.0);
      }
      _lastElevationDistanceMeters = telemetry.distanceMeters;
      _sessionSpeedSum += telemetry.speedKmh;
      _sessionSpeedSamples++;
    }

    if ((prevState == TreadmillRunState.running ||
            prevState == TreadmillRunState.stopping ||
            prevState == TreadmillRunState.paused) &&
        !_session.isSoftPaused &&
        telemetry.runState == TreadmillRunState.idle) {
      if (_session.totalElapsedSeconds >= 10 && !_sessionRecorded) {
        _recordCurrentSessionIfEligible(completedPlan: false);
      }
      _session.reset();
      _resetSessionRecordTracking();
      _hasSyncedRunningSpeed = false;
      _lastUserInclineCommandAt = null;
      targetInclinePercent = 0.0;
      telemetry = telemetry.copyWith(
        speedKmh: 0,
        inclinePercent: 0,
        elapsedSeconds: 0,
        distanceMeters: 0,
        calories: 0,
      );
    }

    _notify();
  }

  List<String> _propertyNames(CharacteristicProperties props) {
    final result = <String>[];
    if (props.read) result.add('read');
    if (props.write) result.add('write');
    if (props.writeWithoutResponse) result.add('writeNoResp');
    if (props.notify) result.add('notify');
    if (props.indicate) result.add('indicate');
    return result;
  }

  String _formatReadable(List<int> data) {
    final hex = hexString(data);
    final trimmed = List<int>.from(data);
    while (trimmed.isNotEmpty && trimmed.last == 0) {
      trimmed.removeLast();
    }
    if (trimmed.isNotEmpty && trimmed.every((b) => b >= 0x20 && b <= 0x7E)) {
      return '"${ascii.decode(trimmed)}" ($hex)';
    }
    return hex;
  }

  String buildDiagnosticsReport() {
    final buf = StringBuffer();
    buf.writeln('=== Treadmill Control (Flutter) Diagnostics ===');
    buf.writeln(
      connectedDisplayName != null &&
              connectedDeviceName != null &&
              connectedDisplayName != connectedDeviceName
          ? 'Device: $connectedDisplayName ($connectedDeviceName)'
          : 'Device: ${connectedDeviceName ?? 'Not connected'}',
    );
    buf.writeln('Bluetooth State: $adapterStateLabel');
    buf.writeln('Active Protocol: ${activeProtocol.displayName}');
    buf.writeln(
      'Available Protocols: ${availableProtocols.map((p) => p.displayName).join(', ')}',
    );
    buf.writeln(
      'Speed Range: ${speedRange.minKmh.toStringAsFixed(2)}–${speedRange.maxKmh.toStringAsFixed(2)} km/h (step ${speedRange.incrementKmh.toStringAsFixed(2)})',
    );
    buf.writeln(
      inclineRange.isSupported
          ? 'Incline Range: ${inclineRange.minPercent.toStringAsFixed(1)}–${inclineRange.maxPercent.toStringAsFixed(1)}% (step ${inclineRange.incrementPercent.toStringAsFixed(1)})'
          : 'Incline Range: Unsupported (flat pad)',
    );
    buf.writeln('');
    buf.writeln('--- Device Info & Features ---');
    if (readableCharacteristics.isEmpty) {
      buf.writeln('(none read)');
    } else {
      final keys = readableCharacteristics.keys.toList()..sort();
      for (final k in keys) {
        buf.writeln('$k: ${readableCharacteristics[k]}');
      }
    }
    buf.writeln('');
    buf.writeln('--- GATT Services ---');
    for (final svc in discoveredGatt) {
      buf.writeln('Service ${svc.uuid}');
      for (final ch in svc.characteristics) {
        buf.writeln('  • ${ch.uuid} [${ch.properties.join(', ')}]');
      }
    }
    buf.writeln('');
    buf.writeln('--- Recent Logs (last 60) ---');
    final slice = logs.length > 60 ? logs.sublist(logs.length - 60) : logs;
    for (final entry in slice) {
      final t = entry.timestamp;
      final ts =
          '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';
      buf.writeln('[$ts] ${entry.direction}: ${entry.message}');
    }
    return buf.toString();
  }

  Future<void> copyDiagnosticsToClipboard() async {
    await Clipboard.setData(ClipboardData(text: buildDiagnosticsReport()));
    _log('INFO', 'Copied diagnostics report to clipboard');
    _notify();
  }
}
