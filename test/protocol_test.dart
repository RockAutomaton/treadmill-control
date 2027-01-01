import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:treadmill_control/models/daily_goal.dart';
import 'package:treadmill_control/models/device_profile.dart';
import 'package:treadmill_control/models/treadmill_types.dart';
import 'package:treadmill_control/models/workout_export.dart';
import 'package:treadmill_control/models/workout_history.dart';
import 'package:treadmill_control/models/workout_plan.dart';
import 'package:treadmill_control/models/workout_session_tracker.dart';
import 'package:treadmill_control/protocols/domyos_protocol.dart';
import 'package:treadmill_control/protocols/fitshow_protocol.dart';
import 'package:treadmill_control/protocols/ftms_protocol.dart';
import 'package:treadmill_control/protocols/heart_rate_protocol.dart';
import 'package:treadmill_control/protocols/kingsmith_protocol.dart';
import 'package:treadmill_control/protocols/protocol_registry.dart';
import 'package:treadmill_control/protocols/serial_ffe0_protocol.dart';
import 'package:treadmill_control/protocols/sole_protocol.dart';
import 'package:treadmill_control/services/treadmill_ble_controller.dart';
import 'package:treadmill_control/theme/app_theme.dart';

void main() {
  group('FitShowProtocol', () {
    test('encodes exact verified command frames', () {
      expect(FitShowProtocol.statusPollCommand(), [0x02, 0x51, 0x51, 0x03]);
      expect(
        FitShowProtocol.initUserCommand(),
        [0x02, 0x53, 0x00, 0x00, 0x00, 0x6E, 0x1E, 0x46, 0x65, 0x03],
      );
      expect(
        FitShowProtocol.infoSpeedCommand(),
        [0x02, 0x50, 0x02, 0x52, 0x03],
      );
      expect(
        FitShowProtocol.infoInclineCommand(),
        [0x02, 0x50, 0x03, 0x53, 0x03],
      );
      expect(
        FitShowProtocol.startCommand(),
        [0x02, 0x53, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x52, 0x03],
      );
      expect(FitShowProtocol.resumeV11Command(), [0x02, 0x53, 0x09, 0x5A, 0x03]);
      expect(FitShowProtocol.pauseCommand(supportsV11: false), [0x02, 0x53, 0x06, 0x55, 0x03]);
      expect(FitShowProtocol.pauseCommand(supportsV11: true), [0x02, 0x53, 0x0A, 0x59, 0x03]);
      expect(FitShowProtocol.stopCommand(), [0x02, 0x53, 0x03, 0x50, 0x03]);
      expect(
        FitShowProtocol.setTargetSpeedCommand(3.2, incline: 4),
        [0x02, 0x53, 0x02, 0x20, 0x04, 0x75, 0x03],
      );
    });

    test('decodes info frames and status frames safely', () {
      final speedInfo = FitShowProtocol.decodeInfoFrame(
        FitShowProtocol.wrapFrame([0x50, 0x02, 0x3C, 0x0A, 0x00]),
      );
      expect(speedInfo, isA<FitShowSpeedRangeInfo>());
      final range = (speedInfo! as FitShowSpeedRangeInfo).range;
      expect(range.minKmh, closeTo(1.0, 0.001));
      expect(range.maxKmh, closeTo(6.0, 0.001));

      final inclineInfo = FitShowProtocol.decodeInfoFrame(
        FitShowProtocol.wrapFrame([0x50, 0x03, 0x04, 0x00, 0x02, 0x00]),
      );
      expect(inclineInfo, isA<FitShowInclineInfo>());
      expect((inclineInfo! as FitShowInclineInfo).supportsPauseV11, isTrue);

      final runningFrame = FitShowProtocol.wrapFrame(
        [0x51, 0x03, 0x23, 0x04, 0x78, 0x00, 0xF4, 0x01, 0x2D, 0x00],
      );
      final decoded = FitShowProtocol.decodeFrame(
        runningFrame,
        const TreadmillTelemetry(),
      );
      expect(decoded, isNotNull);
      expect(decoded!.runState, TreadmillRunState.running);
      expect(decoded.speedKmh, closeTo(3.5, 0.001));
      expect(decoded.elapsedSeconds, 120);
      expect(decoded.distanceMeters, closeTo(500, 0.001));
      expect(decoded.calories, 45);

      final idle5 = FitShowProtocol.decodeFrame(
        [0x02, 0x51, 0x00, 0x51, 0x03],
        decoded,
      );
      expect(idle5!.runState, TreadmillRunState.idle);
      expect(idle5.speedKmh, 0);

      final start6 = FitShowProtocol.decodeFrame(
        [0x02, 0x51, 0x02, 0x03, 0x50, 0x03],
        idle5,
      );
      expect(start6!.runState, TreadmillRunState.starting);

      final bad = List<int>.from(runningFrame)..[runningFrame.length - 2] ^= 0xFF;
      expect(FitShowProtocol.decodeFrame(bad, const TreadmillTelemetry()), isNull);
    });
  });

  group('FtmsProtocol', () {
    test('encodes commands and decodes speed range and control responses', () {
      expect(FtmsProtocol.requestControlCommand(), [0x00]);
      expect(FtmsProtocol.startOrResumeCommand(), [0x07]);
      expect(FtmsProtocol.stopCommand(), [0x08, 0x01]);
      expect(FtmsProtocol.pauseCommand(), [0x08, 0x02]);
      expect(
        FtmsProtocol.setTargetSpeedCommand(
          3.5,
          range: const SpeedRange(minKmh: 0.5, maxKmh: 6.0, incrementKmh: 0.1),
        ),
        [0x02, 0x5E, 0x01],
      );

      final range = FtmsProtocol.decodeSupportedSpeedRange([0x64, 0x00, 0x58, 0x02, 0x0A, 0x00]);
      expect(range!.minKmh, closeTo(1.0, 0.001));
      expect(range.maxKmh, closeTo(6.0, 0.001));

      final resp = FtmsProtocol.decodeControlPointResponse([0x80, 0x00, 0x05]);
      expect(resp!.requestOpCode, 0x00);
      expect(resp.resultCode, FtmsProtocol.resultControlNotPermitted);
    });

    test('decodes treadmill data with inverted More Data bit', () {
      final bytes = [
        0x84, 0x04, // Distance | Energy | Elapsed (bit 0 = 0 -> speed present)
        0xA4, 0x01, // 4.20 km/h
        0xDC, 0x05, 0x00, // 1500m
        0x7B, 0x00, 0x00, 0x00, 0x00, // 123 kcal
        0x31, 0x01, // 305s
      ];
      final decoded = FtmsProtocol.decodeTreadmillData(bytes, const TreadmillTelemetry());
      expect(decoded.speedKmh, closeTo(4.2, 0.001));
      expect(decoded.distanceMeters, closeTo(1500, 0.001));
      expect(decoded.calories, 123);
      expect(decoded.elapsedSeconds, 305);
      expect(decoded.runState, TreadmillRunState.running);

      final omittedSpeed = FtmsProtocol.decodeTreadmillData(
        [0x05, 0x00, 0xE8, 0x03, 0x00],
        decoded,
      );
      expect(omittedSpeed.speedKmh, closeTo(4.2, 0.001));
      expect(omittedSpeed.distanceMeters, closeTo(1000, 0.001));

      final sentinelEnergy = FtmsProtocol.decodeTreadmillData(
        [0x81, 0x00, 0xFF, 0xFF, 0x00, 0x00, 0x00],
        decoded,
      );
      expect(sentinelEnergy.calories, 123);
    });

    test('decodes features safely', () {
      final text = FtmsProtocol.decodeFeatures([0x04, 0x16, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00]);
      expect(text, contains('SpeedTarget'));
      expect(text, contains('Inclination'));
      expect(text, contains('ElapsedTime'));
      expect(FtmsProtocol.decodeFeatures([0x01]), contains('raw='));
    });
  });

  group('KingSmithProtocol', () {
    test('encodes commands and decodes status frame', () {
      expect(KingSmithProtocol.queryStatusCommand(), [0xF7, 0xA2, 0x00, 0x00, 0xA2, 0xFD]);
      expect(KingSmithProtocol.manualModeCommand(), [0xF7, 0xA2, 0x02, 0x01, 0xA5, 0xFD]);
      expect(KingSmithProtocol.startCommand(), [0xF7, 0xA2, 0x04, 0x01, 0xA7, 0xFD]);
      expect(KingSmithProtocol.stopCommand(), [0xF7, 0xA2, 0x01, 0x00, 0xA3, 0xFD]);
      expect(KingSmithProtocol.setSpeedCommand(3.0), [0xF7, 0xA2, 0x01, 0x1E, 0xC1, 0xFD]);

      final frame = List<int>.filled(20, 0);
      frame[0] = 0xF8;
      frame[1] = 0xA2;
      frame[2] = 0x01;
      frame[3] = 28;
      frame[5] = 0x00;
      frame[6] = 0x01;
      frame[7] = 0x2C;
      frame[10] = 45;
      frame[19] = 0xFD;

      final decoded = KingSmithProtocol.decodeStatusFrame(frame, const TreadmillTelemetry());
      expect(decoded!.runState, TreadmillRunState.running);
      expect(decoded.speedKmh, closeTo(2.8, 0.001));
      expect(decoded.elapsedSeconds, 300);
      expect(decoded.distanceMeters, closeTo(450, 0.001));
    });
  });

  group('Helpers', () {
    test('normalizes UUIDs, parses hex, converts units, detects treadmills', () {
      expect(normalizeBleUuid('0000fff0-0000-1000-8000-00805f9b34fb'), 'FFF0');
      expect(
        normalizeBleUuid('d18d2c10-c44c-11e8-a355-529269fb1459'),
        'D18D2C10-C44C-11E8-A355-529269FB1459',
      );
      expect(parseHexString('02 51 51 03'), [0x02, 0x51, 0x51, 0x03]);
      expect(parseHexString('02 5'), isNull);
      expect(SpeedUnit.mph.toDisplay(1.609344), closeTo(1.0, 0.001));
      expect(SpeedUnit.kmh.formatPace(0.0), '--:--');
      expect(SpeedUnit.kmh.formatPace(0.2), '--:--');
      expect(SpeedUnit.kmh.formatPace(6.0), '10:00');
      expect(SpeedUnit.kmh.formatPace(3.0), '20:00');
      expect(SpeedUnit.mph.formatPace(1.609344), '60:00');
      expect(
        TreadmillDiscovery.isLikelyTreadmill(name: 'LJJ-07FDC3', advertisedServiceUuids: const []),
        isTrue,
      );
      expect(
        TreadmillDiscovery.isLikelyTreadmill(name: 'Headphones', advertisedServiceUuids: const ['180A']),
        isFalse,
      );
    });
  });

  group('WorkoutSessionTracker', () {
    test('syncs hardware time and preserves/accumulates totals across soft-pause', () {
      final tracker = WorkoutSessionTracker();

      var state = tracker.applyTelemetry(const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.0,
        elapsedSeconds: 30,
        distanceMeters: 50,
        calories: 10,
      ));
      expect(state.elapsedSeconds, 30);
      expect(state.distanceMeters, closeTo(50, 0.001));
      expect(state.calories, 10);

      // Soft-pause freezes totals even when hardware reports stopping/idle zeros
      tracker.beginSoftPause();
      expect(tracker.isSoftPaused, isTrue);
      state = tracker.applyTelemetry(const TreadmillTelemetry(
        runState: TreadmillRunState.stopping,
        speedKmh: 0,
        elapsedSeconds: 0,
        distanceMeters: 0,
        calories: 0,
      ));
      expect(state.runState, TreadmillRunState.paused);
      expect(state.elapsedSeconds, 30);
      expect(state.distanceMeters, closeTo(50, 0.001));
      expect(state.calories, 10);

      // Resume ignores stale pre-stop frame, then accumulates fresh hardware segment
      tracker.beginResume();
      state = tracker.applyTelemetry(const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.0,
        elapsedSeconds: 30,
        distanceMeters: 50,
        calories: 10,
      ));
      expect(state.elapsedSeconds, 30);

      state = tracker.applyTelemetry(const TreadmillTelemetry(
        runState: TreadmillRunState.running,
        speedKmh: 3.0,
        elapsedSeconds: 1,
        distanceMeters: 12,
        calories: 2,
      ));
      expect(state.elapsedSeconds, 31);
      expect(state.distanceMeters, closeTo(62, 0.001));
      expect(state.calories, 12);

      // Explicit reset clears everything
      tracker.reset();
      expect(tracker.isSoftPaused, isFalse);
      expect(tracker.totalElapsedSeconds, 0);
      expect(tracker.totalDistanceMeters, 0);
      expect(tracker.totalCalories, 0);
    });

    test('falls back to wall-clock tick when hardware elapsed stays zero', () {
      final tracker = WorkoutSessionTracker();
      final t0 = DateTime(2027, 1, 1, 8, 0, 0);

      var state = tracker.applyTelemetry(
        const TreadmillTelemetry(
          runState: TreadmillRunState.running,
          speedKmh: 2.5,
          elapsedSeconds: 0,
        ),
        now: t0,
      );
      expect(state.elapsedSeconds, 0);

      final ticked = tracker.tick(state, now: t0.add(const Duration(seconds: 7)));
      expect(ticked, isNotNull);
      expect(ticked!.elapsedSeconds, 7);
    });
  });

  group('WorkoutPlan & WorkoutRunner', () {
    test('round-trips JSON serialization and creates quick timers', () {
      final quick = WorkoutPlan.quickTimer(minutes: 30, speedKmh: 2.5);
      expect(quick.totalDurationSeconds, 1800);
      expect(quick.isSingleTimer, isTrue);

      final encoded = WorkoutPlan.encodeList([quick]);
      final decoded = WorkoutPlan.decodeList(encoded);
      expect(decoded.length, 1);
      expect(decoded.first.name, '30 min Timer');
      expect(decoded.first.segments.first.durationSeconds, 1800);
      expect(decoded.first.segments.first.speedKmh, closeTo(2.5, 0.001));
    });

    test('ticks only when belt is running, transitions intervals, and completes', () {
      const plan = WorkoutPlan(
        id: 'test_intervals',
        name: 'Test Intervals',
        segments: [
          WorkoutSegment(label: 'Warm-up', durationSeconds: 2, speedKmh: 2.0),
          WorkoutSegment(label: 'Brisk', durationSeconds: 2, speedKmh: 4.0),
        ],
      );

      final runner = WorkoutRunner()..load(plan);
      expect(runner.totalRemainingSeconds, 4);
      expect(runner.progress, closeTo(0.0, 0.001));

      // Does not count down while belt is stopped/paused
      expect(runner.tick(isBeltRunning: false).event, WorkoutTickEvent.none);
      expect(runner.totalRemainingSeconds, 4);

      expect(runner.tick(isBeltRunning: true).event, WorkoutTickEvent.none);
      expect(runner.totalRemainingSeconds, 3);

      final transition = runner.tick(isBeltRunning: true);
      expect(transition.event, WorkoutTickEvent.segmentChanged);
      expect(transition.newSegment!.label, 'Brisk');
      expect(transition.newSegment!.speedKmh, closeTo(4.0, 0.001));
      expect(runner.currentSegmentIndex, 1);
      expect(runner.totalRemainingSeconds, 2);

      expect(runner.tick(isBeltRunning: true).event, WorkoutTickEvent.none);
      final done = runner.tick(isBeltRunning: true);
      expect(done.event, WorkoutTickEvent.completed);
      expect(runner.hasActivePlan, isFalse);
      expect(runner.hasCompleted, isTrue);
      expect(runner.completedPlanName, 'Test Intervals');
    });

    test('skipToNextSegment advances cleanly and returns null on last', () {
      final runner = WorkoutRunner()..load(WorkoutPlan.builtInPlans[1]);
      final next = runner.skipToNextSegment();
      expect(next, isNotNull);
      expect(runner.currentSegmentIndex, 1);

      while (runner.skipToNextSegment() != null) {}
      expect(runner.currentSegmentIndex, WorkoutPlan.builtInPlans[1].segments.length - 1);
      expect(runner.skipToNextSegment(), isNull);
    });
  });

  group('WorkoutHistory', () {
    test('round-trips JSON and computes weekly and all-time stats', () {
      final now = DateTime(2027, 1, 10, 9, 0);
      final recent = WorkoutSessionRecord(
        id: '1',
        startedAt: now.subtract(const Duration(hours: 2)),
        endedAt: now.subtract(const Duration(hours: 1, minutes: 30)),
        durationSeconds: 1800,
        distanceMeters: 2000,
        calories: 150,
        avgSpeedKmh: 4.0,
        maxSpeedKmh: 4.5,
        workoutName: '30 min Steady Walk',
        completedPlan: true,
      );
      final older = WorkoutSessionRecord(
        id: '2',
        startedAt: now.subtract(const Duration(days: 10)),
        endedAt: now.subtract(const Duration(days: 10)).add(const Duration(minutes: 20)),
        durationSeconds: 1200,
        distanceMeters: 1000,
        calories: 80,
        avgSpeedKmh: 3.0,
        maxSpeedKmh: 3.5,
        workoutName: 'Free Walk',
      );

      final decoded = WorkoutSessionRecord.decodeList(
        WorkoutSessionRecord.encodeList([recent, older]),
      );
      expect(decoded.length, 2);
      expect(decoded.first.workoutName, '30 min Steady Walk');
      expect(decoded.first.completedPlan, isTrue);

      final stats = WorkoutHistoryStats.fromRecords(decoded, now: now);
      expect(stats.totalWorkouts, 2);
      expect(stats.totalSeconds, 3000);
      expect(stats.totalDistanceMeters, closeTo(3000, 0.001));
      expect(stats.totalCalories, 230);
      expect(stats.weekWorkouts, 1);
      expect(stats.weekSeconds, 1800);
      expect(stats.weekDistanceMeters, closeTo(2000, 0.001));
      expect(stats.weekCalories, 150);

      final csv = WorkoutSessionRecord.toCsv(decoded);
      expect(csv, contains('started_at,ended_at,workout_name,duration_seconds'));
      expect(csv, contains('"30 min Steady Walk"'));
      expect(csv, contains('2.000'));
    });
  });

  group('AppThemePreset', () {
    test('round-trips storage keys and builds light and dark themes', () {
      for (final preset in AppThemePreset.values) {
        expect(AppThemePreset.fromStorage(preset.storageKey), preset);
        expect(
          preset.iconAssetPath,
          'assets/icon/icon_${preset.storageKey}.png',
        );
        final light = preset.buildTheme(Brightness.light);
        final dark = preset.buildTheme(Brightness.dark);
        expect(light.brightness, Brightness.light);
        expect(dark.brightness, Brightness.dark);
        expect(light.useMaterial3, isTrue);
        expect(dark.useMaterial3, isTrue);
      }
      expect(AppThemePreset.fromStorage('unknown'), AppThemePreset.emerald);
      expect(
        AppThemePreset.oled.buildTheme(Brightness.dark).scaffoldBackgroundColor,
        const Color(0xFF000000),
      );
    });
  });

  group('DemoMode', () {
    test('isolates demo history and preserves speed safety invariants', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      expect(ble.isDemoMode, isFalse);
      expect(ble.workoutHistory, isEmpty);

      await ble.enterDemoMode(startRunning: false, tickTimer: false);
      expect(ble.isDemoMode, isTrue);
      expect(ble.isConnected, isTrue);
      expect(ble.visibleHistory, isNotEmpty);
      expect(ble.workoutHistory, isEmpty); // real history untouched

      // Safety invariant: setting speed from idle must NOT start the belt
      await ble.setSpeed(4.0);
      expect(ble.targetSpeedKmh, closeTo(4.0, 0.001));
      expect(ble.telemetry.runState, TreadmillRunState.idle);
      expect(ble.telemetry.speedKmh, 0);

      // Start -> Pause -> Stop lifecycle
      await ble.start();
      expect(ble.telemetry.runState, TreadmillRunState.running);
      expect(ble.telemetry.speedKmh, closeTo(4.0, 0.001));

      await ble.pause();
      expect(ble.telemetry.runState, TreadmillRunState.paused);
      expect(ble.telemetry.speedKmh, 0);

      await ble.stop();
      expect(ble.telemetry.runState, TreadmillRunState.idle);

      final csv = ble.exportHistoryCsv();
      expect(csv, contains('started_at,ended_at,workout_name'));

      ble.exitDemoMode();
      expect(ble.isDemoMode, isFalse);
      expect(ble.isConnected, isFalse);
      expect(ble.visibleHistory, isEmpty);
      expect(ble.workoutHistory, isEmpty);
    });

    test('simulates incline treadmill safely and hides controls when disabled', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      await ble.enterDemoMode(
        startRunning: false,
        simulateIncline: true,
        tickTimer: false,
      );
      expect(ble.inclineRange.isSupported, isTrue);
      expect(ble.inclineRange.minPercent, 0);
      expect(ble.inclineRange.maxPercent, 12);

      // Safety invariant: setting incline from idle must NOT start belt
      await ble.setIncline(6.2);
      expect(ble.targetInclinePercent, closeTo(6.0, 0.001)); // snapped to 0.5
      expect(ble.telemetry.runState, TreadmillRunState.idle);
      expect(ble.telemetry.inclinePercent, 0);

      // Start applies target incline; setSpeed preserves it
      await ble.start();
      expect(ble.telemetry.runState, TreadmillRunState.running);
      expect(ble.telemetry.inclinePercent, closeTo(6.0, 0.001));

      await ble.setSpeed(3.5);
      expect(ble.telemetry.speedKmh, closeTo(3.5, 0.001));
      expect(ble.telemetry.inclinePercent, closeTo(6.0, 0.001));

      await ble.adjustIncline(1.5);
      expect(ble.targetInclinePercent, closeTo(7.5, 0.001));
      expect(ble.telemetry.inclinePercent, closeTo(7.5, 0.001));

      // Disabling simulated incline hides it cleanly
      ble.setDemoSimulateIncline(false);
      expect(ble.inclineRange.isSupported, isFalse);
      expect(ble.targetInclinePercent, 0);
      expect(ble.telemetry.inclinePercent, 0);
    });
  });

  group('Incline support', () {
    test('InclineRange clamps, snaps, and selects neat presets', () {
      expect(InclineRange.unsupported.isSupported, isFalse);
      expect(InclineRange.unsupported.presets, isEmpty);

      final range = InclineRange.safe(
        minPercent: -3.0,
        maxPercent: 15.0,
        incrementPercent: 0.5,
      );
      expect(range.isSupported, isTrue);
      expect(range.clamp(-5), -3.0);
      expect(range.clamp(20), 15.0);
      expect(range.snap(3.24), closeTo(3.0, 0.001));
      expect(range.snap(3.26), closeTo(3.5, 0.001));
      expect(range.presets, contains(0.0));
      expect(range.presets, contains(15.0));
      expect(range.presets.length, lessThanOrEqualTo(6));
    });

    test('FitShow encodes and decodes signed incline/decline bytes', () {
      final posCmd = FitShowProtocol.setTargetSpeedCommand(3.0, incline: 8);
      expect(posCmd[4], 8);

      final negCmd = FitShowProtocol.setTargetSpeedCommand(3.0, incline: -3);
      expect(negCmd[4], 0xFD); // signed int8 -3

      final runningDecline = FitShowProtocol.wrapFrame(
        [0x51, 0x03, 0x1E, 0xFD, 0x3C, 0x00, 0x32, 0x00, 0x0A, 0x00],
      );
      final decoded = FitShowProtocol.decodeFrame(
        runningDecline,
        const TreadmillTelemetry(),
      );
      expect(decoded!.inclinePercent, closeTo(-3.0, 0.001));
    });

    test('FTMS encodes target inclination and decodes 2AD5 & 2ACC target bit', () {
      expect(
        FtmsProtocol.setTargetInclinationCommand(5.5),
        [0x03, 0x37, 0x00],
      );
      expect(
        FtmsProtocol.setTargetInclinationCommand(0.0),
        [0x03, 0x00, 0x00],
      );
      expect(
        FtmsProtocol.setTargetInclinationCommand(-2.5),
        [0x03, 0xE7, 0xFF],
      );

      // 2AD5: min=-2.0% (0xFFEC), max=15.0% (0x0096), inc=0.5% (0x0005)
      final range = FtmsProtocol.decodeSupportedInclineRange(
        [0xEC, 0xFF, 0x96, 0x00, 0x05, 0x00],
      );
      expect(range, isNotNull);
      expect(range!.minPercent, closeTo(-2.0, 0.001));
      expect(range.maxPercent, closeTo(15.0, 0.001));
      expect(range.incrementPercent, closeTo(0.5, 0.001));
      expect(FtmsProtocol.decodeSupportedInclineRange([0x01, 0x02]), isNull);

      // 2ACC target bit 1 = InclineTarget
      expect(
        FtmsProtocol.supportsInclineTarget(
          [0x00, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00],
        ),
        isTrue,
      );
      expect(
        FtmsProtocol.supportsInclineTarget(
          [0x04, 0x16, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00],
        ),
        isFalse,
      );
    });

    test('WorkoutSegment inclinePercent and history elevation round-trip', () {
      const plan = WorkoutPlan(
        id: 'hill_test',
        name: 'Hill Test',
        segments: [
          WorkoutSegment(
            label: 'Climb',
            durationSeconds: 180,
            speedKmh: 3.5,
            inclinePercent: 6.0,
          ),
          WorkoutSegment(
            label: 'Flat',
            durationSeconds: 120,
            speedKmh: 3.0,
          ),
        ],
      );
      final decodedPlan = WorkoutPlan.decodeList(WorkoutPlan.encodeList([plan]));
      expect(decodedPlan.first.segments[0].inclinePercent, closeTo(6.0, 0.001));
      expect(decodedPlan.first.segments[1].inclinePercent, isNull);

      // Built-in Hill Climb plan exists
      expect(
        WorkoutPlan.builtInPlans.any((p) => p.id == 'builtin_hill_climb_20'),
        isTrue,
      );

      final rec = WorkoutSessionRecord(
        id: 'elev_1',
        startedAt: DateTime(2027, 1, 1, 8, 0),
        endedAt: DateTime(2027, 1, 1, 8, 20),
        durationSeconds: 1200,
        distanceMeters: 1000,
        calories: 95,
        avgSpeedKmh: 3.0,
        maxSpeedKmh: 3.5,
        workoutName: '20 min Hill Climb',
        completedPlan: true,
        elevationGainMeters: 48.5,
        maxInclinePercent: 9.0,
      );
      final decodedRec =
          WorkoutSessionRecord.decodeList(WorkoutSessionRecord.encodeList([rec]));
      expect(decodedRec.first.elevationGainMeters, closeTo(48.5, 0.001));
      expect(decodedRec.first.maxInclinePercent, closeTo(9.0, 0.001));

      final csv = WorkoutSessionRecord.toCsv(decodedRec);
      expect(csv, contains('elevation_gain_m,max_incline_percent'));
      expect(csv, contains('48.5,9.0'));
    });
  });

  group('WorkoutExport & Backup', () {
    test('generates filenames, pretty JSON, valid TCX XML, and imports safely', () async {
      final walkA = WorkoutSessionRecord(
        id: 'exp_1',
        startedAt: DateTime.utc(2027, 1, 5, 8, 30),
        endedAt: DateTime.utc(2027, 1, 5, 9, 0),
        durationSeconds: 1800,
        distanceMeters: 2100,
        calories: 140,
        avgSpeedKmh: 4.2,
        maxSpeedKmh: 5.4,
        workoutName: 'Hills & Speed <Test>',
        completedPlan: true,
        elevationGainMeters: 42.5,
        maxInclinePercent: 6.0,
      );
      final walkB = WorkoutSessionRecord(
        id: 'exp_2',
        startedAt: DateTime.utc(2027, 1, 6, 7, 15),
        endedAt: DateTime.utc(2027, 1, 6, 7, 35),
        durationSeconds: 1200,
        distanceMeters: 1200,
        calories: 70,
        avgSpeedKmh: 3.6,
        maxSpeedKmh: 4.0,
        workoutName: 'Morning Walk',
      );

      expect(
        WorkoutExport.filenameFor(
          WorkoutExportFormat.csv,
          now: DateTime(2027, 1, 6),
        ),
        'treadmill-history-2027-01-06.csv',
      );
      expect(
        WorkoutExport.filenameFor(
          WorkoutExportFormat.tcx,
          now: DateTime(2027, 1, 6, 7, 15),
          singleWalk: true,
        ),
        'treadmill-walk-2027-01-06-0715.tcx',
      );

      // JSON backup round-trip (wrapped format)
      final jsonText = WorkoutExport.toPrettyJson([walkA, walkB]);
      expect(jsonText, contains('"schemaVersion": 1'));
      final parsedWrapped = WorkoutExport.parseBackupJson(jsonText);
      expect(parsedWrapped, isNotNull);
      expect(parsedWrapped!.length, 2);
      expect(parsedWrapped.first.workoutName, 'Hills & Speed <Test>');

      // Raw array fallback & invalid JSON safety
      final parsedRaw =
          WorkoutExport.parseBackupJson(WorkoutSessionRecord.encodeList([walkA]));
      expect(parsedRaw!.length, 1);
      expect(WorkoutExport.parseBackupJson('not json'), isNull);
      expect(WorkoutExport.parseBackupJson('{"other": 1}'), isNull);

      // TCX XML structure & escaping
      final tcx = WorkoutExport.toTcx([walkA]);
      expect(tcx, contains('<?xml version="1.0" encoding="UTF-8"?>'));
      expect(tcx, contains('<TrainingCenterDatabase'));
      expect(tcx, contains('<Activity Sport="Running">'));
      expect(tcx, contains('<Id>2027-01-05T08:30:00.000Z</Id>'));
      expect(tcx, contains('<TotalTimeSeconds>1800</TotalTimeSeconds>'));
      expect(tcx, contains('<DistanceMeters>2100.0</DistanceMeters>'));
      expect(tcx, contains('<MaximumSpeed>1.500</MaximumSpeed>'));
      expect(tcx, contains('<Calories>140</Calories>'));
      expect(tcx, contains('<AltitudeMeters>42.5</AltitudeMeters>'));
      expect(tcx, contains('<Notes>Hills &amp; Speed &lt;Test&gt;</Notes>'));

      // Deduplicating merge & ordering (newest first)
      final dupByTime = WorkoutSessionRecord(
        id: 'different_id',
        startedAt: walkA.startedAt,
        endedAt: walkA.endedAt,
        durationSeconds: walkA.durationSeconds,
        distanceMeters: walkA.distanceMeters,
        calories: walkA.calories,
        avgSpeedKmh: walkA.avgSpeedKmh,
        maxSpeedKmh: walkA.maxSpeedKmh,
        workoutName: walkA.workoutName,
      );
      final merged = WorkoutExport.mergeRecords(
        existing: [walkA],
        incoming: [walkA, dupByTime, walkB],
      );
      expect(merged.added, 1);
      expect(merged.skipped, 2);
      expect(merged.merged.map((r) => r.id).toList(), ['exp_2', 'exp_1']);

      // Controller import integration (in-memory demo mode)
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      await ble.enterDemoMode(tickTimer: false);
      final before = ble.visibleHistory.length;
      final bad = ble.importHistoryFromJson('{bad');
      expect(bad.valid, isFalse);
      final ok = ble.importHistoryFromJson(jsonText);
      expect(ok.valid, isTrue);
      expect(ok.added, 2);
      expect(ble.visibleHistory.length, before + 2);
    });
  });

  group('v1.2.0 Protocols, HR, Profiles & Daily Goals', () {
    test('KingSmith supports auto, standby, and max speed commands', () {
      expect(KingSmithProtocol.autoModeCommand(), [0xF7, 0xA2, 0x02, 0x00, 0xA4, 0xFD]);
      expect(KingSmithProtocol.standbyModeCommand(), [0xF7, 0xA2, 0x02, 0x02, 0xA6, 0xFD]);
      expect(KingSmithProtocol.setMaxSpeedCommand(6.0), [0xF7, 0xA2, 0x03, 0x3C, 0xE1, 0xFD]);
    });

    test('SerialFfe0Protocol mirrors FitShow framing on FFE0 UUIDs', () {
      expect(SerialFfe0Protocol.serviceUuid, 'FFE0');
      expect(SerialFfe0Protocol.statusPollCommand(), FitShowProtocol.statusPollCommand());
      expect(SerialFfe0Protocol.startCommand(), FitShowProtocol.startCommand());
      expect(SerialFfe0Protocol.stopCommand(), FitShowProtocol.stopCommand());
    });

    test('SoleProtocol encodes commands and decodes device info & workout data', () {
      expect(SoleProtocol.startCommand(), [0x5B, 0x02, 0x02, 0x02, 0x5D]);
      expect(SoleProtocol.pauseCommand(), [0x5B, 0x02, 0x02, 0x03, 0x5D]);
      expect(SoleProtocol.stopCommand(), [0x5B, 0x02, 0x02, 0x04, 0x5D]);
      expect(SoleProtocol.setSpeedCommand(4.5), [0x5B, 0x02, 0x11, 45, 0x5D]);
      expect(SoleProtocol.setInclineCommand(6.0), [0x5B, 0x02, 0x12, 6, 0x5D]);

      final info = SoleProtocol.decodeDeviceInfo(
        SoleProtocol.wrapFrame([0xF0, 0x01, 0x00, 120, 10, 15, 0x00]),
      );
      expect(info, isNotNull);
      expect(info!.speedRange.minKmh, closeTo(1.0, 0.001));
      expect(info.speedRange.maxKmh, closeTo(12.0, 0.001));
      expect(info.inclineRange.maxPercent, closeTo(15.0, 0.001));

      final data = SoleProtocol.decodeWorkoutData(
        SoleProtocol.wrapFrame([0x06, 5, 30, 0x00, 50, 0x00, 42, 128, 45, 6, 0x00]),
        const TreadmillTelemetry(),
      );
      expect(data, isNotNull);
      expect(data!.elapsedSeconds, 330);
      expect(data.distanceMeters, closeTo(500, 0.001));
      expect(data.calories, 42);
      expect(data.heartRateBpm, 128);
      expect(data.speedKmh, closeTo(4.5, 0.001));
      expect(data.inclinePercent, closeTo(6.0, 0.001));
    });

    test('DomyosProtocol wraps checksums and decodes status frame', () {
      final target = DomyosProtocol.setTargetCommand(3.5, 4.0);
      expect(target.first, 0xF0);
      expect(target[1], 0xAD);

      final status = DomyosProtocol.wrapFrame(
        [0xBC, 35, 4, 0x01, 0xF4, 0x00, 38, 0x01, 0x2C, 2],
      );
      final decoded = DomyosProtocol.decodeStatusFrame(
        status,
        const TreadmillTelemetry(),
      );
      expect(decoded, isNotNull);
      expect(decoded!.runState, TreadmillRunState.running);
      expect(decoded.speedKmh, closeTo(3.5, 0.001));
      expect(decoded.inclinePercent, closeTo(4.0, 0.001));
      expect(decoded.distanceMeters, closeTo(500, 0.001));
      expect(decoded.calories, 38);
      expect(decoded.elapsedSeconds, 300);

      final corrupted = List<int>.from(status)..[status.length - 1] ^= 0xFF;
      expect(DomyosProtocol.decodeStatusFrame(corrupted, const TreadmillTelemetry()), isNull);
    });

    test('HeartRateProtocol decodes 8-bit, 16-bit, contact, RR intervals & zones', () {
      final s8 = HeartRateProtocol.decodeMeasurement([0x06, 124]);
      expect(s8!.bpm, 124);
      expect(s8.sensorContact, isTrue);

      final s16 = HeartRateProtocol.decodeMeasurement([0x15, 0x9C, 0x00, 0x00, 0x04]);
      expect(s16!.bpm, 156);
      expect(s16.sensorContact, isFalse);
      expect(s16.rrIntervalsMs, [1000]);

      expect(HeartRateProtocol.zoneLabel(80), 'Rest');
      expect(HeartRateProtocol.zoneLabel(105), 'Warm-up');
      expect(HeartRateProtocol.zoneLabel(125), 'Fat Burn');
      expect(HeartRateProtocol.zoneLabel(145), 'Cardio');
      expect(HeartRateProtocol.zoneLabel(170), 'Peak');
    });

    test('ProtocolRegistry detects and orders all 6 protocols with overrides', () {
      final huaweiFtms = ProtocolRegistry.detectProtocols(
        deviceName: 'FS-C3FD07',
        servicesAndChars: {
          'FFF0': {'FFF1', 'FFF2'},
          '1826': {'2AD9', '2ACD', FtmsProtocol.huaweiExtensionUuid},
        },
      );
      expect(huaweiFtms.first, TreadmillProtocol.fitShow);
      expect(huaweiFtms, contains(TreadmillProtocol.ftms));

      final domyos = ProtocolRegistry.detectProtocols(
        deviceName: 'Domyos-TC-T900',
        servicesAndChars: {
          SoleProtocol.serviceUuid: {SoleProtocol.notifyUuid, SoleProtocol.writeUuid},
        },
      );
      expect(domyos.first, TreadmillProtocol.domyos);

      final soleOverride = ProtocolRegistry.detectProtocols(
        deviceName: 'Domyos-TC-T900',
        servicesAndChars: {
          SoleProtocol.serviceUuid: {SoleProtocol.notifyUuid, SoleProtocol.writeUuid},
        },
        preferredProtocol: TreadmillProtocol.sole,
      );
      expect(soleOverride.first, TreadmillProtocol.sole);
    });

    test('DeviceProfile round-trips JSON map', () {
      const profile = DeviceProfile(
        deviceId: 'dev_1',
        preferredProtocol: TreadmillProtocol.sole,
        hardwareReportsMph: true,
        forceSoftPause: true,
        customMaxSpeedKmh: 10.0,
        disableIncline: true,
      );
      final encoded = DeviceProfile.encodeMap({'dev_1': profile});
      final decoded = DeviceProfile.decodeMap(encoded);
      expect(decoded['dev_1']?.preferredProtocol, TreadmillProtocol.sole);
      expect(decoded['dev_1']?.hardwareReportsMph, isTrue);
      expect(decoded['dev_1']?.forceSoftPause, isTrue);
      expect(decoded['dev_1']?.customMaxSpeedKmh, closeTo(10.0, 0.001));
      expect(decoded['dev_1']?.disableIncline, isTrue);
    });

    test('DailyGoalProgress computes today ring and streaks', () {
      final now = DateTime(2027, 1, 10, 12, 0);
      WorkoutSessionRecord mk(int daysAgo, int sec) => WorkoutSessionRecord(
            id: 'g_${daysAgo}_$sec',
            startedAt: now.subtract(Duration(days: daysAgo)),
            endedAt: now.subtract(Duration(days: daysAgo)).add(Duration(seconds: sec)),
            durationSeconds: sec,
            distanceMeters: 1000,
            calories: 50,
            avgSpeedKmh: 3.0,
            maxSpeedKmh: 3.5,
            workoutName: 'Walk',
          );

      final records = [
        mk(0, 900), // 15m today (+ active 900s = 30m met!)
        mk(1, 1800), // 30m yesterday
        mk(2, 1800), // 30m 2 days ago
        mk(5, 1800), // older isolated day
      ];

      final progress = DailyGoalProgress.compute(
        records,
        targetMinutes: 30,
        activeSessionSeconds: 900,
        now: now,
      );
      expect(progress.metToday, isTrue);
      expect(progress.todayMinutes, 30);
      expect(progress.progress, closeTo(1.0, 0.001));
      expect(progress.currentStreakDays, 3);
      expect(progress.bestStreakDays, 3);
    });

    test('TCX and CSV include heart rate fields when present', () {
      final rec = WorkoutSessionRecord(
        id: 'hr_1',
        startedAt: DateTime.utc(2027, 1, 8, 9, 0),
        endedAt: DateTime.utc(2027, 1, 8, 9, 30),
        durationSeconds: 1800,
        distanceMeters: 2000,
        calories: 145,
        avgSpeedKmh: 4.0,
        maxSpeedKmh: 4.8,
        workoutName: 'Zone 2 Walk',
        avgHeartRateBpm: 126,
        maxHeartRateBpm: 138,
      );
      final tcx = WorkoutExport.toTcx([rec]);
      expect(tcx, contains('<AverageHeartRateBpm><Value>126</Value></AverageHeartRateBpm>'));
      expect(tcx, contains('<MaximumHeartRateBpm><Value>138</Value></MaximumHeartRateBpm>'));
      final csv = WorkoutSessionRecord.toCsv([rec]);
      expect(csv, contains('avg_hr_bpm,max_hr_bpm'));
      expect(csv, contains(',126,138'));
    });
  });
}
