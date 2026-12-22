import AppKit
import Combine
import ServiceManagement

final class AppModel: ObservableObject {
    private static let hiddenKey = "menuBarHidden.v1"
    @Published private(set) var menuBarHidden = UserDefaults.standard.bool(forKey: AppModel.hiddenKey)
    @Published private(set) var mode: WorkMode = .off
    @Published private(set) var isEnabled = false
    @Published private var agentSnapshot = AgentSnapshot()
    @Published private(set) var shortcut = Shortcut.load()
    @Published private(set) var accentColor = AccentColor.load()
    @Published private(set) var isRecording = false
    @Published private(set) var shortcutAvailable = false
    @Published private(set) var focusKeyCaptured = false
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?
    @Published var errorMessage: String?
    var onStatusChange: (() -> Void)?
    @Published private(set) var integrationNotice: String?
    var onShortcut: (() -> Void)?

    private let power = PowerManager()
    private let hotKey = HotKeyManager()
    private let focusKey = FocusKeyRemapper()
    private let agents = AgentActivityMonitor()
    private let discoveryQueue = DispatchQueue(label: "local.anik.WorkMode.discovery", qos: .utility)
    private var discoveryTimer: DispatchSourceTimer?
    private var discoveryGeneration = 0

    init(resumeKeepAwake: Bool = false) {
        hotKey.onPress = { [weak self] in self?.onShortcut?() }
        restoreShortcut()
        let initial = WorkMode.initial(in: .standard)
        setMode(initial == .off && resumeKeepAwake ? .on : initial)
    }

    var autoStatusText: String {
        agentSnapshot.needsPower && !isEnabled ? "未能阻止自动休眠" : agentSnapshot.statusText
    }

    var canHideMenuBar: Bool {
        shortcutAvailable && !isRecording && (shortcut != .defaultShortcut || focusKeyCaptured)
    }

    func setMenuBarHidden(_ hidden: Bool) {
        guard hidden != menuBarHidden, !hidden || canHideMenuBar else { return }
        menuBarHidden = hidden
        UserDefaults.standard.set(hidden, forKey: Self.hiddenKey)
        onStatusChange?()
    }

    func setMode(_ selection: WorkMode) {
        guard selection != mode else { return }
        let initial = AgentSnapshot()
        do {
            try updatePower(selection.shouldKeepAwake(agentActive: initial.needsPower))
        } catch {
            errorMessage = error.localizedDescription
            onStatusChange?()
            return
        }
        agents.stop()
        stopDiscovery()
        mode = selection
        selection.save(in: .standard)
        agentSnapshot = initial
        errorMessage = nil
        if selection == .auto {
            startDiscovery()
            agents.start { [weak self] snapshot in
                guard let self, self.mode == .auto else { return }
                self.agentSnapshot = snapshot
                do {
                    try self.updatePower(snapshot.needsPower)
                } catch {
                    self.errorMessage = error.localizedDescription
                }
                self.onStatusChange?()
            }
        }
        onStatusChange?()
    }

    private func startDiscovery() {
        let generation = discoveryGeneration
        let timer = DispatchSource.makeTimerSource(queue: discoveryQueue)
        timer.schedule(deadline: .now(), repeating: 60, leeway: .seconds(5))
        timer.setEventHandler { [weak self] in
            var notices = AgentIntegrations().install()
            if let message = DeepSeekActivitySource.installIfNeeded() { notices.append(message) }
            let text = notices.isEmpty ? nil : notices.joined(separator: "\n")
            DispatchQueue.main.async {
                guard let self, self.discoveryGeneration == generation, self.integrationNotice != text else { return }
                self.integrationNotice = text
            }
        }
        discoveryTimer = timer
        timer.resume()
    }

    private func stopDiscovery() {
        discoveryGeneration += 1
        discoveryTimer?.cancel()
        discoveryTimer = nil
        integrationNotice = nil
    }

    private func updatePower(_ keepAwake: Bool) throws {
        if keepAwake { try power.enable() }
        else { power.disable() }
        isEnabled = power.isEnabled
    }

    func beginRecording() {
        guard !isRecording else { cancelRecording(); return }
        errorMessage = nil
        hotKey.unregister()
        shortcutAvailable = false
        isRecording = true
        onStatusChange?()
    }

    func cancelRecording() {
        guard isRecording else { return }
        isRecording = false
        errorMessage = nil
        restoreShortcut()
        onStatusChange?()
    }

    func record(_ event: NSEvent) {
        guard isRecording, !event.isARepeat else { return }
        if event.keyCode == 53 { cancelRecording(); return }
        let candidate = Shortcut(event: event)
        guard candidate.isValid else {
            errorMessage = "请使用 F1–F20，或带 ⌘、⌥、⌃ 的组合键。按 Esc 取消。"
            return
        }
        setShortcut(candidate)
    }

    func resetShortcut() { setShortcut(.defaultShortcut) }

    var launchesAtLogin: Bool {
        loginStatus == .enabled || loginStatus == .requiresApproval
    }

    func refreshLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        loginError = nil
        refreshLoginStatus()
        guard enabled != launchesAtLogin else { return }
        defer { refreshLoginStatus() }
        do {
            if enabled { try service.register() }
            else { try service.unregister() }
        } catch {
            loginError = error.localizedDescription
        }
    }

    func setAccentColor(_ color: AccentColor) {
        accentColor = color
        color.save()
        onStatusChange?()
    }

    private func setShortcut(_ candidate: Shortcut) {
        isRecording = false
        do {
            try hotKey.register(candidate)
            shortcut = candidate
            shortcut.save()
            shortcutAvailable = true
            errorMessage = nil
            updateFocusKey()
        } catch {
            errorMessage = error.localizedDescription
            restoreShortcut()
        }
        onStatusChange?()
    }

    private func restoreShortcut() {
        do {
            try hotKey.register(shortcut)
            shortcutAvailable = true
            updateFocusKey()
        } catch {
            shortcutAvailable = false
            errorMessage = error.localizedDescription
            focusKey.restore()
            focusKeyCaptured = false
            // Never leave the app unreachable after a hotkey conflict.
            setMenuBarHidden(false)
        }
    }

    private func updateFocusKey() {
        do {
            if shortcut == .defaultShortcut { try focusKey.activate() }
            else { focusKey.restore() }
            focusKeyCaptured = focusKey.isActive
        } catch {
            focusKeyCaptured = false
            errorMessage = error.localizedDescription
            setMenuBarHidden(false)
        }
    }

    func refreshKeyboard() {
        guard !isRecording, shortcutAvailable else { return }
        updateFocusKey()
        onStatusChange?()
    }

    func shutdown() {
        stopDiscovery()
        agents.stop()
        hotKey.unregister()
        focusKey.restore()
        power.disable()
    }
}
