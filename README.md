<p align="center"><img src="docs/assets/app-icon.png" width="100" alt="Work Mode 太阳图标"></p>

<h1 align="center">Work Mode</h1>
<p align="center">运行 AI 时，让 Mac 保持清醒。</p>
<p align="center">
  <a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip"><img src="docs/assets/download.svg" width="280" height="56" alt="立即下载 Work Mode macOS 版"></a>
</p>
<p align="center"><strong><a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip">立即下载最新版</a></strong> · <a href="https://github.com/AnikYang/work-mode/releases/latest">更新说明与校验文件</a></p>
<p align="center">适用于 Apple Silicon（M 系列）· macOS 14+ · 免费 · MIT 开源</p>
<p align="center">简体中文 · <a href="README.en.md">English</a></p>

Work Mode 是一个轻量的 macOS 菜单栏应用。用菜单栏或 **F6** 选择「关闭」「开启」或「自动」，控制 Mac 和屏幕何时保持唤醒。

它把 MacBook 键盘上的 **F6 勿扰键**变成 Work Mode 开关：直接按月亮图标所在的键，不需要 Fn。用“保持清醒”替代这个按键原来的用途。

<p align="center"><img src="docs/assets/work-mode-menu.png" width="280" alt="Work Mode 精简菜单栏下拉界面"></p>

## 功能

- **仅菜单栏操作**：模式、快捷键、颜色、关于与教学都在同一个下拉菜单。
- **可自定义亮起颜色**：Work Mode 正在阻止休眠时，太阳显示所选颜色。支持预设和六位十六进制色值，自动保存。
- **为 AI 长任务保持唤醒**：同时阻止电脑和屏幕因闲置自动休眠。
- **接管 F6 勿扰键**：默认接管内置键盘的月亮键，更换快捷键或正常退出后恢复原功能。
- **自定义全局快捷键**：支持 F1–F20，以及带 Command、Option 或 Control 的组合键。
- **登录时启动**：打开“登录时启动”后，Work Mode 会在登录 macOS 时回到菜单栏。选择「自动」会保留到下次启动，手动「开启」仅对本次运行有效。
- **原生太阳胶囊**：用快捷键切换模式时，屏幕顶部会显示新状态，约 3 秒后淡出。
- **本地运行**：无需账号和第三方运行时依赖。

Work Mode 接管的是键盘上的 F6 月亮键。通知和专注模式仍由 macOS 管理。

### 自动模式

自动模式会定期检查本机 Codex 的任务、WorkBuddy 桌面的本地会话、Antigravity 桌面的任务，以及 Claude Code 的会话状态。只要其中一个仍在运行，Work Mode 就会保持电脑和屏幕唤醒。所有任务都空闲后，它会释放防休眠请求，Mac 按系统设置的闲置时间休眠。再次开始任务时，Work Mode 会重新阻止闲置休眠。

如果暂时无法读取某个 Agent 的状态，菜单会显示它的名称，并暂时保持唤醒。其他 Agent、网页或没有本地状态的远程任务，可使用「开启」。

## 安装与使用

**[下载 Work-Mode-arm64.zip](https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip)** → 解压 → 将 `Work Mode.app` 拖入“应用程序”文件夹。更新时先从菜单中退出旧版本，再替换应用。此安装包仅适用于 Apple Silicon，不支持 Intel Mac。

1. 首次打开 `Work Mode.app` 时处于「关闭」。点击菜单栏的太阳可直接选中任意模式。
2. 按 **F6 月亮键**依次切换 **关闭 → 开启 → 自动 → 关闭**。自定义快捷键也按此顺序切换。
3. 选择「开启」可持续阻止电脑和屏幕因闲置休眠。选择「关闭」即可释放 Work Mode 的防休眠请求。
4. 在下拉菜单中点击快捷键按钮录制新按键；按 Esc 或关闭下拉菜单取消录制。自定义后可点“恢复 F6”。
5. 展开“亮起颜色”，选择预设，或输入 `#RRGGBB` 色值后点“应用”。颜色会在重启后保留。
6. 展开“关于与使用”查看版本、GitHub 地址和简单教学；点击“GitHub · Star 支持”可打开仓库。点击“退出 Work Mode”会释放防休眠请求并恢复月亮键。

下拉菜单默认收起颜色选项和说明。菜单内切换开关时直接更新状态；菜单关闭时用快捷键切换，才显示顶部胶囊。
点击胶囊上的齿轮可打开设置，胶囊会保留到设置关闭。

当前发布构建为本地 ad-hoc 签名，尚未进行 Apple 开发者签名与公证，也可以在本机直接构建。软件界面目前使用简体中文。

## 构建与验证

需要 Apple Silicon Mac、macOS 14+，以及 **macOS 26 或更新的 SDK**（Xcode 26+ 或对应的 Command Line Tools）。

```sh
git clone https://github.com/AnikYang/work-mode.git
cd work-mode
bash scripts/build.sh
bash scripts/test.sh
open "build/Work Mode.app"
bash scripts/package.sh  # 生成版本 ZIP，并输出 SHA-256
```

无需安装第三方包。应用位于 `build/Work Mode.app`；打包生成 `build/Work-Mode-arm64.zip` 和 `build/SHA256SUMS.txt`。发布时保留这两个附件名称，README 的“最新版”下载链接会自动指向最新 Release。

默认测试用临时会话数据验证并发任务、进程退出后的过期状态，以及最后一个任务结束时释放的电源请求。测试也覆盖模式和颜色偏好、状态图标、全局快捷键和键位映射。测试会短暂注册测试快捷键及电源请求，**不会修改真实键盘映射**。

在带内置键盘的 MacBook 桌面会话中，可以主动运行硬件测试：

```sh
WORKMODE_HARDWARE_TESTS=1 bash scripts/test.sh
```

硬件测试会暂时映射内置月亮键，读取系统结果，再恢复原映射。实体键行为仍应手动检查：切到其他应用后按 F6，确认 Work Mode 切换且系统勿扰状态没有改变。

## 工作边界

- 阻止的是**闲置导致的自动休眠**；合盖、手动睡眠、关机和低电量保护仍由 macOS 控制。
- 不改变屏幕保护程序、锁屏策略、网络连接或 AI 服务自身的限制。
- 月亮键接管目前面向 MacBook **内置键盘**。外接键盘可使用标准 F6 或自定义组合键。
- 正常退出会立即恢复原键位；若被强制终止，重新打开应用后再正常退出即可恢复，系统重启也会清除临时映射。

## 实现与贡献

SwiftUI 和 AppKit 提供界面；Carbon 处理全局快捷键；IOKit 创建 `PreventUserIdleSystemSleep` 与 `PreventUserIdleDisplaySleep` 电源请求。键位接管使用 Apple [TN2450](https://developer.apple.com/library/archive/technotes/tn2450/) 接口，只改变内置键盘的 System Do Not Disturb 映射并保留原映射。

如果它帮到了你，欢迎在页面右上角点 **Star**，让更多人发现这个小工具。

欢迎提交 Issue 和 Pull Request，详见 [贡献指南](CONTRIBUTING.md)。本项目采用 [MIT License](LICENSE)。
