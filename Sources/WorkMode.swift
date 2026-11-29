import Foundation

enum WorkMode: String, CaseIterable {
    case off, on, auto

    var next: WorkMode {
        switch self {
        case .off: return .on
        case .on: return .auto
        case .auto: return .off
        }
    }

    func shouldKeepAwake(agentActive: Bool) -> Bool {
        self == .on || (self == .auto && agentActive)
    }

    static func initial(in defaults: UserDefaults) -> WorkMode {
        defaults.string(forKey: "workMode.v1") == WorkMode.auto.rawValue ? .auto : .off
    }

    func save(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: "workMode.v1")
    }
}

enum AgentActivity: Equatable {
    case idle, active, unavailable
}

enum AgentKind: String, CaseIterable {
    case codex = "Codex"
    case workBuddy = "WorkBuddy"
    case antigravity = "Antigravity"
    case claude = "Claude Code"
}

struct AgentSnapshot: Equatable {
    var states: [AgentKind: AgentActivity] = [:]

    // Keep an active job safe while probes start or while a running agent's
    // state is temporarily unreadable. Release only after all sources are idle.
    var needsPower: Bool { !AgentKind.allCases.allSatisfy { states[$0] == .idle } }

    var statusText: String {
        let active = names(with: .active)
        let unknown = names(with: .unavailable)
        var details = [String]()
        if !active.isEmpty { details.append("\(active) 运行中") }
        if !unknown.isEmpty { details.append("\(unknown) 状态未知，暂时保持唤醒") }
        if !details.isEmpty { return details.joined(separator: "；") }
        return needsPower ? "正在检测 Agent…" : "Agent 空闲，允许系统休眠"
    }

    private func names(with state: AgentActivity) -> String {
        AgentKind.allCases.filter { states[$0] == state }.map(\.rawValue).joined(separator: "、")
    }
}
