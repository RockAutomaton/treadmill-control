<p align="center">
  <img src="assets/icon/app_icon.png" width="120" alt="Treadmill Control logo" />
</p>

# Treadmill Control

A clean, privacy-first, cross-platform **Flutter** app to start, pause, stop, and control Bluetooth treadmills and under-desk walking pads without invasive vendor apps.

Supports **Android (phones & tablets)**, **macOS**, and **iOS/iPadOS** with zero accounts, zero cloud sync, and zero tracking.

## Screenshots

<table>
  <tr>
    <td align="center" width="25%">
      <img src="docs/screenshots/mobile-walk-dark.png" alt="Walk cockpit (Emerald Dark)" width="220" /><br />
      <sub><b>Walk Cockpit</b> (Emerald Dark)</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/mobile-timers-ocean.png" alt="Timers and intervals (Ocean Dark)" width="220" /><br />
      <sub><b>Workouts &amp; Intervals</b> (Ocean Dark)</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/mobile-history-light.png" alt="Workout history (Violet Light)" width="220" /><br />
      <sub><b>History &amp; 7-Day Chart</b> (Violet Light)</sub>
    </td>
    <td align="center" width="25%">
      <img src="docs/screenshots/mobile-settings-themes.png" alt="Settings and themes" width="220" /><br />
      <sub><b>Themes &amp; Settings</b></sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/desktop-dashboard.png" alt="macOS Desktop Dashboard" width="900" /><br />
  <sub><b>Desktop / Tablet Dashboard</b> with NavigationRail, segmented interval progress, live gauge, and inline protocol switcher</sub>
</p>

## Supported Protocols & Treadmills

See [COMPATIBILITY.md](COMPATIBILITY.md) for the full compatibility matrix and per-device quirk guide.

| Protocol | Service UUID | Status | Notes |
| --- | --- | --- | --- |
| **FitShow** | `0xFFF0` | Verified on hardware | Auto-selected for `FS-` / `LJJ-` and Huawei-locked FTMS pads; init handshake, countdown start + run sequence, signed incline/decline, soft-pause time preservation |
| **FTMS** | `0x1826` | Supported | Standard Bluetooth SIG Fitness Machine Service with `2AD5` / `0x03` incline and `Reset (0x01)` retry |
| **KingSmith** | `0xFE00` | Supported | WalkingPad start/stop/speed + **Manual / Auto** foot-sensing modes |
| **Serial OEM** | `0xFFE0` | Supported | FitShow-framed UART bridge for DeerRun / PitPat / WellFit / HM-10 clones |
| **Sole / Spirit** | ISSC UART | Supported | Sole, Spirit, and XTERRA treadmills (speed, incline, built-in HR) |
| **Domyos** | ISSC UART | Supported | Decathlon Domyos T520 / T900 / Run100E / Run500 series |

Have a treadmill that doesn't work yet? Open **Settings & Diagnostics → Record Remote (15s)** (or **Copy Diagnostics**) and file an issue using the [New Treadmill / Protocol Support](.github/ISSUE_TEMPLATE/new-treadmill-support.md) template.

## Features

- **Multi-protocol BLE engine** across 6 protocol families with automatic detection, live protocol switching, and **per-device quirk profiles** (`mph` console scaling, force soft-pause, disable incline)
- **Bluetooth Heart Rate Monitor (`0x180D`)** — pair a chest strap or watch alongside the treadmill for live BPM, zone indicator, history tracking, and TCX heart rate export
- **Daily goals & streaks** — circular daily walk goal ring with current & best streak tracking right on the History tab
- **macOS menu bar mini-controller** — live speed/time in the menu bar with Start/Pause/Stop and `±0.1 / ±0.5` speed controls while working
- **Record Remote (15s)** — one-tap raw BLE packet capture for onboarding new treadmill models from their physical remote
- **6 curated color themes** — Emerald (default), Ocean, Sunset Amber, Violet, Volt Lime, and pure OLED Black, each with System / Dark / Light modes (danger-red is reserved exclusively for Stop)
- **Built-in Demo Mode** — explore the full UI, live telemetry, intervals, history chart, and themes without connecting a treadmill (accessible from the scanner screen or Settings; never modifies saved history)
- **Responsive UI** — single-column layout on phones, two-column dashboard with `NavigationRail` on tablets and macOS desktop
- **Live telemetry** — animated speed gauge arc with tick marks, soft glow, and target marker; extra-large glanceable Time & Distance readouts, Pace (`min/km` or `min/mi`), and Calories
- **Timers & interval workouts** — quick countdown timers (`10m`–`60m` or custom) with auto-stop, built-in steady/interval/pyramid plans with visual speed profile bars, segmented progress indicator, and custom multi-interval editor
- **Workout history, export & backup** — automatically saves walks of 10+ seconds locally with a 7-day activity bar chart, all-time summary, file export/share to **CSV**, **JSON backup & restore** (with duplicate detection), and **TCX** (for Strava, Garmin Connect & fitness apps), plus single-walk `.tcx` sharing
- **Safety-first controls** — speed sliders, presets, and selecting a timer never start the belt from idle; Stop is always available while connected; safe confirmation dialog when disconnecting an active belt
- **Resilient disconnects** — exponential-backoff auto-reconnect preserving live stats, 5s RX heartbeat watchdog, live speed sync when joining a running belt, and optional idle/background BLE release for quick Mac ↔ phone switching
- **Keyboard shortcuts** (desktop / keyboard tablets) — `Space` (Start/Pause), `Esc` (Stop), `↑` / `↓` (Speed)
- **Built-in BLE Inspector & Log** — hidden by default; toggle **Show BLE Diagnostics** in Settings to inspect GATT services, view raw hex logs, record remote packets, or copy diagnostics to clipboard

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

# iOS release (requires your Apple signing team in Xcode)
open ios/Runner.xcworkspace
```

> **macOS note:** Unsigned locally built or CI-downloaded macOS apps may trigger Gatekeeper on first launch. Right-click the app and choose **Open**, or run `xattr -dr com.apple.quarantine TreadmillControl.app`.

## Connection Tips

- **Power on the treadmill** and connect inside the app — do **not** pair the treadmill's Bluetooth speaker in system Bluetooth settings.
- **Only one device** can connect directly to a treadmill's BLE radio at a time; disconnect on one device before connecting from another.
- If the treadmill accepts BLE commands without starting the belt, **power-cycle the treadmill** (main switch off for 5–10 seconds, then back on) to clear its BLE daughterboard state.
- On **Android 11 and older**, the OS requires Location permission for Bluetooth Low Energy scanning (Android 12+ uses `BLUETOOTH_SCAN` with `neverForLocation`).

## Contributing

Contributions, protocol dumps, and PRs are welcome! See [CONTRIBUTING.md](CONTRIBUTING.md) for project layout, testing, and how to add new treadmill protocols.

## License

MIT License — see [LICENSE](LICENSE). Note that `flutter_blue_plus` 2.x is configured with `License.nonprofit`.
