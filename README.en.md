<p align="center"><img src="docs/assets/app-icon.png" width="100" alt="Work Mode sun icon"></p>

<h1 align="center">Work Mode</h1>
<p align="center">Keep your Mac awake while AI works.</p>
<p align="center">
  <a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip"><img src="docs/assets/download.svg" width="280" height="56" alt="Download the latest Work Mode for macOS"></a>
</p>
<p align="center"><strong><a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip">Download latest version</a></strong> · <a href="https://github.com/AnikYang/work-mode/releases/latest">Release notes & checksums</a></p>
<p align="center">Apple Silicon (M series) · macOS 14+ · Free · MIT licensed</p>
<p align="center"><a href="README.md">简体中文</a> · English</p>

Work Mode is a lightweight macOS menu bar app for long AI tasks. Choose **Off**, **On**, or **Auto** from the menu bar, or press **F6** to cycle between them.

It repurposes the MacBook's **F6 Do Not Disturb key** as a keep-awake switch. Press the key with the moon symbol directly—no Fn required.

<p align="center"><img src="docs/assets/work-mode-menu.png" width="280" alt="Work Mode compact menu bar dropdown"></p>

## Features

- A single menu bar dropdown for modes, shortcuts, the sun color, and help.
- The sun uses your chosen color when Work Mode is keeping the Mac awake. Pick a preset or enter a six-digit hex color.
- Prevent idle system sleep and idle display sleep during long AI tasks.
- Take over the built-in Focus key while the default F6 shortcut is selected; restore it when changing shortcuts or quitting normally.
- Record a global shortcut: F1–F20, or a combination with Command, Option, or Control.
- Enable “登录时启动” (Launch at Login) to start Work Mode in the menu bar when you sign in. Auto is remembered across launches. A manual On setting lasts for the current launch.
- Show a native sun capsule at the top of the display, with Liquid Glass on macOS 26+ and system material on older versions.
- Runs locally without an account or third-party runtime dependencies.

Work Mode repurposes the F6 moon key. macOS continues to manage notifications and Focus.

### Auto mode

Auto periodically checks local Codex tasks, local sessions in the WorkBuddy desktop app, Antigravity desktop tasks, and Claude Code sessions. Your Mac and display stay awake while any of them is working. When all are idle, Work Mode releases its power assertions and macOS can sleep according to your idle timer. Work Mode starts keeping the Mac awake again when another task starts.

If an agent's status is temporarily unavailable, the menu names the agent and keeps the Mac awake until it can confirm the status. Choose On for other agents, browser-based tools, or remote jobs without local status.

## Install and use

**[Download Work-Mode-arm64.zip](https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip)**, unzip it, then drag `Work Mode.app` into Applications. Quit the old version before replacing it during an update. This build supports Apple Silicon only, not Intel Macs.

 Distributed builds are ad-hoc signed and are not yet Developer ID signed or notarized. The interface is currently in Simplified Chinese.

1. Open `Work Mode.app`. It starts in Off on first launch. Click the sun in the menu bar to select a mode directly.
2. Press the built-in **F6 moon key** to cycle **Off → On → Auto → Off**. A custom shortcut follows the same sequence.
3. Choose On to keep the Mac and display awake continuously. Choose Off to release Work Mode's power assertions.
4. Click the shortcut control in the dropdown to record a shortcut. Escape or dismissing the dropdown cancels; “恢复 F6” restores the default.
5. Expand “亮起颜色” to select a preset or enter a `#RRGGBB` value and click “应用”.
6. Expand “关于与使用” for the version, GitHub address, and quick help. “GitHub · Star 支持” opens this repository so you can star the project. “退出 Work Mode” quits, releases sleep assertions, and restores the Focus key.

Click the gear on the status capsule to open settings. The capsule stays visible until you close settings.

Color controls and help are collapsed by default. Toggling inside the dropdown updates its status directly; the top capsule appears only when toggling with the dropdown closed.

## Build and test

Use an Apple Silicon Mac running macOS 14+, with the **macOS 26+ SDK** from Xcode 26+ or matching Command Line Tools.

```sh
git clone https://github.com/AnikYang/work-mode.git
cd work-mode
bash scripts/build.sh
bash scripts/test.sh
open "build/Work Mode.app"
bash scripts/package.sh
```

No third-party packages are needed. Packaging creates `build/Work-Mode-arm64.zip` and `build/SHA256SUMS.txt`. Keep these asset names when publishing releases so the README download button always targets the latest version.

Core tests use temporary session data to check concurrent tasks, stale state after a process exits, and release of power assertions after the last task ends. They also cover mode and color preferences, status icons, global shortcuts, and keyboard mapping restoration. The tests briefly register a test shortcut and power assertions without changing real keyboard mappings.

Opt into the real built-in keyboard mapping test on a MacBook desktop session:

```sh
WORKMODE_HARDWARE_TESTS=1 bash scripts/test.sh
```

This temporarily remaps the Focus key and restores the original mappings. Also verify physically that pressing F6 in another app toggles Work Mode without changing Do Not Disturb.

## Scope

- Prevents **automatic idle sleep**. Lid closure, manual sleep, shutdown, and low-battery protection remain controlled by macOS.
- Does not change screen savers, locking policies, connectivity, or AI service limits.
- Focus-key takeover targets the built-in keyboard. External keyboards can use standard F6 or another shortcut.
- After a forced termination, reopen the app and quit normally to restore the mapping. Rebooting also clears temporary mappings.

## Implementation and contributing

SwiftUI and AppKit provide the UI. Carbon handles global shortcuts. IOKit holds `PreventUserIdleSystemSleep` and `PreventUserIdleDisplaySleep` assertions. The keyboard remap uses Apple's [TN2450](https://developer.apple.com/library/archive/technotes/tn2450/) API and preserves existing mappings.

If Work Mode helps you, a **Star** on GitHub helps others discover it.

See [CONTRIBUTING.md](CONTRIBUTING.md). Licensed under the [MIT License](LICENSE).
