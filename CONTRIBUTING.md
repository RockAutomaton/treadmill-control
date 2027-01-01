# Contributing to Treadmill Control

Thanks for helping make vendor-free treadmill control better!

## Project Structure

- `lib/models/` — Core domain types, unit conversions, session tracking, workout plans, and workout history (including CSV export).
- `lib/protocols/` — Pure Dart BLE packet encoders/decoders (zero Flutter/BLE plugin dependencies so they are easy to unit-test):
  - `fitshow_protocol.dart` (`0xFFF0`)
  - `ftms_protocol.dart` (`0x1826`)
  - `kingsmith_protocol.dart` (`0xFE00`)
- `lib/services/` — `TreadmillBleController` (BLE scanning, auto-reconnect, Demo Mode, workout timer runner, persistence).
- `lib/theme/` — Curated Material 3 color themes (`AppThemePreset`) and semantic safety colors.
- `lib/screens/` — Responsive mobile & desktop UI screens.
- `test/` — Unit tests for protocols, helpers, themes, session tracking, plans, history, and Demo Mode.
- `tool/` — Screenshot generator (`tool/generate_screenshots_test.dart`).

## Local Verification

```bash
flutter pub get
flutter analyze
flutter test
```

If you edit UI layouts or themes, you can regenerate the README screenshots with:

```bash
flutter test --update-goldens tool/generate_screenshots_test.dart
```

## Adding Support for a New Treadmill Protocol

1. Capture a diagnostics dump via **Settings & Diagnostics → Copy Diagnostics** and open an issue using the **New Treadmill / Protocol Support** template (or include sample hex frames in your PR).
2. Add a pure Dart encoder/decoder file under `lib/protocols/`.
3. Add comprehensive frame encoding/decoding unit tests in `test/protocol_test.dart`.
4. Wire detection and command handling in `lib/services/treadmill_ble_controller.dart`.
5. Keep safety invariants intact:
   - Never start the treadmill belt from speed sliders, presets, or selecting a timer — only explicit **Start / Resume** may start the belt.
   - Keep **Stop** enabled whenever connected.

## Packaging & Licensing Notes

- The app is MIT-licensed.
- `flutter_blue_plus` 2.x is configured with `License.nonprofit` inside `lib/services/treadmill_ble_controller.dart`. If you fork this app for commercial distribution, review `flutter_blue_plus` licensing terms first.
- If publishing a fork to Google Play or the App Store, update Android `applicationId` in `android/app/build.gradle.kts` and `PRODUCT_BUNDLE_IDENTIFIER` in `macos/Runner/Configs/AppInfo.xcconfig` / Xcode project settings.
