import Foundation
import ServiceManagement

// These stand-ins are linked only by scripts/test-ui.sh. The real AppModel
// exercises its bindings without writing preferences, login items or hooks.
final class UserDefaults {
    static let standard = UserDefaults()
    private var values: [String: Any] = [:]

    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func data(forKey key: String) -> Data? { values[key] as? Data }
    func string(forKey key: String) -> String? { values[key] as? String }
    func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}

final class SMAppService {
    static let mainApp = SMAppService()
    private(set) var status: ServiceManagement.SMAppService.Status = .notRegistered
    func register() throws { status = .enabled }
    func unregister() throws { status = .notRegistered }
    static func openSystemSettingsLoginItems() {
        preconditionFailure("UI tests must not open System Settings")
    }
}

struct FocusKeyRemapper {
    let isActive = false
    func activate() throws { preconditionFailure("UI tests must not remap the keyboard") }
    func restore() {}
}

final class PowerManager {
    private(set) var isEnabled = false
    func enable() throws { isEnabled = true }
    func disable() { isEnabled = false }
}

struct AgentIntegrations {
    func install() -> [String] { [] }
}

enum DeepSeekActivitySource {
    static func installIfNeeded() -> String? { nil }
}

final class AgentActivityMonitor {
    func start(_ onChange: @escaping (AgentSnapshot) -> Void) {
        var snapshot = AgentSnapshot()
        for kind in AgentKind.allCases { snapshot.record(.idle, for: kind) }
        onChange(snapshot)
    }

    func stop() {}
}
