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

import '../models/treadmill_types.dart';
import '../models/workout_history.dart';
import '../models/workout_plan.dart';
import '../models/workout_session_tracker.dart';
import '../protocols/fitshow_protocol.dart';
import '../protocols/ftms_protocol.dart';
import '../protocols/kingsmith_protocol.dart';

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
  TreadmillBleController() {
    _init();
  }

  static const String _prefSpeedUnit = 'speed_unit';
  static const String _prefAutoReconnect = 'auto_reconnect';
  static const String _prefSavedDeviceId = 'saved_device_id';
  static const String _prefSavedDeviceName = 'saved_device_name';
  static const String _prefKeepScreenAwake = 'keep_screen_awake';
  static const String _prefReleaseWhenIdle = 'release_when_idle';
  static const String _prefThemeMode = 'theme_mode';
  static const String _prefCustomWorkouts = 'custom_workouts';
  static const String _prefWorkoutHistory = 'workout_history';
  static const int _maxHistoryEntries = 200;
  static const List<int> _reconnectDelaysSec = [1, 2, 4, 8, 12, 15];
  static const Duration _watchdogTimeout = Duration(seconds: 5);
  static const Duration _idleReleaseTimeout = Duration(minutes: 2);
  static const int _maxLogEntries = 200;

  BluetoothAdapterState adapterState = BluetoothAdapterState.unknown;
  bool isScanning = false;
  bool isConnected = false;
  bool isConnecting = false;
  bool isReconnecting = false;
  int reconnectAttempt = 0;
  int get maxReconnectAttempts => _reconnectDelaysSec.length;
  String? reconnectingDeviceName;
  bool showAllDevices = false;
  bool autoReconnect = true;
  bool releaseWhenIdle = false;
  bool keepScreenAwake = true;
  ThemeMode themeMode = ThemeMode.system;
  String? connectedDeviceName;
  String? savedDeviceId;
  String? savedDeviceName;
  List<TreadmillProtocol> availableProtocols = [];
  TreadmillProtocol activeProtocol = TreadmillProtocol.unknown;
  TreadmillTelemetry telemetry = const TreadmillTelemetry();
  double targetSpeedKmh = 2.0;
  SpeedRange speedRange = SpeedRange.defaultRange;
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
  SharedPreferences? _prefs;
  Timer? _pollTimer;
  Timer? _clockTickTimer;
  Timer? _workoutTimer;
  Timer? _fitShowStartFallbackTimer;
  Timer? _fitShowPauseFallbackTimer;
  Timer? _ftmsStartFallbackTimer;
  Timer? _reconnectTimer;
  Timer? _idleReleaseTimer;
  DateTime? _lastRxAt;
  DateTime? _pollingStartedAt;
  bool _sawConnectedEvent = false;
  bool _hasSyncedRunningSpeed = false;
  bool _userDisconnected = false;
  bool _ftmsControlGranted = false;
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
    final storedTheme = _prefs?.getString(_prefThemeMode);
    themeMode = switch (storedTheme) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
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
    _adapterSub?.cancel();
    _scanSub?.cancel();
    _isScanningSub?.cancel();
    _connStateSub?.cancel();
    _cancelNotifySubs();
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
          _log(
            'INFO',
            'Interval → ${seg.label} (${seg.speedKmh.toStringAsFixed(1)} km/h)',
          );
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

  void _notify() {
    _syncWakelock();
    _syncIdleReleaseTimer();
    _syncClockTicker();
    _syncWorkoutTimer();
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

  void deleteCustomWorkout(String id) {
    customWorkouts.removeWhere((w) => w.id == id);
    if (workoutRunner.activePlan?.id == id) {
      workoutRunner.clear();
    }
    unawaited(_prefs?.setString(_prefCustomWorkouts, WorkoutPlan.encodeList(customWorkouts)));
    _log('INFO', 'Deleted workout');
    _notify();
  }

  Future<void> armOrStartWorkout(WorkoutPlan plan) async {
    workoutRunner.load(plan);
    final firstSpeed = speedRange.clamp(plan.segments.first.speedKmh);
    final alreadyRunning =
        isConnected && telemetry.runState == TreadmillRunState.running;
    if (!alreadyRunning || !plan.isSingleTimer) {
      targetSpeedKmh = (firstSpeed * 10.0).round() / 10.0;
    }
    _log('INFO', 'Loaded workout: ${plan.name} (${plan.formattedTotalDuration})');
    _notify();
    if (alreadyRunning && !plan.isSingleTimer) {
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
    _log('INFO', 'Skipped to interval: ${next.label} (${targetSpeedKmh.toStringAsFixed(1)} km/h)');
    _notify();
    if (isConnected && telemetry.runState == TreadmillRunState.running) {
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

  void cycleThemeMode() {
    setThemeMode(switch (themeMode) {
      ThemeMode.system => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.light,
      ThemeMode.light => ThemeMode.system,
    });
  }

  void _resetSessionRecordTracking() {
    _sessionStartedAt = null;
    _sessionMaxSpeedKmh = 0;
    _sessionSpeedSum = 0;
    _sessionSpeedSamples = 0;
    _sessionWorkoutName = null;
    _sessionRecorded = false;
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
    );
    workoutHistory.insert(0, record);
    if (workoutHistory.length > _maxHistoryEntries) {
      workoutHistory.removeRange(_maxHistoryEntries, workoutHistory.length);
    }
    _sessionRecorded = true;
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

  void deleteHistoryEntry(String id) {
    workoutHistory.removeWhere((r) => r.id == id);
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
    } catch (e) {
      lastError = 'Scan error: $e';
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
    final name = device.platformName.trim().isNotEmpty
        ? device.platformName.trim()
        : fallbackName;
    connectedDeviceName = name;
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
    reconnectingDeviceName = connectedDeviceName ?? savedDeviceName ?? 'Treadmill';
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
    _activeDevice = null;
    _sawConnectedEvent = false;
    _hasSyncedRunningSpeed = false;
    _lastRxAt = null;
    _pollingStartedAt = null;
    availableProtocols = [];
    activeProtocol = TreadmillProtocol.unknown;
    _chars.clear();
    discoveredGatt = [];
    readableCharacteristics = {};
    _lastLoggedRx.clear();
    telemetry = const TreadmillTelemetry();
    speedRange = SpeedRange.defaultRange;
    _ftmsControlGranted = false;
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

  Future<void> selectProtocol(TreadmillProtocol proto) async {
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
    activeProtocol = proto;
    _log('INFO', 'Switched active protocol to ${proto.displayName}');
    _notify();
    await _activateProtocol(proto);
  }

  Future<void> _detectProtocols() async {
    final hasFtms = (_chars[FtmsProtocol.serviceUuid]?[FtmsProtocol.controlPointUuid] != null) ||
        (_chars[FtmsProtocol.serviceUuid]?[FtmsProtocol.treadmillDataUuid] != null);
    final hasFitShow = (_chars[FitShowProtocol.serviceUuid]?[FitShowProtocol.notifyUuid] != null) ||
        (_chars[FitShowProtocol.serviceUuid]?[FitShowProtocol.writeUuid] != null);
    final hasKingSmith = (_chars[KingSmithProtocol.serviceUuid]?[KingSmithProtocol.notifyUuid] != null) ||
        (_chars[KingSmithProtocol.serviceUuid]?[KingSmithProtocol.writeUuid] != null);

    final hasHuaweiLock = _chars[FtmsProtocol.serviceUuid]?[FtmsProtocol.huaweiExtensionUuid] != null;
    final upperName = (connectedDeviceName ?? '').toUpperCase();
    final isFitShowNamed = upperName.startsWith('FS-') || upperName.startsWith('LJJ-');

    final found = <TreadmillProtocol>[];
    if (hasFitShow && (isFitShowNamed || hasHuaweiLock)) {
      found.add(TreadmillProtocol.fitShow);
      if (hasFtms) found.add(TreadmillProtocol.ftms);
      if (hasKingSmith) found.add(TreadmillProtocol.kingSmith);
    } else {
      if (hasFtms) found.add(TreadmillProtocol.ftms);
      if (hasFitShow) found.add(TreadmillProtocol.fitShow);
      if (hasKingSmith) found.add(TreadmillProtocol.kingSmith);
    }

    // Read FTMS speed range & features up front when available
    await _readIfReadable(FtmsProtocol.serviceUuid, FtmsProtocol.speedRangeUuid);
    await _readIfReadable(FtmsProtocol.serviceUuid, FtmsProtocol.featureUuid);
    await _readIfReadable('180A', '2A29');
    await _readIfReadable('180A', '2A24');
    await _readIfReadable('180A', '2A25');

    availableProtocols = found;
    activeProtocol = found.isNotEmpty ? found.first : TreadmillProtocol.unknown;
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

      case TreadmillProtocol.unknown:
        _log('INFO', 'No known protocol matched. Use BLE Inspector to copy diagnostics.');
    }
    _notify();
  }

  // MARK: - Controls

  Future<void> start() async {
    if (!isConnected) return;
    lastError = null;

    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        _fitShowPauseFallbackTimer?.cancel();
        _fitShowPauseFallbackTimer = null;
        _fitShowPauseStage = 0;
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
          targetSpeedKmh =
              (speedRange.clamp(workoutRunner.currentSegment!.speedKmh) * 10.0)
                  .round() /
              10.0;
        }
        final shouldResume = !wasSoftPaused &&
            telemetry.runState == TreadmillRunState.paused &&
            _fitShowSupportsPauseV11;
        _fitShowStartFallbackTimer?.cancel();
        final requestedSpeed = targetSpeedKmh;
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
          if (!isConnected ||
              activeProtocol != TreadmillProtocol.fitShow ||
              telemetry.runState != TreadmillRunState.starting) {
            return;
          }
          await _write(
            FitShowProtocol.setTargetSpeedCommand(
              requestedSpeed,
              incline: 0,
              range: speedRange,
            ),
            service: FitShowProtocol.serviceUuid,
            charUuid: FitShowProtocol.writeUuid,
            label: 'FitShow Run ${requestedSpeed.toStringAsFixed(1)} km/h',
          );
          _fitShowStartFallbackTimer = Timer(const Duration(milliseconds: 2500), () {
            if (!isConnected ||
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
            if (_pendingFtmsStart) {
              _log('INFO', 'FTMS control response timed out; sending Start anyway');
              unawaited(_sendFtmsStartSequence());
            }
          });
        }

      case TreadmillProtocol.kingSmith:
        telemetry = telemetry.copyWith(runState: TreadmillRunState.starting);
        _notify();
        await _write(
          KingSmithProtocol.manualModeCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Manual Mode',
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await _write(
          KingSmithProtocol.startCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Start',
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await setSpeed(targetSpeedKmh);

      case TreadmillProtocol.unknown:
        lastError = 'No supported protocol detected.';
        _notify();
    }
  }

  Future<void> _sendFtmsStartSequence() async {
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
    if (!isConnected || activeProtocol != TreadmillProtocol.ftms) return;
    await _write(
      FtmsProtocol.setTargetSpeedCommand(targetSpeedKmh, range: speedRange),
      service: FtmsProtocol.serviceUuid,
      charUuid: FtmsProtocol.controlPointUuid,
      label: 'FTMS Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
    );
  }

  Future<void> pause() async {
    if (!isConnected) return;
    _fitShowStartFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer?.cancel();
    _fitShowPauseFallbackTimer = null;
    _fitShowPendingTargetSpeedKmh = null;

    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        _pausedResumeSpeedKmh = telemetry.speedKmh >= speedRange.minKmh
            ? telemetry.speedKmh
            : targetSpeedKmh;
        if (_fitShowHardwarePauseUnsupported) {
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
        telemetry = telemetry.copyWith(runState: TreadmillRunState.paused);
        _notify();
        await _write(
          FtmsProtocol.pauseCommand(),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Pause',
        );
      case TreadmillProtocol.kingSmith:
        telemetry = telemetry.copyWith(runState: TreadmillRunState.paused);
        _notify();
        await _write(
          KingSmithProtocol.stopCommand(),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Pause/Stop',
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

  Future<void> _triggerFitShowSoftPause() async {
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
      'FitShow Pause (soft-pause via Stop; session time ${telemetry.formattedElapsedTime} preserved)',
    );
    _notify();
    await _write(
      FitShowProtocol.stopCommand(),
      service: FitShowProtocol.serviceUuid,
      charUuid: FitShowProtocol.writeUuid,
      label: 'FitShow Soft-Pause Stop',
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
    _session.reset();
    _resetSessionRecordTracking();
    if (!preserveWorkoutCompletion) {
      workoutRunner.clear();
    }
    _pausedResumeSpeedKmh = null;
    _fitShowPendingTargetSpeedKmh = null;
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

    switch (activeProtocol) {
      case TreadmillProtocol.fitShow:
        await _write(
          FitShowProtocol.setTargetSpeedCommand(
            targetSpeedKmh,
            incline: telemetry.inclinePercent.round(),
            range: speedRange,
          ),
          service: FitShowProtocol.serviceUuid,
          charUuid: FitShowProtocol.writeUuid,
          label: 'FitShow Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.ftms:
        await _write(
          FtmsProtocol.setTargetSpeedCommand(targetSpeedKmh, range: speedRange),
          service: FtmsProtocol.serviceUuid,
          charUuid: FtmsProtocol.controlPointUuid,
          label: 'FTMS Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
        );
      case TreadmillProtocol.kingSmith:
        await _write(
          KingSmithProtocol.setSpeedCommand(targetSpeedKmh, range: speedRange),
          service: KingSmithProtocol.serviceUuid,
          charUuid: KingSmithProtocol.writeUuid,
          label: 'KingSmith Speed ${targetSpeedKmh.toStringAsFixed(1)} km/h',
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

  Future<void> _write(
    List<int> bytes, {
    required String service,
    required String charUuid,
    required String label,
    bool logTx = true,
  }) async {
    final ch = _chars[service.toUpperCase()]?[charUuid.toUpperCase()];
    if (ch == null) {
      _log('ERR', '$label: characteristic $service/$charUuid not found');
      _notify();
      return;
    }
    final withoutResponse = !ch.properties.write;
    if (logTx) {
      final mode = withoutResponse ? 'no-resp' : 'resp';
      _log('TX', '[$label] $charUuid ($mode): ${hexString(bytes)}');
      _notify();
    }
    try {
      await ch.write(bytes, withoutResponse: withoutResponse);
    } catch (e) {
      _log('ERR', 'Write failed on $charUuid: $e');
      lastError = 'Write failed: $e';
      _notify();
    }
  }

  bool _checkWatchdog() {
    final ref = _lastRxAt ?? _pollingStartedAt;
    if (ref == null) return false;
    if (DateTime.now().difference(ref) > _watchdogTimeout) {
      _log('ERR', 'Connection stalled (no response for 5s); reconnecting...');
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

  void _handleValue(String service, String charUuid, List<int> data) {
    _lastRxAt = DateTime.now();
    final key = '$service/$charUuid';
    final isStreaming = key == 'FFF0/FFF1' || key == '1826/2ACD';
    final isFitShowNonStatus =
        key == 'FFF0/FFF1' && data.length >= 2 && data[1] != 0x51;

    final prev = _lastLoggedRx[key];
    final changed = prev == null || !listEquals(prev, data);
    if (!isStreaming || isFitShowNonStatus || changed) {
      _lastLoggedRx[key] = List<int>.from(data);
      _log('RX', '$key: ${hexString(data)}');
    }

    if (service == '180A') {
      readableCharacteristics[key] = _formatReadable(data);
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.featureUuid) {
      final desc = FtmsProtocol.decodeFeatures(data);
      readableCharacteristics[key] = desc;
      _log('INFO', 'FTMS Features: $desc');
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.speedRangeUuid) {
      final decoded = FtmsProtocol.decodeSupportedSpeedRange(data);
      if (decoded != null) {
        speedRange = decoded;
        targetSpeedKmh = decoded.clamp(targetSpeedKmh);
        _log(
          'INFO',
          'FTMS Speed Range: ${decoded.minKmh.toStringAsFixed(2)}–${decoded.maxKmh.toStringAsFixed(2)} km/h',
        );
      }
    } else if (service == FtmsProtocol.serviceUuid &&
        charUuid == FtmsProtocol.treadmillDataUuid) {
      final decoded = FtmsProtocol.decodeTreadmillData(data, telemetry);
      telemetry = _session.applyTelemetry(decoded);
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
          if (_pendingFtmsStart) {
            unawaited(_sendFtmsStartSequence());
          }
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
        speedRange = info.range;
        targetSpeedKmh = info.range.clamp(targetSpeedKmh);
        _log(
          'INFO',
          'FitShow Speed Range: ${info.range.minKmh.toStringAsFixed(1)}–${info.range.maxKmh.toStringAsFixed(1)} km/h',
        );
      } else if (info is FitShowInclineInfo) {
        _fitShowSupportsPauseV11 = info.supportsPauseV11;
        _log(
          'INFO',
          'FitShow Incline: ${info.minIncline}–${info.maxIncline}, v1.1 Pause: ${info.supportsPauseV11}',
        );
      } else {
        final decoded = FitShowProtocol.decodeFrame(data, telemetry);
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
          telemetry = _session.applyTelemetry(decoded);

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
        telemetry = _session.applyTelemetry(decoded);
        _syncTargetSpeedIfJoiningRunningBelt();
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
      _sessionSpeedSum += telemetry.speedKmh;
      _sessionSpeedSamples++;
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
    buf.writeln('Device: ${connectedDeviceName ?? 'Not connected'}');
    buf.writeln('Bluetooth State: $adapterStateLabel');
    buf.writeln('Active Protocol: ${activeProtocol.displayName}');
    buf.writeln(
      'Available Protocols: ${availableProtocols.map((p) => p.displayName).join(', ')}',
    );
    buf.writeln(
      'Speed Range: ${speedRange.minKmh.toStringAsFixed(2)}–${speedRange.maxKmh.toStringAsFixed(2)} km/h (step ${speedRange.incrementKmh.toStringAsFixed(2)})',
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
