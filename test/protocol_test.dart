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

  group('Controller & Protocol Fallback', () {
    test('preserves speed and incline safety invariants from idle', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        previewInclineRange: const InclineRange(
          minPercent: 0,
          maxPercent: 12,
          incrementPercent: 0.5,
        ),
      );
      expect(ble.isConnected, isTrue);
      expect(ble.inclineRange.isSupported, isTrue);

      // Safety invariant: setting speed or incline from idle must NOT start the belt
      await ble.setSpeed(4.0);
      await ble.setIncline(6.2);
      expect(ble.targetSpeedKmh, closeTo(4.0, 0.001));
      expect(ble.targetInclinePercent, closeTo(6.0, 0.001)); // snapped to 0.5
      expect(ble.telemetry.runState, TreadmillRunState.idle);
      expect(ble.telemetry.speedKmh, 0);
      expect(ble.telemetry.inclinePercent, 0);

      // Unsupported incline ignores incline adjustments
      ble.seedPreviewState(previewInclineRange: InclineRange.unsupported);
      expect(ble.inclineRange.isSupported, isFalse);
      await ble.setIncline(5.0);
      expect(ble.targetInclinePercent, 0);
    });

    test('FTMS 0x05 Control Not Permitted auto-falls back to FitShow', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms, TreadmillProtocol.fitShow],
      );
      ble.lastError = 'stale error';

      // FTMS response: 0x80 (Response), 0x00 (Request Control), 0x05 (Control Not Permitted)
      ble.handleCharacteristicValueForTest(
        FtmsProtocol.serviceUuid,
        FtmsProtocol.controlPointUuid,
        const [0x80, 0x00, 0x05],
      );
      await Future<void>.delayed(Duration.zero);

      expect(ble.activeProtocol, TreadmillProtocol.fitShow);
      expect(ble.lastError, isNull);
    });

    test('FTMS 0x05 on FTMS-only treadmill shows clear error message', () {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms],
      );

      ble.handleCharacteristicValueForTest(
        FtmsProtocol.serviceUuid,
        FtmsProtocol.controlPointUuid,
        const [0x80, 0x00, 0x05],
      );

      expect(ble.activeProtocol, TreadmillProtocol.ftms);
      expect(ble.lastError, isNotNull);
      expect(ble.lastError, contains('Control Not Permitted'));
      expect(ble.lastError, contains('power-cycle'));
    });

    test('selectProtocol clears stale lastError immediately', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms, TreadmillProtocol.fitShow],
      );
      ble.lastError = 'previous protocol error';

      await ble.selectProtocol(TreadmillProtocol.fitShow);
      expect(ble.activeProtocol, TreadmillProtocol.fitShow);
      expect(ble.lastError, isNull);
    });

    test('FTMS 2ACD syncs speed and incline when joining a running treadmill', () {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms],
        previewInclineRange: const InclineRange(
          minPercent: 0,
          maxPercent: 15,
          incrementPercent: 0.5,
        ),
        targetSpeed: 2.0,
        targetIncline: 0.0,
      );

      // flags=0x0008 (speed present, inclination+ramp present), speed=420 (4.2 km/h), incline=55 (5.5%), ramp=0
      ble.handleCharacteristicValueForTest(
        FtmsProtocol.serviceUuid,
        FtmsProtocol.treadmillDataUuid,
        const [0x08, 0x00, 0xA4, 0x01, 0x37, 0x00, 0x00, 0x00],
      );

      expect(ble.telemetry.speedKmh, closeTo(4.2, 0.001));
      expect(ble.telemetry.inclinePercent, closeTo(5.5, 0.001));
      expect(ble.targetSpeedKmh, closeTo(4.2, 0.001));
      expect(ble.targetInclinePercent, closeTo(5.5, 0.001));
    });

    test('syncs incline even when telemetry arrives before incline range discovery', () {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        protocol: TreadmillProtocol.fitShow,
        protocols: const [TreadmillProtocol.fitShow],
        previewInclineRange: InclineRange.unsupported,
        targetIncline: 0.0,
      );

      // Running FitShow status frame (0x51, state=0x03 running, speed=3.0 km/h, incline=6%)
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        FitShowProtocol.wrapFrame([
          0x51,
          0x03,
          30,
          6,
          0x10, 0x00, // elapsed
          0x20, 0x00, // distance
          0x05, 0x00, // calories
          0x00,
        ]),
      );
      expect(ble.telemetry.inclinePercent, closeTo(6.0, 0.001));
      expect(ble.inclineRange.isSupported, isFalse);

      // Now receive FitShow incline info frame (0x50, 0x03, max=12, min=0)
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        FitShowProtocol.wrapFrame([0x50, 0x03, 12, 0]),
      );
      expect(ble.inclineRange.isSupported, isTrue);
      expect(ble.targetInclinePercent, closeTo(6.0, 0.001));
    });

    test('follows external incline changes without fighting app ramp commands', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      ble.seedPreviewState(
        protocol: TreadmillProtocol.fitShow,
        protocols: const [TreadmillProtocol.fitShow],
        previewInclineRange: InclineRange.unsupported,
      );

      List<int> fitShowStatus(int state, int speedTenths, int incline) =>
          FitShowProtocol.wrapFrame([
            0x51,
            state,
            speedTenths,
            incline,
            0x10, 0x00,
            0x20, 0x00,
            0x05, 0x00,
            0x00,
          ]);

      // Discover range 0–12% and initial running incline 6%
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        FitShowProtocol.wrapFrame([0x50, 0x03, 12, 0]),
      );
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x03, 30, 6),
      );
      expect(ble.targetInclinePercent, closeTo(6.0, 0.001));

      // External remote press changes incline to 8% -> slider follows
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x03, 30, 8),
      );
      expect(ble.targetInclinePercent, closeTo(8.0, 0.001));

      // User commands 10% from app; intermediate ramp packet (9%) must NOT yank slider back
      await ble.setIncline(10.0);
      expect(ble.targetInclinePercent, closeTo(10.0, 0.001));
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x03, 30, 9),
      );
      expect(ble.targetInclinePercent, closeTo(10.0, 0.001));

      // Target reached (10%), then remote changes to 4% -> slider follows again
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x03, 30, 10),
      );
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x03, 30, 4),
      );
      expect(ble.targetInclinePercent, closeTo(4.0, 0.001));

      // Idle pre-set safety: setting 5% while idle at 0% is preserved across idle 0% polls
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x00, 0, 0),
      );
      expect(ble.targetInclinePercent, 0.0);
      await ble.setIncline(5.0);
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        fitShowStatus(0x00, 0, 0),
      );
      expect(ble.targetInclinePercent, closeTo(5.0, 0.001));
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

      // Controller import integration
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      final before = ble.workoutHistory.length;
      final bad = ble.importHistoryFromJson('{bad');
      expect(bad.valid, isFalse);
      final ok = ble.importHistoryFromJson(jsonText);
      expect(ok.valid, isTrue);
      expect(ok.added, 2);
      expect(ble.workoutHistory.length, before + 2);
    });
  });

  group('v1.2.0 Protocols, Profiles & Daily Goals', () {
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
        customName: 'Office Walking Pad',
        preferredProtocol: TreadmillProtocol.sole,
        hardwareReportsMph: true,
        forceSoftPause: true,
        customMaxSpeedKmh: 10.0,
        disableIncline: true,
      );
      final encoded = DeviceProfile.encodeMap({'dev_1': profile});
      final decoded = DeviceProfile.decodeMap(encoded);
      expect(decoded['dev_1']?.customName, 'Office Walking Pad');
      expect(decoded['dev_1']?.preferredProtocol, TreadmillProtocol.sole);
      expect(decoded['dev_1']?.hardwareReportsMph, isTrue);
      expect(decoded['dev_1']?.forceSoftPause, isTrue);
      expect(decoded['dev_1']?.customMaxSpeedKmh, closeTo(10.0, 0.001));
      expect(decoded['dev_1']?.disableIncline, isTrue);

      final cleared = profile.copyWith(clearCustomName: true);
      expect(cleared.customName, isNull);
    });

    test('renameDevice stores custom nickname while preserving raw BLE name', () {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      ble.seedPreviewState(
        deviceId: 'dev_fs_1',
        deviceName: 'FS-C3FD07',
      );

      expect(ble.connectedDisplayName, 'FS-C3FD07');
      expect(ble.savedDisplayName, 'FS-C3FD07');
      expect(ble.displayNameForDevice('dev_fs_1', 'FS-C3FD07'), 'FS-C3FD07');

      ble.renameDevice('dev_fs_1', '  Living Room Pad  ');
      expect(ble.connectedDeviceName, 'FS-C3FD07'); // raw BLE name preserved
      expect(ble.connectedDisplayName, 'Living Room Pad');
      expect(ble.savedDisplayName, 'Living Room Pad');
      expect(ble.displayNameForDevice('dev_fs_1', 'FS-C3FD07'), 'Living Room Pad');
      expect(ble.buildDiagnosticsReport(), contains('Living Room Pad (FS-C3FD07)'));

      // Blank string resets back to default BLE name
      ble.renameDevice('dev_fs_1', '   ');
      expect(ble.connectedDisplayName, 'FS-C3FD07');
      expect(ble.savedDisplayName, 'FS-C3FD07');
      expect(ble.deviceProfiles.containsKey('dev_fs_1'), isFalse);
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

    test('TCX and CSV omit removed heart rate fields', () {
      final rec = WorkoutSessionRecord(
        id: 'walk_1',
        startedAt: DateTime.utc(2027, 1, 8, 9, 0),
        endedAt: DateTime.utc(2027, 1, 8, 9, 30),
        durationSeconds: 1800,
        distanceMeters: 2000,
        calories: 145,
        avgSpeedKmh: 4.0,
        maxSpeedKmh: 4.8,
        workoutName: 'Zone 2 Walk',
      );
      final tcx = WorkoutExport.toTcx([rec]);
      expect(tcx, isNot(contains('AverageHeartRateBpm')));
      expect(tcx, isNot(contains('MaximumHeartRateBpm')));
      final csv = WorkoutSessionRecord.toCsv([rec]);
      expect(csv, isNot(contains('avg_hr_bpm')));
      expect(csv, isNot(contains('max_hr_bpm')));
    });
  });

  group('Refinement pass — DST, CSV safety, FTMS states & controller reliability', () {
    test('DailyGoalProgress streaks stay exact across DST spring-forward and fall-back', () {
      WorkoutSessionRecord mkDay(int y, int m, int d, int sec) => WorkoutSessionRecord(
            id: 'dst_${y}_${m}_$d',
            startedAt: DateTime(y, m, d, 23, 30),
            endedAt: DateTime(y, m, d, 23, 30).add(Duration(seconds: sec)),
            durationSeconds: sec,
            distanceMeters: 1500,
            calories: 80,
            avgSpeedKmh: 3.5,
            maxSpeedKmh: 4.0,
            workoutName: 'Walk',
          );

      final springProgress = DailyGoalProgress.compute(
        [
          mkDay(2027, 3, 13, 1800),
          mkDay(2027, 3, 14, 1800), // US spring-forward day
          mkDay(2027, 3, 15, 1800),
        ],
        targetMinutes: 30,
        now: DateTime(2027, 3, 15, 12, 0),
      );
      expect(springProgress.currentStreakDays, 3);
      expect(springProgress.bestStreakDays, 3);

      final fallProgress = DailyGoalProgress.compute(
        [
          mkDay(2027, 11, 6, 1800),
          mkDay(2027, 11, 7, 1800), // US fall-back day
          mkDay(2027, 11, 8, 1800),
        ],
        targetMinutes: 30,
        now: DateTime(2027, 11, 8, 12, 0),
      );
      expect(fallProgress.currentStreakDays, 3);
      expect(fallProgress.bestStreakDays, 3);
    });

    test('WorkoutSessionRecord.toCsv neutralizes formula-injection prefixes', () {
      WorkoutSessionRecord mkName(String id, String name) => WorkoutSessionRecord(
            id: id,
            startedAt: DateTime.utc(2027, 1, 1, 8, 0),
            endedAt: DateTime.utc(2027, 1, 1, 8, 10),
            durationSeconds: 600,
            distanceMeters: 500,
            calories: 30,
            avgSpeedKmh: 3.0,
            maxSpeedKmh: 3.0,
            workoutName: name,
          );

      final csv = WorkoutSessionRecord.toCsv([
        mkName('f1', '=SUM(A1:A2)'),
        mkName('f2', '+cmd|calc'),
        mkName('f3', '-1+2'),
        mkName('f4', '@evil'),
        mkName('f5', '\ttab'),
        mkName('f6', 'Normal Walk'),
      ]);
      expect(csv, contains('"\'=SUM(A1:A2)"'));
      expect(csv, contains('"\'+cmd|calc"'));
      expect(csv, contains('"\'-1+2"'));
      expect(csv, contains('"\'@evil"'));
      expect(csv, contains('"\'\ttab"'));
      expect(csv, contains('"Normal Walk"'));
    });

    test('FtmsProtocol.decodeTreadmillData transitions starting->running and stopping->idle', () {
      final started = FtmsProtocol.decodeTreadmillData(
        const [0x00, 0x00, 0x5E, 0x01], // 3.50 km/h
        const TreadmillTelemetry(runState: TreadmillRunState.starting),
      );
      expect(started.runState, TreadmillRunState.running);
      expect(started.speedKmh, closeTo(3.5, 0.001));

      final stopped = FtmsProtocol.decodeTreadmillData(
        const [0x00, 0x00, 0x00, 0x00], // 0.00 km/h
        const TreadmillTelemetry(runState: TreadmillRunState.stopping, speedKmh: 2.0),
      );
      expect(stopped.runState, TreadmillRunState.idle);
      expect(stopped.speedKmh, 0.0);

      final paused = FtmsProtocol.decodeTreadmillData(
        const [0x00, 0x00, 0x00, 0x00], // 0.00 km/h
        const TreadmillTelemetry(runState: TreadmillRunState.paused, speedKmh: 0.0),
      );
      expect(paused.runState, TreadmillRunState.paused);
    });

    test('hardwareReportsMph scales RX, TX, speedRange and restores hardware range on reset', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      final writes = <(String, String, List<int>, String)>[];
      ble.debugWriteHandler = (svc, ch, bytes, label) async {
        writes.add((svc, ch, bytes, label));
      };

      ble.savedDeviceId = 'dev_mph';
      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms],
        previewSpeedRange: const SpeedRange(minKmh: 0.5, maxKmh: 6.0, incrementKmh: 0.1),
        previewTelemetry: const TreadmillTelemetry(
          runState: TreadmillRunState.running,
          speedKmh: 3.2,
        ),
        targetSpeed: 3.2,
      );

      // Enable hardwareReportsMph -> hardware range 0.5–6.0 mph becomes ~0.80–9.66 km/h
      ble.updateActiveDeviceProfile(
        const DeviceProfile(deviceId: 'dev_mph', hardwareReportsMph: true),
      );
      expect(ble.speedRange.maxKmh, closeTo(6.0 * 1.609344, 0.01));

      // FTMS RX speed = 2.50 mph (250) -> telemetry speed ~4.02 km/h
      ble.handleCharacteristicValueForTest(
        FtmsProtocol.serviceUuid,
        FtmsProtocol.treadmillDataUuid,
        const [0x00, 0x00, 0xFA, 0x00],
      );
      expect(ble.telemetry.speedKmh, closeTo(2.5 * 1.609344, 0.02));

      // TX speed: command 4.828 km/h (~3.0 mph -> 300)
      writes.clear();
      await ble.setSpeed(4.8);
      expect(writes, hasLength(1));
      final ftmsBytes = writes.single.$3;
      expect(ftmsBytes[0], FtmsProtocol.opSetTargetSpeed);
      final rawSpeed = ftmsBytes[1] | (ftmsBytes[2] << 8);
      expect((rawSpeed / 100.0), closeTo(4.8 / 1.609344, 0.05));

      // FitShow RX/TX round-trip with hardwareReportsMph
      await ble.selectProtocol(TreadmillProtocol.fitShow, persist: false);
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        FitShowProtocol.wrapFrame([0x50, 0x02, 60, 5, 0]), // 0.5–6.0 mph
      );
      expect(ble.speedRange.maxKmh, closeTo(6.0 * 1.609344, 0.01));
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        FitShowProtocol.wrapFrame([0x51, 0x03, 25, 0, 10, 0, 20, 0, 5, 0, 0]),
      );
      expect(ble.telemetry.speedKmh, closeTo(2.5 * 1.609344, 0.02));
      writes.clear();
      await ble.setSpeed(3.2);
      expect(writes, hasLength(1));
      expect(writes.single.$3[3], closeTo((3.2 / 1.609344) * 10, 1.0));

      // Resetting device profile restores hardware range (0.5–6.0)
      ble.resetActiveDeviceProfile();
      expect(ble.speedRange.maxKmh, closeTo(6.0, 0.01));
    });

    test('forceSoftPause and default KingSmith/Domyos soft-pause preserve totals and restore speed', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      final writes = <String>[];
      ble.debugWriteHandler = (svc, ch, bytes, label) async {
        writes.add(label);
      };

      // FTMS with forceSoftPause sends Stop and keeps elapsed time & paused state
      ble.savedDeviceId = 'dev_ftms_soft';
      ble.updateActiveDeviceProfile(
        const DeviceProfile(deviceId: 'dev_ftms_soft', forceSoftPause: true),
      );
      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms],
        previewTelemetry: const TreadmillTelemetry(
          runState: TreadmillRunState.running,
          speedKmh: 4.0,
          elapsedSeconds: 45,
          distanceMeters: 50,
        ),
        targetSpeed: 4.0,
      );
      await ble.pause();
      expect(ble.isSoftPaused, isTrue);
      expect(ble.telemetry.runState, TreadmillRunState.paused);
      expect(ble.telemetry.elapsedSeconds, 45);
      expect(writes.last, 'FTMS Soft-Pause Stop');

      // KingSmith pause always uses soft-pause & survives idle poll
      writes.clear();
      ble.seedPreviewState(
        protocol: TreadmillProtocol.kingSmith,
        protocols: const [TreadmillProtocol.kingSmith],
        previewTelemetry: const TreadmillTelemetry(
          runState: TreadmillRunState.running,
          speedKmh: 3.5,
          elapsedSeconds: 60,
          distanceMeters: 60,
        ),
        targetSpeed: 3.5,
      );
      await ble.pause();
      expect(ble.isSoftPaused, isTrue);
      expect(ble.telemetry.elapsedSeconds, 60);
      expect(writes.last, 'KingSmith Soft-Pause Stop');
      // Idle poll frame while soft-paused must NOT clobber paused state or totals
      ble.handleCharacteristicValueForTest(
        KingSmithProtocol.serviceUuid,
        KingSmithProtocol.notifyUuid,
        const [0xF8, 0xA2, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFD],
      );
      expect(ble.telemetry.runState, TreadmillRunState.paused);
      expect(ble.telemetry.elapsedSeconds, 60);

      // Resuming after soft-pause restores target speed
      ble.targetSpeedKmh = 2.0;
      writes.clear();
      await ble.start();
      expect(ble.targetSpeedKmh, closeTo(3.5, 0.01));
      expect(writes, contains('KingSmith Manual Mode'));
      expect(writes, contains('KingSmith Start'));
      expect(writes, contains('KingSmith Speed 3.5 km/h'));
    });

    test('KingSmith start aborts cleanly when stop is called mid-start', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      final writes = <String>[];
      ble.debugWriteHandler = (svc, ch, bytes, label) async {
        writes.add(label);
      };

      ble.seedPreviewState(
        protocol: TreadmillProtocol.kingSmith,
        protocols: const [TreadmillProtocol.kingSmith],
        targetSpeed: 3.0,
      );

      final startFuture = ble.start();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await ble.stop();
      await startFuture;

      expect(writes, contains('KingSmith Manual Mode'));
      expect(writes, contains('KingSmith Stop'));
      expect(writes, isNot(contains('KingSmith Start')));
      expect(writes, isNot(contains('KingSmith Speed 3.0 km/h')));
    });

    test('external stop (running->idle) records walk history and resets session totals', () {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      ble.seedPreviewState(
        protocol: TreadmillProtocol.fitShow,
        protocols: const [TreadmillProtocol.fitShow],
        previewTelemetry: const TreadmillTelemetry(
          runState: TreadmillRunState.running,
          speedKmh: 3.6,
          elapsedSeconds: 120,
          distanceMeters: 120,
        ),
        targetSpeed: 3.6,
      );
      expect(ble.workoutHistory, isEmpty);

      // Remote/console sends FitShow idle frame (0x51 0x00)
      ble.handleCharacteristicValueForTest(
        FitShowProtocol.serviceUuid,
        FitShowProtocol.notifyUuid,
        const [0x02, 0x51, 0x00, 0x51, 0x03],
      );

      expect(ble.workoutHistory, hasLength(1));
      expect(ble.workoutHistory.first.durationSeconds, 120);
      expect(ble.telemetry.runState, TreadmillRunState.idle);
      expect(ble.telemetry.elapsedSeconds, 0);
      expect(ble.telemetry.distanceMeters, 0);
    });

    test('selectProtocol persists preferredProtocol in deviceProfiles', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      ble.savedDeviceId = 'dev_proto';
      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms, TreadmillProtocol.fitShow],
      );

      await ble.selectProtocol(TreadmillProtocol.fitShow);
      expect(ble.deviceProfiles['dev_proto']?.preferredProtocol, TreadmillProtocol.fitShow);
    });

    test('serialized GATT write queue preserves order even after a write throws', () async {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);
      final order = <String>[];
      ble.debugWriteHandler = (svc, ch, bytes, label) async {
        order.add('start:$label');
        if (label.contains('Incline')) {
          await Future<void>.delayed(const Duration(milliseconds: 30));
          order.add('end:$label');
          throw Exception('Simulated GATT error');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
        order.add('end:$label');
      };

      ble.seedPreviewState(
        protocol: TreadmillProtocol.ftms,
        protocols: const [TreadmillProtocol.ftms],
        previewInclineRange: const InclineRange(minPercent: 0, maxPercent: 12, incrementPercent: 1),
        previewTelemetry: const TreadmillTelemetry(
          runState: TreadmillRunState.running,
          speedKmh: 3.0,
        ),
        targetSpeed: 3.0,
      );

      await Future.wait([
        ble.setIncline(5.0),
        ble.setSpeed(4.5),
      ]);

      expect(order, hasLength(4));
      expect(order[0], startsWith('start:FTMS Incline'));
      expect(order[1], startsWith('end:FTMS Incline'));
      expect(order[2], startsWith('start:FTMS Speed'));
      expect(order[3], startsWith('end:FTMS Speed'));
    });

    test('delete and restore helpers support Undo for history and custom workouts', () {
      final ble = TreadmillBleController(enableBle: false);
      addTearDown(ble.dispose);

      final rec = WorkoutSessionRecord(
        id: 'undo_1',
        startedAt: DateTime(2027, 1, 1, 9, 0),
        endedAt: DateTime(2027, 1, 1, 9, 20),
        durationSeconds: 1200,
        distanceMeters: 1000,
        calories: 60,
        avgSpeedKmh: 3.0,
        maxSpeedKmh: 3.5,
        workoutName: 'Undo Walk',
      );
      ble.workoutHistory = [rec];
      final removedRec = ble.deleteHistoryEntry('undo_1');
      expect(removedRec?.id, 'undo_1');
      expect(ble.workoutHistory, isEmpty);
      ble.restoreHistoryEntry(removedRec!, index: 0);
      expect(ble.workoutHistory.map((r) => r.id).toList(), ['undo_1']);

      const plan = WorkoutPlan(
        id: 'custom_undo',
        name: 'Undo Plan',
        segments: [WorkoutSegment(label: 'Walk', durationSeconds: 300, speedKmh: 3.0)],
      );
      ble.saveCustomWorkout(plan);
      final removedPlan = ble.deleteCustomWorkout('custom_undo');
      expect(removedPlan?.id, 'custom_undo');
      expect(ble.customWorkouts, isEmpty);
      ble.restoreCustomWorkout(removedPlan!, index: 0);
      expect(ble.customWorkouts.map((p) => p.id).toList(), ['custom_undo']);
    });
  });
}
