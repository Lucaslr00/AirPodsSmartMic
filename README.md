# AirPodsSmartMic

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20CoreAudio-orange?style=flat-square&logo=swift)
![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-brightgreen?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

Native macOS menu bar utility that keeps your AirPods audio crystal clear at your desk and automatically switches to the AirPods microphone when you stand up and walk away.

## Why this exists

Classic Bluetooth on macOS cannot stream high-quality stereo audio (A2DP) and use the AirPods microphone at the same time. The moment an app activates the AirPods mic, macOS forces the headset into the low-bandwidth HFP/SCO telephony profile, making music and call audio sound muffled.

Existing menu bar fixers solve this by locking the input to your Mac's built-in microphone, which breaks down the moment you walk away from your desk during a call.

**AirPodsSmartMic** solves both sides:
- **At your desk:** locks input to your Mac's microphone so your AirPods stay in high-quality A2DP mode.
- **Walking away:** monitors live Bluetooth signal strength (RSSI) and automatically switches input to your AirPods microphone when you move away, then restores clean audio when you sit back down.
- **Anytime override:** press `Option + Shift + A` to toggle modes instantly with a floating capsule HUD.

## Features

- **SwiftUI Control Center Popover:** native translucent menu bar interface with live status, color-coded mode badges, and battery pills for Left, Right, and Case.
- **Live Bluetooth Signal Meter:** real-time RSSI bar (`dBm`) with a visual threshold marker and hysteresis to prevent rapid flickering.
- **One-Click Desk Calibration:** sit at your normal working distance, click **Calibrar Mesa**, and the switch threshold sets itself automatically.
- **Three Operation Modes:** `Automatico` (distance-based), `Mesa` (locked to clean A2DP + Mac mic), and `Andando` (locked to AirPods mic).
- **Global Shortcut (`Option + Shift + A`):** instant mode switching without Accessibility permissions, paired with a native capsule HUD.
- **Launch at Login:** optional `LaunchAgent` toggle right inside the popover.

## Installation

### Option 1: Download Release
1. Download `AirPodsSmartMic-v1.0.0.zip` from the [Releases](https://github.com/Lucaslr00/AirPodsSmartMic/releases) page.
2. Extract and move `AirPodsSmartMic.app` to `/Applications/`.
3. Open the app. If macOS Gatekeeper blocks the ad-hoc signed binary, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/AirPodsSmartMic.app
   ```

### Option 2: Build from Source
Requires Xcode Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/Lucaslr00/AirPodsSmartMic.git
cd AirPodsSmartMic
./build.sh
open /Applications/AirPodsSmartMic.app
```

## Security & Privacy

- **100% offline:** zero network requests, zero analytics, zero telemetry.
- **Zero third-party dependencies:** built exclusively with Apple native frameworks (`AppKit`, `SwiftUI`, `CoreAudio`, `Carbon`).
- **No Accessibility permissions required:** uses Carbon `RegisterEventHotKey` for the global shortcut.
- **Safe process execution:** reads Bluetooth RSSI and battery metrics via `/usr/sbin/system_profiler SPBluetoothDataType -json` with fixed arguments (no shell invocation).

## License

MIT License. See [LICENSE](LICENSE) for details.
