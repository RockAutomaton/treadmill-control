import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class MenuBarBridge {
  MenuBarBridge();

  static const MethodChannel _channel =
      MethodChannel('treadmill_control/menubar');

  String _lastSignature = '';

  bool get _isSupported => !kIsWeb && Platform.isMacOS;

  void setActionHandler(
    Future<void> Function(String action, dynamic arg) handler,
  ) {
    if (!_isSupported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'action') {
        final args = call.arguments;
        if (args is Map) {
          final name = args['name'] as String?;
          if (name != null) {
            await handler(name, args['value']);
          }
        }
      }
    });
  }

  void updateState({
    required bool connected,
    String? deviceName,
    required String runStateLabel,
    required bool canStart,
    required bool isRunning,
    required bool isPaused,
    required String speedLabel,
    required String unitLabel,
    required String elapsed,
  }) {
    if (!_isSupported) return;
    final signature =
        '$connected|$deviceName|$runStateLabel|$canStart|$isRunning|$isPaused|$speedLabel|$unitLabel|$elapsed';
    if (signature == _lastSignature) return;
    _lastSignature = signature;

    unawaited(
      _channel
          .invokeMethod<void>('updateState', <String, dynamic>{
            'connected': connected,
            'deviceName': deviceName ?? '',
            'runStateLabel': runStateLabel,
            'canStart': canStart,
            'isRunning': isRunning,
            'isPaused': isPaused,
            'speedLabel': speedLabel,
            'unitLabel': unitLabel,
            'elapsed': elapsed,
          })
          .catchError((_) {}),
    );
  }
}
