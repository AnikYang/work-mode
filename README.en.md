<p align="center"><img src="docs/assets/app-icon.png" width="100" alt="Work Mode sun icon"></p>

<h1 align="center">Work Mode</h1>
<p align="center">Keep your Mac awake while AI works.</p>
<p align="center">
  <a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip"><img src="docs/assets/download.svg" width="280" height="56" alt="Download the latest Work Mode for macOS"></a>
</p>
<p align="center"><strong><a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip">Download latest version</a></strong> · <a href="https://github.com/AnikYang/work-mode/releases/latest">Release notes & checksums</a></p>
<p align="center">Apple Silicon (M series) · macOS 14+ · Free · MIT licensed</p>
<p align="center"><a href="README.md">简体中文</a> · English</p>

Work Mode is a lightweight macOS menu bar app for long AI tasks. Press **F6** to open the mode selector at the top of the screen, or choose **Off**, **On**, or **Auto** from the menu bar.

The default shortcut repurposes the MacBook’s built-in **F6 Do Not Disturb key**. Press the moon key directly, without holding Fn.

<p align="center"><img src="docs/assets/work-mode-hud.png" width="504" alt="Work Mode 1.6 Liquid Glass selector with moon, sun and blue A buttons"></p>
<p align="center"><img src="docs/assets/work-mode-menu.png" width="334" alt="Work Mode menu bar settings while Codex is running"></p>

## Features

- **Off** shows a gray crescent moon. Your Mac and display can sleep according to your system settings.
- **On** shows a sun and continuously prevents idle sleep for both your Mac and display. The sun defaults to amber and supports custom colors.
- **Auto** shows a blue A. A filled circle means Work Mode is keeping your Mac awake. An outline means macOS can put it to sleep.
- The larger 456 × 72 pt selector uses native AppKit and SwiftUI Liquid Glass controls on macOS 26+. It follows system appearance and transparency settings. macOS 14 and 15 use system material.
- **Shortcut-only access** is available under “隐藏菜单栏图标” (Hide Menu Bar Icon). Press **F6** or your shortcut, then click the gear to open settings. Turn the option off to restore the icon.
- The menu bar dropdown includes shortcut, color and login settings, plus help and app information.
- Choose a global shortcut from F1–F20 or a combination with Command, Option, or Control. Changing the shortcut or quitting normally restores the built-in Focus key.
- Enable “登录时启动” (Launch at Login) to start Work Mode in the menu bar when you sign in. Auto is remembered across launches. A manual On setting lasts for the current launch.

Work Mode repurposes the F6 moon key. macOS continues to manage notifications and Focus.

### Auto mode

Your Mac and display stay awake while any detected task is running. When all tasks finish or report that they are waiting for your approval or reply, macOS can sleep according to your idle timer. Work Mode keeps your Mac awake again as soon as it detects work resuming. If a running task temporarily stops reporting its status, Work Mode continues to protect it until detection recovers or the task process exits.

Auto periodically discovers tools that have created a local user profile. For tools that need task notifications, Work Mode automatically adds rules or plugins to the tool’s user configuration. Switching modes stops detection and leaves these integrations in place.

- **Codex, WorkBuddy, Antigravity and Claude Code** use local task or session status.
- **Qoder, Qoder CN, Kimi Code, Cursor, Gemini CLI and GitHub Copilot CLI** receive local event hooks. Work Mode also checks available local task records for Qoder and Kimi Code.
- **OpenCode** uses a plugin installed automatically in your user configuration.
- **DeepSeek Harness** uses its own plugin manager. Launch the desktop app once and quit it completely so Work Mode can install the plugin. The changes take effect the next time you open it.

Task, subagent and approval events vary by tool and version. Some tools need a restart or a new session to load changes. Check the menu for integration issues. Detection depends on the tool running your task, including when you use a DeepSeek model. Choose On for browser-based tools, remote jobs or tools that cannot report local status.

## Install and use

**[Download Work-Mode-arm64.zip](https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip)**, unzip it, then drag `Work Mode.app` into Applications. Quit the old version before replacing it during an update. This build supports Apple Silicon only, not Intel Macs.

Distributed builds are ad-hoc signed and are not yet Developer ID signed or notarized. The interface is currently in Simplified Chinese.

1. Open `Work Mode.app`. It starts in Off on first launch. Click the menu bar icon to select any mode directly.
2. Press the **F6 moon key** once to open the selector and keep the current mode. While it is visible, each subsequent press cycles **Off → On → Auto → Off**. You can also click a mode. Custom shortcuts work the same way.
3. Click the power button on the left to toggle Launch at Login. The gear opens settings beneath the selector.
4. Click the shortcut control in the dropdown to record a shortcut. Press Escape or dismiss the dropdown to cancel. Click “恢复 F6” to restore the default.
5. Expand “开启时的颜色” to select a preset or enter a `#RRGGBB` value and click “应用”. The Auto icon always stays blue.
6. Open “关于与使用” for the version, GitHub address, and quick help. “GitHub · Star 支持” opens this repository so you can star the project. “退出 Work Mode” quits, releases sleep assertions, and restores the Focus key.

The hidden icon setting persists across launches. When hidden, reopening the app in Applications keeps settings closed. If the shortcut becomes unavailable, Work Mode keeps or restores the menu bar icon.

The selector closes after about three seconds of inactivity. Opening settings with the gear keeps the selector visible. Clicking outside or leaving settings idle for about 30 seconds closes both.

## Build and test

Use an Apple Silicon Mac running macOS 14+, with the **macOS 26+ SDK** from Xcode 26+ or matching Command Line Tools.

```sh
git clone https://github.com/AnikYang/work-mode.git
cd work-mode
bash scripts/build.sh
bash scripts/test.sh
bash scripts/test-ui.sh  # Run in a logged-in macOS desktop session
open "build/Work Mode.app"
bash scripts/package.sh
```

No third-party packages are needed. Packaging creates `build/Work-Mode-arm64.zip` and `build/SHA256SUMS.txt`. Keep these asset names when publishing releases so the README download button always targets the latest version.

Core tests use temporary session data to check concurrent tasks, stale state after a process exits, and release of power assertions after the last task ends. They also cover mode and color preferences, status icons, global shortcuts, and keyboard mapping restoration. The tests briefly register a test shortcut and power assertions without changing real keyboard mappings.

Opt into the real built-in keyboard mapping test on a MacBook desktop session:

```sh
WORKMODE_HARDWARE_TESTS=1 bash scripts/test.sh
```

This temporarily remaps the Focus key and restores the original mappings. To check the physical key, switch to another app and press F6 twice. The first press should open the selector and the second should switch modes. The Do Not Disturb setting should stay the same.

## Scope

- Prevents **automatic idle sleep**. Lid closure, manual sleep, shutdown, and low-battery protection remain controlled by macOS.
- Does not change screen savers, locking policies, connectivity, or AI service limits.
- Focus-key takeover targets the built-in keyboard. External keyboards can use standard F6 or another shortcut.
- After a forced termination, reopen the app and quit normally to restore the mapping. Rebooting also clears temporary mappings.

## Implementation and contributing

SwiftUI and AppKit provide the UI. Carbon handles global shortcuts. IOKit holds `PreventUserIdleSystemSleep` and `PreventUserIdleDisplaySleep` assertions. The keyboard remap uses Apple's [TN2450](https://developer.apple.com/library/archive/technotes/tn2450/) API and preserves existing mappings.

If Work Mode helps you, a **Star** on GitHub helps others discover it.

See [CONTRIBUTING.md](CONTRIBUTING.md). Licensed under the [MIT License](LICENSE).
