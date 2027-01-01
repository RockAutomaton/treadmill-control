import 'dart:convert';

import 'treadmill_types.dart';

class DeviceProfile {
  const DeviceProfile({
    required this.deviceId,
    this.customName,
    this.preferredProtocol,
    this.hardwareReportsMph = false,
    this.forceSoftPause = false,
    this.customMaxSpeedKmh,
    this.disableIncline = false,
  });

  final String deviceId;
  final String? customName;
  final TreadmillProtocol? preferredProtocol;
  final bool hardwareReportsMph;
  final bool forceSoftPause;
  final double? customMaxSpeedKmh;
  final bool disableIncline;

  bool get hasOverrides =>
      (customName != null && customName!.trim().isNotEmpty) ||
      preferredProtocol != null ||
      hardwareReportsMph ||
      forceSoftPause ||
      customMaxSpeedKmh != null ||
      disableIncline;

  DeviceProfile copyWith({
    String? customName,
    bool clearCustomName = false,
    TreadmillProtocol? preferredProtocol,
    bool clearPreferredProtocol = false,
    bool? hardwareReportsMph,
    bool? forceSoftPause,
    double? customMaxSpeedKmh,
    bool clearCustomMaxSpeed = false,
    bool? disableIncline,
  }) {
    return DeviceProfile(
      deviceId: deviceId,
      customName: clearCustomName ? null : (customName ?? this.customName),
      preferredProtocol: clearPreferredProtocol
          ? null
          : (preferredProtocol ?? this.preferredProtocol),
      hardwareReportsMph: hardwareReportsMph ?? this.hardwareReportsMph,
      forceSoftPause: forceSoftPause ?? this.forceSoftPause,
      customMaxSpeedKmh: clearCustomMaxSpeed
          ? null
          : (customMaxSpeedKmh ?? this.customMaxSpeedKmh),
      disableIncline: disableIncline ?? this.disableIncline,
    );
  }

  Map<String, dynamic> toJson() {
    final trimmedName = customName?.trim();
    return {
      'deviceId': deviceId,
      if (trimmedName != null && trimmedName.isNotEmpty)
        'customName': trimmedName,
      if (preferredProtocol != null)
        'preferredProtocol': preferredProtocol!.name,
      if (hardwareReportsMph) 'hardwareReportsMph': true,
      if (forceSoftPause) 'forceSoftPause': true,
      if (customMaxSpeedKmh != null) 'customMaxSpeedKmh': customMaxSpeedKmh,
      if (disableIncline) 'disableIncline': true,
    };
  }

  factory DeviceProfile.fromJson(Map<String, dynamic> json) {
    final protoName = json['preferredProtocol'] as String?;
    TreadmillProtocol? proto;
    if (protoName != null) {
      for (final p in TreadmillProtocol.values) {
        if (p.name == protoName) {
          proto = p;
          break;
        }
      }
    }
    final rawName = (json['customName'] as String?)?.trim();
    return DeviceProfile(
      deviceId: (json['deviceId'] as String?) ?? '',
      customName: (rawName != null && rawName.isNotEmpty) ? rawName : null,
      preferredProtocol: proto,
      hardwareReportsMph: (json['hardwareReportsMph'] as bool?) ?? false,
      forceSoftPause: (json['forceSoftPause'] as bool?) ?? false,
      customMaxSpeedKmh: (json['customMaxSpeedKmh'] as num?)?.toDouble(),
      disableIncline: (json['disableIncline'] as bool?) ?? false,
    );
  }

  static String encodeMap(Map<String, DeviceProfile> profiles) {
    final map = <String, dynamic>{};
    profiles.forEach((key, value) {
      if (value.hasOverrides) {
        map[key] = value.toJson();
      }
    });
    return jsonEncode(map);
  }

  static Map<String, DeviceProfile> decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return {};
      final result = <String, DeviceProfile>{};
      decoded.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          final profile = DeviceProfile.fromJson(value);
          if (profile.deviceId.isNotEmpty) {
            result[key] = profile;
          }
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }
}
