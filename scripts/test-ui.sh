#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Run in a logged-in macOS desktop session. All input goes to this test process.
stage="$(mktemp -d -t WorkModeUITests)"
trap 'rm -R "$stage"' EXIT

# Keep the real delegate and its private properties available to its test
# extension. Exclude the single-instance check and the production entry point.
awk '/^final class AppDelegate:/ { in_delegate = 1 }
     /^private let showMenuNotification/ { sub(/local\.anik\.WorkMode\./, "local.anik.WorkModeUITests.") }
     { print }
     in_delegate && /^}/ { found_end = 1; exit }
     END { if (!found_end) exit 1 }' Sources/main.swift > "$stage/main.swift"
cat Tests/UI/InteractionChecks.swift >> "$stage/main.swift"

xcrun swiftc -swift-version 5 -target arm64-apple-macos14.0 \
    -framework AppKit -framework SwiftUI -framework Carbon \
    Sources/{AccentColor,AppModel,HotKeyManager,MenuView,Shortcut,ToastController,WorkMode}.swift \
    Tests/UI/IsolatedServices.swift "$stage/main.swift" -o "$stage/WorkModeUITests"
"$stage/WorkModeUITests"
