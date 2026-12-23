#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="AirPodsSmartMic"
BUILD_DIR="$SCRIPT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$SCRIPT_DIR/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

ARCH="$(uname -m)"
swiftc \
    -O \
    -target "${ARCH}-apple-macosx14.0" \
    -framework AppKit \
    -framework SwiftUI \
    -framework CoreAudio \
    -framework Carbon \
    -framework CoreMotion \
    -framework AVFoundation \
    -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME" \
    "$SCRIPT_DIR/Sources/"*.swift

codesign --force --deep --sign - "$APP_BUNDLE"

pkill -f AirPodsSmartMic || true
sleep 0.5
rm -rf "$INSTALL_PATH"
ditto "$APP_BUNDLE" "$INSTALL_PATH"

echo "Built and installed: $INSTALL_PATH"
