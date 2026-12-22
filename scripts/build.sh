#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
APP_DIR="$BUILD_DIR/Work Mode.app"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Helpers"

xcrun swiftc -swift-version 5 -O -whole-module-optimization \
    -target arm64-apple-macos14.0 \
    "$PROJECT_ROOT"/Sources/{WorkMode,AgentEvents,AgentActivity,ClaudeSessionRegistry,KimiActivity}.swift \
    "$PROJECT_ROOT/scripts/AgentEvent/main.swift" -o "$APP_DIR/Contents/Helpers/WorkModeEvent"
codesign --force --sign - "$APP_DIR/Contents/Helpers/WorkModeEvent"

xcrun swiftc -swift-version 5 -O -whole-module-optimization \
    -target arm64-apple-macos14.0 \
    -framework AppKit -framework SwiftUI -framework Carbon -framework IOKit \
    "$PROJECT_ROOT"/Sources/*.swift -o "$APP_DIR/Contents/MacOS/WorkMode"
install -m 644 "$PROJECT_ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_ROOT/Resources/OpenCode.js" "$APP_DIR/Contents/Resources/"
ditto "$PROJECT_ROOT/Resources/DeepSeekPlugin" "$APP_DIR/Contents/Resources/DeepSeekPlugin"
xcrun swift "$PROJECT_ROOT/scripts/GenerateIcon.swift" "$BUILD_DIR/AppIcon.iconset"
iconutil -c icns "$BUILD_DIR/AppIcon.iconset" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
printf 'Built: %s\n' "$APP_DIR"
