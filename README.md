<p align="center">
  <img src="assets/icon/app_icon.png" width="120" alt="Treadmill Control logo" />
</p>

# Treadmill Control

A clean, privacy-first, cross-platform **Flutter** app to start, pause, stop, and control Bluetooth treadmills and under-desk walking pads without invasive vendor apps.

Supports **Android (phones & tablets)**, **macOS**, and **iOS/iPadOS** with zero accounts, zero cloud sync, and zero tracking.

## Features

- **Multi-protocol BLE engine** with automatic detection:
  - **FitShow (`0xFFF0`)** — including exact `FS-` / `LJJ-` init handshake, countdown start + run sequence, v1.1 pause/resume, and speed range polling
  - **FTMS (`0x1826`)** — standard Bluetooth Fitness Machine Service
  - **KingSmith (`0xFE00`)** — WalkingPad fallback
- **Responsive UI** — single-column layout on phones, two-column dashboard on tablets and macOS desktop
- **Live telemetry** — animated speed gauge arc, time, distance, pace (`min/km` or `min/mi`), and calories
- **Timers & interval workouts** — quick countdown timers (`10m`–`60m` or custom minutes) with auto-stop, built-in steady/interval/pyramid plans, and custom multi-interval speed workouts with automatic transitions and upcoming-change indicators
- **Workout history** — automatically records completed walks locally with 7-day and all-time totals (walks, time, distance, calories, average speed)
- **Clean mobile & desktop UI** — tabbed **Walk / Timers / History** navigation (`NavigationBar` on phones, `NavigationRail` on tablets & macOS) with extra-large glanceable Time & Distance readouts and dedicated Settings & Diagnostics screen
- **Quality of life** — `km/h` / `mph` toggle, `0.1` / `0.5` step controls, range-filtered speed presets, haptic feedback, keep-screen-awake while running, dark/light/system theme toggle
- **Resilient disconnects** — automatic exponential-backoff reconnect preserving live stats, 5s RX heartbeat watchdog, safe disconnect confirmation when the belt is moving, live speed sync when joining an already-running belt, and optional idle/background BLE release for quick Mac ↔ phone switching
- **Keyboard shortcuts** (desktop / keyboard tablets) — `Space` (Start/Pause), `Esc` (Stop), `↑` / `↓` (Speed)
- **Built-in BLE Inspector & Log** — view discovered GATT services/characteristics, readable device info, and copy diagnostics to clipboard

## Build & Run

```bash
# Install dependencies
flutter pub get

# Run unit tests & static analysis
flutter analyze
flutter test

# Android release APK
flutter build apk --release

# macOS release app
flutter build macos --release
```

## Connection Tips

- **Power on the treadmill** and connect inside the app — do **not** pair the treadmill's Bluetooth speaker in system Bluetooth settings.
- **Only one device** can connect directly to a treadmill's BLE radio at a time; disconnect on one device before connecting from another.
- If the treadmill accepts BLE commands without starting the belt, **power-cycle the treadmill** (main switch off for 5–10 seconds, then back on) to clear its BLE daughterboard state.

## License

MIT License — see [LICENSE](LICENSE). Note that `flutter_blue_plus` 2.x is configured with `License.nonprofit`.
