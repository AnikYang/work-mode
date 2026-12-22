
// Appended to AppDelegate by scripts/test-ui.sh so no test-only entry points
// or access changes are required in the application.
private let testShortcut = Shortcut(keyCode: UInt32(kVK_F20), modifiers: UInt32(cmdKey | optionKey | controlKey))

private struct CheckFailure: Error {
    let reason: String
}

private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw CheckFailure(reason: message) }
    print("PASS: \(message)")
}

private func settle(_ seconds: TimeInterval = 0.12) {
    RunLoop.main.run(until: Date().addingTimeInterval(seconds))
}

private func pressShortcut() {
    for type in [NSEvent.EventType.keyDown, .keyUp] {
        let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.control, .option, .command],
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                     context: nil, characters: "", charactersIgnoringModifiers: "",
                                     isARepeat: false, keyCode: UInt16(testShortcut.keyCode))!
        NSApp.sendEvent(event)
    }
    settle()
}

private func click(_ window: NSWindow, x: CGFloat, y: CGFloat? = nil) {
    let point = NSPoint(x: x, y: y ?? window.frame.height / 2)
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    // AppKit controls may consume mouse-up during tracking inside mouseDown.
    // SwiftUI controls may instead expect it in the next application event.
    NSApp.postEvent(event(.leftMouseUp), atStart: true)
    NSApp.sendEvent(event(.leftMouseDown))
    if let up = NSApp.nextEvent(matching: .leftMouseUp, until: Date(), inMode: .default, dequeue: true) {
        NSApp.sendEvent(up)
    }
    settle()
}

private extension AppDelegate {
    // Locate the native switches in this process, in top-to-bottom order.
    // Their frame origins change as the popover's status text wraps.
    func clickSettingsSwitch(login: Bool) throws {
        func switches(_ view: NSView) -> [NSRect] {
            if view is NSSwitch { return [view.convert(view.bounds, to: nil)] }
            return view.subviews.flatMap(switches)
        }
        guard popover.isShown, let view = popover.contentViewController?.view, let window = view.window else {
            throw CheckFailure(reason: "Missing settings popover")
        }
        let frames = switches(view).sorted { $0.midY > $1.midY }
        guard frames.count == 2 else { throw CheckFailure(reason: "Expected two native settings switches") }
        let frame = frames[login ? 0 : 1]
        click(window, x: frame.midX, y: frame.midY)
    }

    func selectorWindow() throws -> NSWindow {
        guard toast.isVisible, let window = NSApp.windows.first(where: {
            $0.isVisible && $0.level == .statusBar && $0.styleMask.contains(.nonactivatingPanel)
        }) else { throw CheckFailure(reason: "Missing floating mode selector") }
        return window
    }

    func verifyInteractions() throws {
        if model == nil { applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification)) }
        defer { applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
        settle()
        try check(model.shortcutAvailable && model.shortcut == testShortcut, "Reserved an isolated test shortcut")
        if popover.isShown { popover.close() }
        settle()
        try check(!toast.isVisible && model.mode == .off, "Starts in Off with the selector closed")

        pressShortcut()
        let panel = try selectorWindow()
        try check(model.mode == .off, "First shortcut opens the selector without changing the mode")
        pressShortcut()
        try check(model.mode == .on && model.isEnabled, "Second shortcut selects On")
        pressShortcut()
        try check(model.mode == .auto && !model.isEnabled, "Auto releases sleep protection for idle agents")
        pressShortcut()
        try check(model.mode == .off && panel.isVisible, "Cycles back to Off in the same panel")

        let width = panel.frame.width
        let edge = panel.frame.height / 2
        click(panel, x: width / 2)
        try check(model.mode == .on && model.isEnabled, "Clicking the center segment selects On")
        click(panel, x: width * 0.75)
        try check(model.mode == .auto && !model.isEnabled, "Clicking the right segment selects Auto")
        click(panel, x: width * 0.25)
        try check(model.mode == .off, "Clicking the left segment selects Off")
        click(panel, x: edge)
        try check(model.launchesAtLogin && !popover.isShown, "Left button toggles the isolated login item")
        click(panel, x: width - edge)
        try check(popover.isShown && toast.isPinnedWindow(panel), "Gear opens settings and pins the selector")
        pressShortcut()
        try check(model.mode == .on && popover.isShown, "Shortcut cycles while settings are open")
        settle(3.1)
        try check(panel.isVisible && popover.isShown, "Pinned selector survives its usual timeout")

        // Deliver the outside click to another window owned by this process.
        let outside = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 20, height: 20),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        outside.isOpaque = false
        outside.backgroundColor = .clear
        outside.orderFrontRegardless()
        defer { outside.orderOut(nil) }
        click(outside, x: 10)
        try check(!popover.isShown && !toast.isVisible, "Outside click dismisses settings and selector")
        pressShortcut()
        try check(model.mode == .on && toast.isVisible, "Reopening preserves the last selection")
        click(outside, x: 10)
        try check(!toast.isVisible, "Outside click dismisses the selector alone")

        showMenu()
        settle()
        try clickSettingsSwitch(login: true)
        try check(!model.launchesAtLogin && popover.isShown, "Login switch turns off the isolated login item")
        try clickSettingsSwitch(login: true)
        try check(model.launchesAtLogin && popover.isShown, "Login switch turns on the isolated login item")
        try clickSettingsSwitch(login: false)
        try check(model.menuBarHidden && !statusItem.isVisible, "Menu bar icon can be hidden")
        try check(!popover.isShown, "Hiding the icon closes settings anchored to that icon")
        showMenu()
        settle()
        try check(!popover.isShown, "Hidden status item cannot open an unanchored popover")
        pressShortcut()
        let hiddenPanel = try selectorWindow()
        click(hiddenPanel, x: hiddenPanel.frame.width - hiddenPanel.frame.height / 2)
        try check(popover.isShown && toast.isPinnedWindow(hiddenPanel), "Gear opens settings with the icon hidden")
        try clickSettingsSwitch(login: false)
        try check(!model.menuBarHidden && statusItem.isVisible, "Settings can restore the menu bar icon")
        try check(popover.isShown && toast.isPinnedWindow(hiddenPanel), "Restoring the icon keeps gear settings open")
        popover.close()
        settle()
        showMenu()
        settle()
        try check(popover.isShown, "Restored menu bar icon can open settings")
        settingsIdleTimer?.fire()
        settle()
        try check(!popover.isShown, "Settings dismiss when the idle timer fires")

        pressShortcut()
        settle(2.2)
        pressShortcut()
        settle(1)
        try check(toast.isVisible && model.mode == .auto, "Repeated shortcut resets the selector timer")
        settle(2.3)
        try check(!toast.isVisible, "Selector dismisses after inactivity")
    }
}

guard !NSScreen.screens.isEmpty else {
    print("UI checks require a logged-in macOS desktop session.")
    exit(1)
}
testShortcut.save()
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.finishLaunching()
do {
    try delegate.verifyInteractions()
    print("All Work Mode UI checks passed.")
} catch let failure as CheckFailure {
    print("FAIL: \(failure.reason)")
    exit(1)
}
