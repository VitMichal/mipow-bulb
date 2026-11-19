#!/bin/bash
# Builds MiPow Bulb.app into ./build
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="build/MiPow Bulb.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/MiPowBulb "$APP/Contents/MacOS/MiPowBulb"
cp Support/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built: $APP"
