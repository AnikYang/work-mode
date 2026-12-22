#!/bin/bash
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$PROJECT_ROOT/build"
xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 \
    -framework AppKit -framework Carbon -framework IOKit \
    "$PROJECT_ROOT/Sources/PowerManager.swift" \
    "$PROJECT_ROOT/Sources/WorkMode.swift" \
    "$PROJECT_ROOT/Sources/AgentActivity.swift" \
    "$PROJECT_ROOT/Sources/AgentEvents.swift" \
    "$PROJECT_ROOT/Sources/AgentIntegrations.swift" \
    "$PROJECT_ROOT/Sources/DeepSeekActivity.swift" \
    "$PROJECT_ROOT/Sources/QoderActivity.swift" \
    "$PROJECT_ROOT/Sources/KimiActivity.swift" \
    "$PROJECT_ROOT/Sources/AgentActivityMonitor.swift" \
    "$PROJECT_ROOT/Sources/AntigravityActivity.swift" \
    "$PROJECT_ROOT/Sources/ClaudeActivity.swift" \
    "$PROJECT_ROOT/Sources/ClaudeSessionRegistry.swift" \
    "$PROJECT_ROOT/Sources/WorkBuddyActivity.swift" \
    "$PROJECT_ROOT/Sources/AccentColor.swift" \
    "$PROJECT_ROOT/Sources/Shortcut.swift" \
    "$PROJECT_ROOT/Sources/HotKeyManager.swift" \
    "$PROJECT_ROOT/Sources/FocusKeyRemapper.swift" \
    "$PROJECT_ROOT"/Tests/*.swift -o "$PROJECT_ROOT/build/WorkModeTests"
"$PROJECT_ROOT/build/WorkModeTests"
