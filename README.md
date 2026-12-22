<p align="center"><img src="docs/assets/app-icon.png" width="100" alt="Work Mode 太阳图标"></p>

<h1 align="center">Work Mode</h1>
<p align="center">运行 AI 时，让 Mac 保持清醒。</p>
<p align="center">
  <a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip"><img src="docs/assets/download.svg" width="280" height="56" alt="立即下载 Work Mode macOS 版"></a>
</p>
<p align="center"><strong><a href="https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip">立即下载最新版</a></strong> · <a href="https://github.com/AnikYang/work-mode/releases/latest">更新说明与校验文件</a></p>
<p align="center">适用于 Apple Silicon（M 系列）· macOS 14+ · 免费 · MIT 开源</p>
<p align="center">简体中文 · <a href="README.en.md">English</a></p>

Work Mode 是一个轻量的 macOS 菜单栏应用。按 **F6** 唤出屏幕顶部的模式选择器，或在菜单栏中直接选择「关闭」「开启」或「自动」。

默认快捷键会接管 MacBook 内置键盘上的 **F6 勿扰键**。直接按月亮图标所在的键即可打开选择器，无需按住 Fn。

<p align="center"><img src="docs/assets/work-mode-hud.png" width="504" alt="Work Mode 1.6 原生液态玻璃选择器，月亮、太阳和蓝色 A 代表三种模式"></p>
<p align="center"><img src="docs/assets/work-mode-menu.png" width="334" alt="Work Mode 菜单栏设置，已识别 Codex 正在运行"></p>

## 功能

- **关闭**显示灰色月亮，允许 Mac 和屏幕按系统设置休眠。
- **开启**显示太阳，持续阻止电脑和屏幕因闲置休眠。太阳默认为琥珀色，可自定义颜色。
- **自动**显示蓝色 A。实心表示正在保持唤醒，空心表示允许系统休眠。
- **原生选择器**在 macOS 26 及以上使用 AppKit 和 SwiftUI 液态玻璃控件，跟随系统外观和透明度设置。新弹窗宽 456 点、高 72 点。macOS 14 和 15 使用系统材质。
- **仅用快捷键唤醒**。打开「隐藏菜单栏图标」后，按 **F6** 或自定义快捷键，再点右侧齿轮即可进入设置。关闭此选项可恢复图标。
- **菜单栏设置**可更改快捷键、太阳颜色和登录时启动选项，也可查看关于与使用说明。
- **全局快捷键**支持 F1–F20，以及带 Command、Option 或 Control 的组合键。更换快捷键或正常退出后恢复月亮键原有功能。
- **登录时启动**让 Work Mode 在登录 macOS 时回到菜单栏。选择「自动」会保留到下次启动，手动「开启」仅对本次运行有效。

Work Mode 接管的是键盘上的 F6 月亮键。通知和专注模式仍由 macOS 管理。

### 自动模式

只要检测到任一任务仍在执行，Work Mode 就会保持电脑和屏幕唤醒。所有任务都已结束或明确在等待你批准、回答时，Mac 恢复按系统闲置时间休眠。任务继续执行后，Work Mode 会重新保持唤醒。已确认运行的任务如果暂时失去状态信号，Work Mode 会继续保护它，直到检测恢复或确认任务进程已退出。

进入「自动」后，Work Mode 会定期查找本机已初始化的工具，并自动接入。需要任务通知的工具会在用户配置中加入规则或插件。切换到其他模式会停止检测，已添加的配置会保留。

- **Codex、WorkBuddy、Antigravity、Claude Code** 通过本机任务或会话状态判断是否正在执行。
- **Qoder、Qoder CN、Kimi Code、Cursor、Gemini CLI、GitHub Copilot CLI** 自动添加本地任务通知规则。Qoder 和 Kimi Code 也会利用可用的本机任务记录。
- **OpenCode** 自动安装用户级插件。
- **DeepSeek Harness** 使用工具自带的插件管理命令接入。桌面版需要先运行一次，再完全退出，插件在下次打开时生效。

各版本可报告的任务、子任务和等待状态有所不同。部分工具需要重新启动或新建会话才能加载配置。遇到接入限制时可查看菜单栏提示。使用 DeepSeek 等模型时，检测能力取决于实际执行任务的工具。网页、远程任务或无法报告状态的工具可使用「开启」。

## 安装与使用

