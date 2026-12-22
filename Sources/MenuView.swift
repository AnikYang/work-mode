import AppKit
import ServiceManagement
import SwiftUI

private typealias ViewState<Value> = SwiftUI.State<Value>

/// The picker has no opaque segmented-control track. The shared selection
/// moves between three real buttons, leaving the glass visible between them.
struct ModePicker: View {
    @ObservedObject var model: AppModel
    var inToast = false
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.colorScheme) private var scheme

    private var height: CGFloat { inToast ? 48 : 37 }

    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 0) { choices }
            } else {
                choices
            }
        }
        .frame(height: height)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("工作模式")
        .accessibilityIdentifier(inToast ? "toastModePicker" : "workModePicker")
    }

    private var choices: some View {
        HStack(spacing: inToast ? 4 : 2) {
            ForEach(WorkMode.allCases, id: \.self) { mode in
                modeButton(mode)
            }
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: model.mode)
    }

    private func modeButton(_ mode: WorkMode) -> some View {
        let selected = model.mode == mode
        let enabled = model.mode == .auto && model.isEnabled
        let tint = Color(nsColor: mode.tintColor(accent: model.accentColor))
        let moon = Color(white: scheme == .dark ? 0.78 : 0.32)
        let iconColor: Color = mode == .auto && enabled ? .white : mode == .off ? moon : tint
        return Button {
            model.setMode(mode)
        } label: {
            let label = HStack(spacing: inToast ? 7 : 5) {
                Image(systemName: mode.symbolName(enabled: enabled))
                    .font(.system(size: inToast ? 20 : 16, weight: .medium))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(iconColor, tint)
                    .accessibilityHidden(true)
                Text(mode.title)
                    .font(.system(size: inToast ? 16 : 13, weight: selected ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .underline(selected && differentiate)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(Capsule())
            if selected, #available(macOS 26.0, *) {
                let glass: Glass = mode == .off ? .regular : .regular.tint(tint.opacity(0.72))
                label.glassEffect(glass.interactive(), in: Capsule())
                    .glassEffectID("selection", in: selection)
            } else if selected {
                label.background(tint.opacity(0.2), in: Capsule())
            } else {
                label
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier((inToast ? "toast-" : "menu-") + mode.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(hint(mode))
    }

    private func hint(_ mode: WorkMode) -> String {
        switch mode {
        case .off: return "允许系统按闲置时间休眠"
        case .on: return "持续保持电脑和屏幕唤醒"
        case .auto: return model.mode == .auto ? model.autoStatusText : "有 Agent 在执行任务时保持唤醒"
        }
    }
}

struct MenuView: View {
    @ObservedObject var model: AppModel
    @ViewState<Bool> private var showsColors = false
    @ViewState<Bool> private var showsHelp = false
    @ViewState<String> private var hexDraft = ""
    @ViewState<Bool> private var colorError = false
    @FocusState private var colorFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var accent: Color { Color(nsColor: model.accentColor.nsColor) }
    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    private var statusText: String {
        switch model.mode {
        case .off: return "允许系统自动休眠"
        case .on: return model.isEnabled ? "电脑与屏幕保持唤醒" : "未能保持唤醒"
        case .auto: return model.autoStatusText
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 42, height: 42)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Work Mode").font(.system(size: 17, weight: .semibold))
                    if showsHelp { note("版本 \(version) · MIT 开源") }
                    else { note(statusText) }
                }
                Spacer(minLength: 0)
            }
            if showsHelp {
                helpContent
            } else {
                settings
            }
            Divider()
            HStack {
                Button {
                    model.cancelRecording()
                    colorFieldFocused = false
                    showsHelp.toggle()
                } label: {
                    Label(showsHelp ? "返回设置" : "关于与使用", systemImage: showsHelp ? "chevron.backward" : "info.circle")
                }
                .accessibilityIdentifier("aboutWorkMode")
                Spacer()
                Button("退出 Work Mode") { NSApp.terminate(nil) }
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(.horizontal, 19)
        .padding(.vertical, 17)
        .frame(width: 334)
        .fixedSize(horizontal: false, vertical: true)
        .onDisappear {
            showsHelp = false
            showsColors = false
            colorFieldFocused = false
        }
    }

    @ViewBuilder private var settings: some View {
        ModePicker(model: model)
        if model.mode == .auto, let notice = model.integrationNotice {
            note(notice).accessibilityIdentifier("integrationNotice")
        }
        Divider()
        HStack {
            rowLabel("快捷键", "keyboard")
            Spacer()
            if model.shortcut != .defaultShortcut && !model.isRecording {
                Button("恢复 F6", action: model.resetShortcut).buttonStyle(.link).font(.callout)
            }
            Button {
                colorFieldFocused = false
                model.beginRecording()
            } label: {
                Text(model.isRecording ? "按下快捷键…" : model.shortcut.displayName)
                    .font(.system(.callout, design: .rounded, weight: .semibold))
                    .frame(minWidth: 44)
            }
            .controlSize(.regular)
            .buttonBorderShape(.capsule)
            .accessibilityLabel(model.isRecording ? "录制中，按 Esc 取消" : "更改快捷键，当前为 \(model.shortcut.displayName)")
            .accessibilityIdentifier("shortcutRecorder")
        }
        if model.isRecording {
            note("按 F1–F20 或组合键，按 Esc 取消。")
        }
        Button {
            model.cancelRecording()
            hexDraft = model.accentColor.hex
            colorError = false
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.15)) { showsColors.toggle() }
        } label: {
            HStack(spacing: 8) {
                rowLabel("开启时的颜色", "paintpalette")
                Spacer()
                Circle().fill(accent).frame(width: 15, height: 15)
                    .overlay(Circle().stroke(.primary.opacity(0.15), lineWidth: 0.5))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(showsColors ? 90 : 0))
            }
            .frame(minHeight: 23)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("开启时的颜色，\(model.accentColor.hex)")
        .accessibilityIdentifier("colorDisclosure")
        if showsColors { colorOptions }
        if let error = model.errorMessage {
            warning(error).accessibilityIdentifier("errorMessage")
        }
        Divider()
        Toggle(isOn: Binding(get: { model.launchesAtLogin }, set: model.setLaunchAtLogin)) {
            rowLabel("登录时启动", "power").frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        if model.loginStatus == .requiresApproval {
            Button("在系统设置中批准") { SMAppService.openSystemSettingsLoginItems() }.buttonStyle(.link)
        }
        if let error = model.loginError { warning("无法更新登录项，\(error)") }
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { model.menuBarHidden }, set: model.setMenuBarHidden)) {
                rowLabel("隐藏菜单栏图标", "menubar.rectangle").frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .accessibilityIdentifier("hideMenuBar")
            .disabled(!model.menuBarHidden && !model.canHideMenuBar)
            note(model.canHideMenuBar || model.menuBarHidden
                 ? "隐藏后，按 \(model.shortcut.displayName) 再点齿轮打开设置。"
                 : "设好可用的快捷键后才能隐藏图标。")
                .padding(.leading, 29)
        }
    }

    private func rowLabel(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).frame(width: 20).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(text)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var colorOptions: some View {
        HStack(spacing: 13) {
            ForEach(AccentColor.presets, id: \.color.hex) { preset in
                Button {
                    model.setAccentColor(preset.color)
                    hexDraft = preset.color.hex
                    colorError = false
                } label: {
                    Circle().fill(Color(nsColor: preset.color.nsColor))
                        .frame(width: 21, height: 21)
                        .padding(3)
                        .overlay(Circle().stroke(model.accentColor == preset.color ? Color.primary.opacity(0.6) : .clear, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(preset.name)
                .accessibilityValue(model.accentColor == preset.color ? "已选中" : "")
            }
        }
        .padding(.leading, 29)
        HStack(spacing: 8) {
            Text("色值").foregroundStyle(.secondary)
            TextField("#RRGGBB", text: $hexDraft)
                .font(.system(.callout, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .focused($colorFieldFocused)
                .onSubmit(applyColor)
                .accessibilityLabel("自定义亮起颜色，十六进制色值")
            Button("应用", action: applyColor).disabled(AccentColor(hex: hexDraft) == nil)
        }
        .padding(.leading, 29)
        if colorError { warning("请输入六位色值，例如 #E99A23。") }
    }

    @ViewBuilder private var helpContent: some View {
        Divider()
        VStack(alignment: .leading, spacing: 12) {
            Label("快捷键", systemImage: "keyboard").font(.headline)
            note("按 \(model.shortcut.displayName) 打开选择器，再按可依次切换模式，也可以直接点选。左侧电源键控制登录时启动，右侧齿轮打开设置。")
            Label("自动模式", systemImage: "a.circle").font(.headline)
            note("蓝色实心 A 表示正在保持唤醒。所有任务结束或都在等待操作时，A 变为空心，Mac 按系统设置休眠。")
            note("月亮表示关闭防休眠。通知、合盖和手动睡眠仍由系统管理。")
            Link(destination: URL(string: "https://github.com/AnikYang/work-mode")!) {
                VStack(alignment: .leading, spacing: 3) {
                    Label("GitHub · Star 支持", systemImage: "star")
                    Text("github.com/AnikYang/work-mode").font(.callout)
                }
            }
        }
    }

    private func applyColor() {
        guard let color = AccentColor(hex: hexDraft) else { colorError = true; return }
        model.setAccentColor(color)
        hexDraft = color.hex
        colorError = false
        colorFieldFocused = false
    }
}
