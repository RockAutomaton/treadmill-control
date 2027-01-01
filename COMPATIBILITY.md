# Treadmill Compatibility Matrix

Treadmill Control supports 6 BLE protocol families via a modular `ProtocolRegistry` and per-device quirk profiles.

| Protocol | Service UUID | Typical Brands / Models | Speed | Pause | Incline | Status |
| --- | --- | --- | :---: | :---: | :---: | --- |
| **FitShow** | `0xFFF0` | `FS-` / `LJJ-` walking pads, Kiddoza, YPOO, OEM FitShow pads | Yes | v1.1 / soft-pause | Auto (signed ±%) | Verified on hardware (`FS-C3FD07` / `LJJ-07FDC3`) |
| **FTMS** | `0x1826` | Horizon, Bowflex, Merach, Urevo, Sperax, Mobvoi, LifeSpan, Technogym | Yes | Yes | Auto (`2AD5` + `2ACC`) | Implemented (`Reset 0x01` retry fallback) |
| **KingSmith** | `0xFE00` | WalkingPad A1, P1, C2, R1, R2, X21 | Yes | Stop/Pause | Flat | Implemented (Manual & Auto foot-sensing modes) |
| **Serial OEM** | `0xFFE0` | DeerRun, PitPat, WellFit, HM-10 / CC2541 OEM pads | Yes | Yes / soft-pause | Auto | Implemented (FitShow-framed over `FFE0`) |
| **Sole / Spirit** | ISSC UART | Sole F63/F80/F85, Spirit, XTERRA | Yes | Yes | Yes (`0x12`) | Implemented |
| **Domyos** | ISSC UART | Decathlon Domyos T520, T900, Run100E, Run500, EL520 | Yes | Stop/Pause | Yes | Implemented |

### Per-Device Quirk Overrides

If your treadmill connects but behaves slightly oddly, open **Settings & Diagnostics → Device Profile & Quirks** while connected:

- **Hardware reports mph:** Converts US-market consoles that send mph digits in a km/h field.
- **Force soft-pause:** Immediately stops the belt while keeping session timer/distance/calories frozen until Resume.
- **Disable incline controls:** Hides incline UI on flat pads that advertise phantom incline bytes.

### Helping Add Your Treadmill

1. Connect to your treadmill inside **Treadmill Control**.
2. Open **Settings & Diagnostics → Record Remote (15s)**.
3. Press **Start → Speed+ → Speed− → Pause/Stop** on your physical remote during the 15-second capture.
4. The annotated hex capture is automatically copied to your clipboard.
5. Open an issue using the [New Treadmill / Protocol Support](.github/ISSUE_TEMPLATE/new-treadmill-support.md) template.
