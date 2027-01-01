import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';

class AppIconBridge {
  const AppIconBridge._();

  static const MethodChannel _channel =
      MethodChannel('treadmill_control/app_icon');

  static Future<void> applyThemeIcon(AppThemePreset preset) async {
    if (kIsWeb) return;
    try {
      if (Platform.isAndroid) {
        await _channel.invokeMethod<void>('setIcon', {
          'theme': preset.storageKey,
        });
      } else if (Platform.isMacOS) {
        final data = await rootBundle.load(preset.iconAssetPath);
        await _channel.invokeMethod<void>(
          'setIconBytes',
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      }
    } on MissingPluginException {
      // Safe no-op in unit tests / unsupported hosts.
    } catch (_) {
      // Never block theme switching if the platform launcher ignores the request.
    }
  }
}
