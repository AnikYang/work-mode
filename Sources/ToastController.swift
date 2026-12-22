import AppKit
import ServiceManagement
import SwiftUI

private final class ToastPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ToastHostingView: NSHostingView<ToastView> {
    // Work Mode is usually in the background when its shortcut is pressed.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ToastView: View {
    @ObservedObject var model: AppModel
    let openSettings: () -> Void

    private var loginState: String {
        if model.loginStatus == .requiresApproval { return "需要在系统设置中批准" }
        return model.launchesAtLogin ? "已开启" : "已关闭"
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button {
                model.setLaunchAtLogin(!model.launchesAtLogin)
                if model.loginError != nil || model.loginStatus == .requiresApproval {
                    openSettings()
                }
            } label: {
                Image(systemName: "power")
                    .frame(width: 30, height: 30)
                    .foregroundStyle(model.launchesAtLogin ? Color.accentColor : Color.primary)
            }
            .accessibilityLabel("登录时启动")
            .accessibilityValue(loginState)
            .accessibilityIdentifier("toastLogin")
            .help("登录时启动 · \(loginState)")

            ModePicker(model: model, inToast: true)
                .frame(maxWidth: .infinity)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .foregroundStyle(.primary)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel("打开 Work Mode 设置")
            .accessibilityIdentifier("toastSettings")
            .help("打开 Work Mode 设置")
        }
        .font(.system(size: 18, weight: .medium))
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder var body: some View {
        if #available(macOS 26.0, *) {
            controls.buttonStyle(.glass)
                .environment(\.appearsActive, true)
                .allowsWindowActivationEvents()
        } else {
            controls.buttonStyle(.bordered).background(.regularMaterial, in: Capsule())
        }
    }
}

final class ToastController {
    private var panel: ToastPanel?
    private var dismissal: Timer?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var pinned = false

    var isVisible: Bool { panel?.isVisible == true }

    func isPinnedWindow(_ window: NSWindow?) -> Bool {
        pinned && panel === window
    }

    func dismissPinnedToast() {
        if pinned { dismiss() }
    }

    func dismiss() {
        stopMonitoring()
        pinned = false
        panel?.orderOut(nil)
        panel = nil
    }

    func resetTimeout() {
        guard let panel, !pinned else { return }
        dismissal?.invalidate()
        let timer = Timer(timeInterval: 3, repeats: false) { [weak self, weak panel] _ in
            guard let self, let panel, self.panel === panel, !self.pinned else { return }
            self.dismiss()
        }
        dismissal = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func show(model: AppModel, openSettings: @escaping (NSPanel) -> Void) {
        if isVisible { resetTimeout(); return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let size = NSSize(width: min(456, screen.visibleFrame.width - 20), height: 72)
        let rect = NSRect(x: screen.visibleFrame.midX - size.width / 2,
                          y: screen.visibleFrame.maxY - size.height - 14,
                          width: size.width, height: size.height)
        let panel = ToastPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.title = "Work Mode 模式选择"
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]

        model.refreshLoginStatus()
        let view = ToastView(model: model) { [weak self, weak panel] in
            guard let self, let panel, self.panel === panel, !self.pinned else { return }
            self.pinned = true
            // The settings popover takes over outside clicks and its longer timeout.
            self.stopMonitoring()
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, let panel, self.panel === panel, self.pinned else { return }
                openSettings(panel)
            }
        }
        let host = ToastHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        if #available(macOS 26.0, *) {
            // Let AppKit sample the desktop directly through the transparent
            // panel. Its regular glass follows the system appearance and
            // accessibility settings without a hard-coded opacity or blur.
            let glass = NSGlassEffectView(frame: host.frame)
            glass.style = .regular
            glass.cornerRadius = size.height / 2
            #if compiler(>=6.4)
            if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
            #endif
            host.autoresizingMask = [.width, .height]
            glass.contentView = host
            panel.contentView = glass
        } else {
            panel.contentView = host
        }
        self.panel = panel
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.14
            panel.animator().alphaValue = 1
        }
        monitorClicks()
        resetTimeout()
        NSAccessibility.post(element: panel, notification: .announcementRequested,
                             userInfo: [.announcement: "Work Mode，当前为\(model.mode.title)",
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private func monitorClicks() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            guard let self, let panel = self.panel, !self.pinned else { return event }
            if event.window === panel { self.resetTimeout() }
            else { self.dismiss() }
            return event
        }
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            guard let self, !self.pinned else { return }
            self.dismiss()
        }
    }

    private func stopMonitoring() {
        dismissal?.invalidate()
        dismissal = nil
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        localMonitor = nil
        globalMonitor = nil
    }
}
