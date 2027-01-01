import '../models/treadmill_types.dart';
import 'fitshow_protocol.dart';

/// Serial / HM-10 (`0xFFE0`) OEM walking pad protocol.
///
/// Used by many budget walking pads (DeerRun, PitPat, WellFit, Urevo clones)
/// that tunnel FitShow-framed packets over a TI CC2541 BLE UART bridge.
class SerialFfe0Protocol {
  const SerialFfe0Protocol._();

  static const String serviceUuid = 'FFE0';
  static const String notifyUuid = 'FFE1';
  static const String writeUuid = 'FFE1';
  static const String altWriteUuid = 'FFE2';

  static List<int> initUserCommand() => FitShowProtocol.initUserCommand();
  static List<int> infoModelCommand([DateTime? now]) =>
      FitShowProtocol.infoModelCommand(now);
  static List<int> infoSpeedCommand() => FitShowProtocol.infoSpeedCommand();
  static List<int> infoInclineCommand() => FitShowProtocol.infoInclineCommand();
  static List<int> statusPollCommand() => FitShowProtocol.statusPollCommand();
  static List<int> startCommand() => FitShowProtocol.startCommand();
  static List<int> resumeV11Command() => FitShowProtocol.resumeV11Command();
  static List<int> pauseCommand({bool supportsV11 = false}) =>
      FitShowProtocol.pauseCommand(supportsV11: supportsV11);
  static List<int> stopCommand() => FitShowProtocol.stopCommand();
  static List<int> setTargetSpeedCommand(
    double kmh, {
    int incline = 0,
    SpeedRange range = SpeedRange.defaultRange,
  }) =>
      FitShowProtocol.setTargetSpeedCommand(kmh, incline: incline, range: range);

  static FitShowInfoResult? decodeInfoFrame(List<int> bytes) =>
      FitShowProtocol.decodeInfoFrame(bytes);

  static TreadmillTelemetry? decodeFrame(
    List<int> bytes,
    TreadmillTelemetry existing,
  ) =>
      FitShowProtocol.decodeFrame(bytes, existing);
}
