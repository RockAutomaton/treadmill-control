import '../models/treadmill_types.dart';
import 'domyos_protocol.dart';
import 'fitshow_protocol.dart';
import 'ftms_protocol.dart';
import 'kingsmith_protocol.dart';
import 'serial_ffe0_protocol.dart';
import 'sole_protocol.dart';

class ProtocolRegistry {
  const ProtocolRegistry._();

  static List<TreadmillProtocol> detectProtocols({
    required String deviceName,
    required Map<String, Set<String>> servicesAndChars,
    TreadmillProtocol? preferredProtocol,
  }) {
    bool hasChar(String svc, String ch) =>
        servicesAndChars[svc.toUpperCase()]?.contains(ch.toUpperCase()) ?? false;

    final hasFtms = hasChar(FtmsProtocol.serviceUuid, FtmsProtocol.controlPointUuid) ||
        hasChar(FtmsProtocol.serviceUuid, FtmsProtocol.treadmillDataUuid);
    final hasFitShow = hasChar(FitShowProtocol.serviceUuid, FitShowProtocol.notifyUuid) ||
        hasChar(FitShowProtocol.serviceUuid, FitShowProtocol.writeUuid);
    final hasKingSmith = hasChar(KingSmithProtocol.serviceUuid, KingSmithProtocol.notifyUuid) ||
        hasChar(KingSmithProtocol.serviceUuid, KingSmithProtocol.writeUuid);
    final hasFfe0 = hasChar(SerialFfe0Protocol.serviceUuid, SerialFfe0Protocol.notifyUuid) ||
        hasChar(SerialFfe0Protocol.serviceUuid, SerialFfe0Protocol.altWriteUuid);
    final hasIssc = hasChar(SoleProtocol.serviceUuid, SoleProtocol.notifyUuid) ||
        hasChar(SoleProtocol.serviceUuid, SoleProtocol.writeUuid);

    final hasHuaweiLock =
        hasChar(FtmsProtocol.serviceUuid, FtmsProtocol.huaweiExtensionUuid);
    final upperName = deviceName.toUpperCase();
    final isFitShowNamed = upperName.startsWith('FS-') || upperName.startsWith('LJJ-');
    final isDomyosNamed = DomyosProtocol.matchesDeviceName(deviceName);

    final found = <TreadmillProtocol>[];
    if (hasFitShow && (isFitShowNamed || hasHuaweiLock)) {
      found.add(TreadmillProtocol.fitShow);
      if (hasFtms) found.add(TreadmillProtocol.ftms);
    } else {
      if (hasFtms) found.add(TreadmillProtocol.ftms);
      if (hasFitShow) found.add(TreadmillProtocol.fitShow);
    }

    if (hasKingSmith) found.add(TreadmillProtocol.kingSmith);

    if (hasIssc) {
      if (isDomyosNamed) {
        found.add(TreadmillProtocol.domyos);
        found.add(TreadmillProtocol.sole);
      } else {
        found.add(TreadmillProtocol.sole);
        found.add(TreadmillProtocol.domyos);
      }
    }

    if (hasFfe0) found.add(TreadmillProtocol.serialFfe0);

    if (preferredProtocol != null && found.contains(preferredProtocol)) {
      found.remove(preferredProtocol);
      found.insert(0, preferredProtocol);
    }

    return found;
  }
}
