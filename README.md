# AirPodsSmartMic

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black?style=flat-square&logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20CoreAudio%20%2B%20CoreMotion-orange?style=flat-square&logo=swift)
![Zero Dependencies](https://img.shields.io/badge/Dependencies-Zero-brightgreen?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

![AirPodsSmartMic Preview](assets/preview.png)

**Fix muffled AirPods Bluetooth audio on macOS calls (A2DP vs HFP).** A native macOS menu bar app for AirPods 4, AirPods Pro, and AirPods Max that keeps your audio crystal clear at your desk, automatically switches to the AirPods microphone when you walk away during calls, controls Noise Cancellation modes, monitors battery health, and adds posture/head-gesture chimes.

## Why this exists

Classic Bluetooth on macOS cannot stream high-quality stereo audio (A2DP) and use the AirPods microphone at the same time. The moment an app activates the AirPods mic, macOS forces the headset into the low-bandwidth HFP/SCO telephony profile, making music and call audio sound muffled.

**AirPodsSmartMic** solves this without breaking mobility:
- **Call-Aware Distance Switching:** monitors live Bluetooth RSSI and CoreAudio mic activity. If you are just listening to music and walk around, your audio stays in high-quality A2DP. It only switches to the AirPods mic when you walk away **during an active call**, then restores clean audio when you sit back down.
- **Listening Mode Automation:** switch between Off, Noise Cancellation (ANC), Transparency, and Adaptive right from the popover, or set custom rules for when a call starts and ends.
- **Battery Health Chart:** tracks 24h Left/Right battery history with a live chart.
- **Head Motion & AirPods-Style Chimes:** uses `CMHeadphoneMotionManager` for posture alerts (head tilted down too long) and hands-free call gestures (nod to switch mode, shake to mute/unmute mic), paired with distinct synthesized chimes for muting, unmuting, and mode switching.
- **Anytime Override (`Option + Shift + A`):** instant mode toggle with a floating capsule HUD.

## Features

- **3-Tab SwiftUI Control Center Popover:** `Dashboard`, `Rules`, and `Health` (auto-localized in English and Portuguese).
- **Live Bluetooth Signal Meter:** real-time RSSI bar (`dBm`) with threshold marker, hysteresis, and one-click **Calibrate Desk** button.
- **Listening Mode Control:** native CoreAudio HAL (`lstm`) integration for ANC, Transparency, Adaptive, and Off.
- **Native Sound Engine:** synthesized chimes via `AVAudioEngine` for mode switches, mic mute/unmute, posture reminders, and low battery.
- **Launch at Login:** optional `LaunchAgent` toggle right inside the popover.

## Installation

### Option 1: Download Release
1. Download `AirPodsSmartMic-v2.0.2.zip` from the [Releases](https://github.com/Lucaslr00/AirPodsSmartMic/releases) page.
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
- **Zero third-party dependencies:** built exclusively with Apple native frameworks (`AppKit`, `SwiftUI`, `CoreAudio`, `CoreMotion`, `AVFoundation`, `Carbon`).
- **No Accessibility permissions required:** uses Carbon `RegisterEventHotKey` for the global shortcut.
- **Local-only storage:** battery history is stored locally in `~/Library/Application Support/AirPodsSmartMic/battery_history.json`.

## License

MIT License. See [LICENSE](LICENSE) for details.
