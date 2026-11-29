import AppKit
import Carbon
import SwiftUI

// Keep the old notification name so an already running older copy can still respond.
private let showMenuNotification = Notification.Name("local.anik.WorkMode.showSettings")

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let settingsIdleTimeout: TimeInterval = 30
    private static let mouseDownEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]

    private var model: AppModel!
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private let toast = ToastController()
    private var settingsEventMonitor: Any?
    private var outsideClickMonitor: Any?
    private var settingsIdleTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        configureEditingMenu()
        model = AppModel(resumeKeepAwake: CommandLine.arguments.contains("--resume-keep-awake"))
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(toggleMenu)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        popover.animates = false
        popover.behavior = .applicationDefined
        popover.delegate = self
        let controller = NSHostingController(rootView: MenuView(model: model))
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller

        model.onStatusChange = { [weak self] in self?.updateStatus() }
        model.onFeedback = { [weak self] in
            guard let self else { return }
            // The open dropdown already shows the result; avoid a second prompt.
            if !self.popover.isShown {
                self.toast.show(mode: self.model.mode, enabled: self.model.isEnabled) { [weak self] panel in
                    guard let self else { panel.orderOut(nil); return }
                    self.openSettingsFromToast(panel)
                }
            }
        }
        updateStatus()

        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showMenu),
                                                            name: showMenuNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        let event = NSAppleEventManager.shared().currentAppleEvent
        let launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !launchedAtLogin { showMenu() }
    }

    private func configureEditingMenu() {
        // Accessory apps still need the standard responder-chain editing commands.
        let menu = NSMenu()
        let editing = NSMenuItem()
        let submenu = NSMenu(title: "编辑")
        submenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        submenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        submenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        submenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editing.submenu = submenu
        menu.addItem(editing)
        NSApp.mainMenu = menu
    }

    private func updateStatus() {
        guard let button = statusItem.button else { return }
        button.image = StatusIcon.make(enabled: model.isEnabled, color: model.accentColor)
        let state: String
        switch model.mode {
        case .off: state = "已关闭"
        case .on: state = "已开启 · 电脑与屏幕保持唤醒"
        case .auto: state = "自动 · " + model.autoStatusText
        }
        toast.updateVisibleToast(mode: model.mode, enabled: model.isEnabled)
        button.toolTip = "Work Mode \(state)"
        button.setAccessibilityLabel(button.toolTip)
    }

    @objc private func toggleMenu() {
        if popover.isShown { popover.close() } else { showMenu() }
    }

    @objc private func showMenu() {
        guard let button = statusItem.button, !popover.isShown else { return }
        NSApp.activate(ignoringOtherApps: true)
        showPopover(anchoredTo: button)
    }

    private func openSettingsFromToast(_ panel: NSPanel) {
        showMenu()
        // If the status item is hidden, anchor to the still-visible toast.
        if !popover.isShown, let anchor = panel.contentView {
            showPopover(anchoredTo: anchor)
        }
        if !popover.isShown { toast.dismissPinnedToast() }
    }

    private func showPopover(anchoredTo view: NSView) {
        model.refreshLoginStatus()
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidShow(_ notification: Notification) {
        let activity: NSEvent.EventTypeMask = [
            .keyDown, .scrollWheel, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
        ]
        settingsEventMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.mouseDownEvents.union(activity)) { [weak self] event in
            guard let self else { return event }
            return self.handleSettingsEvent(event)
        }
        // The toast can open settings while another app is already active.
        // Monitor clicks in other apps as well as those dispatched to Work Mode.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: Self.mouseDownEvents) { [weak self] _ in
            self?.popover.close()
        }
        let timer = Timer(timeInterval: Self.settingsIdleTimeout, repeats: false) { [weak self] _ in
            self?.popover.close()
        }
        settingsIdleTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func handleSettingsEvent(_ event: NSEvent) -> NSEvent? {
        guard popover.isShown else { return event }
        let inSettings = event.window.map { $0 === popover.contentViewController?.view.window } ?? false
        if [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type),
           !inSettings, !toast.isPinnedWindow(event.window),
           event.window == nil || event.window !== statusItem.button?.window {
            popover.close()
            return event
        }
        if inSettings || toast.isPinnedWindow(event.window) {
            settingsIdleTimer?.fireDate = Date().addingTimeInterval(Self.settingsIdleTimeout)
        }
        if inSettings, event.type == .keyDown {
            if model.isRecording {
                model.record(event)
                return nil
            }
            if event.keyCode == 53 {
                popover.close()
                return nil
            }
        }
        return event
    }

    private func stopMonitoringSettings() {
        if let settingsEventMonitor { NSEvent.removeMonitor(settingsEventMonitor) }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        settingsEventMonitor = nil
        outsideClickMonitor = nil
        settingsIdleTimer?.invalidate()
        settingsIdleTimer = nil
    }

    func popoverDidClose(_ notification: Notification) {
        stopMonitoringSettings()
        toast.dismissPinnedToast()
        model.cancelRecording()
    }

    @objc private func didWake() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.model.refreshKeyboard() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenu()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopMonitoringSettings()
        model.shutdown()
    }
}

// A development build and an installed copy must not compete for the same hotkey.
if let existing = NSRunningApplication.runningApplications(withBundleIdentifier: "local.anik.WorkMode")
    .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
    DistributedNotificationCenter.default().postNotificationName(showMenuNotification, object: nil, deliverImmediately: true)
    existing.activate(options: [])
    exit(0)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