**[下载 Work-Mode-arm64.zip](https://github.com/AnikYang/work-mode/releases/latest/download/Work-Mode-arm64.zip)** → 解压 → 将 `Work Mode.app` 拖入“应用程序”文件夹。更新时先从菜单中退出旧版本，再替换应用。此安装包仅适用于 Apple Silicon，不支持 Intel Mac。

1. 首次打开 `Work Mode.app` 时处于「关闭」。点击菜单栏图标可直接选择任意模式。
2. 首次按 **F6 月亮键**只唤出选择器，保留当前模式。弹窗显示期间，每再按一次就按 **关闭 → 开启 → 自动 → 关闭** 循环切换，也可以直接点击。自定义快捷键的操作相同。
3. 点击选择器左侧的电源按钮切换登录时启动，点击右侧齿轮在弹窗下方打开设置。
4. 在下拉菜单中点击快捷键按钮录制新按键。按 Esc 或关闭下拉菜单取消录制。自定义后可点“恢复 F6”。
5. 展开“开启时的颜色”，选择预设，或输入 `#RRGGBB` 色值后点“应用”。自动模式的 A 始终为蓝色。
6. 点开“关于与使用”查看版本、GitHub 地址和简单教学。点击“GitHub · Star 支持”可打开仓库。点击“退出 Work Mode”会释放防休眠请求并恢复月亮键。

隐藏图标的设置会保留到下次启动。隐藏时，从“应用程序”再次打开 Work Mode 不会弹出设置。快捷键不可用时，Work Mode 会保留或恢复菜单栏图标。

顶部选择器在停止操作约 3 秒后自动收起。用齿轮打开设置后，选择器会保留到设置关闭。点击外部或闲置约 30 秒，设置和选择器会一起收起。

当前发布构建为本地 ad-hoc 签名，尚未进行 Apple 开发者签名与公证，也可以在本机直接构建。软件界面目前使用简体中文。

## 构建与验证

需要 Apple Silicon Mac、macOS 14+，以及 **macOS 26 或更新的 SDK**（Xcode 26+ 或对应的 Command Line Tools）。

```sh
git clone https://github.com/AnikYang/work-mode.git
cd work-mode
bash scripts/build.sh
bash scripts/test.sh
bash scripts/test-ui.sh  # 在已登录的 macOS 桌面运行界面回归测试
open "build/Work Mode.app"
bash scripts/package.sh  # 生成版本 ZIP，并输出 SHA-256
```

无需安装第三方包。应用位于 `build/Work Mode.app`；打包生成 `build/Work-Mode-arm64.zip` 和 `build/SHA256SUMS.txt`。发布时保留这两个附件名称，README 的“最新版”下载链接会自动指向最新 Release。

默认测试用临时会话数据验证并发任务、进程退出后的过期状态，以及最后一个任务结束时释放的电源请求。测试也覆盖模式和颜色偏好、状态图标、全局快捷键和键位映射。测试会短暂注册测试快捷键及电源请求，**不会修改真实键盘映射**。

在带内置键盘的 MacBook 桌面会话中，可以主动运行硬件测试：

```sh
WORKMODE_HARDWARE_TESTS=1 bash scripts/test.sh
```

硬件测试会暂时映射内置月亮键，读取系统结果，再恢复原映射。手动验证时，切到其他应用后按 F6，确认首次按键唤出选择器，再按一次切换模式，系统勿扰状态保持原样。

## 工作边界

- 阻止的是**闲置导致的自动休眠**；合盖、手动睡眠、关机和低电量保护仍由 macOS 控制。
- 不改变屏幕保护程序、锁屏策略、网络连接或 AI 服务自身的限制。
- 月亮键接管目前面向 MacBook **内置键盘**。外接键盘可使用标准 F6 或自定义组合键。
- 正常退出会立即恢复原键位；若被强制终止，重新打开应用后再正常退出即可恢复，系统重启也会清除临时映射。

## 实现与贡献

SwiftUI 和 AppKit 提供界面；Carbon 处理全局快捷键；IOKit 创建 `PreventUserIdleSystemSleep` 与 `PreventUserIdleDisplaySleep` 电源请求。键位接管使用 Apple [TN2450](https://developer.apple.com/library/archive/technotes/tn2450/) 接口，只改变内置键盘的 System Do Not Disturb 映射并保留原映射。

如果它帮到了你，欢迎在页面右上角点 **Star**，让更多人发现这个小工具。

欢迎提交 Issue 和 Pull Request，详见 [贡献指南](CONTRIBUTING.md)。本项目采用 [MIT License](LICENSE)。
