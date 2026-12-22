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

enum AgentActivity: String, Codable {
    case idle, active, waiting, unavailable
}

enum AgentKind: String, CaseIterable {
    case codex = "Codex"
    case workBuddy = "WorkBuddy"
    case antigravity = "Antigravity"
    case claude = "Claude Code"
    case qoder = "Qoder"
    case kimi = "Kimi Code"
    case deepSeek = "DeepSeek Harness"
    case cursor = "Cursor"
    case gemini = "Gemini CLI"
    case copilot = "GitHub Copilot CLI"
    case openCode = "OpenCode"
}

struct AgentSnapshot: Equatable {
    private(set) var states: [AgentKind: AgentActivity] = [:]
    private var lastActive = Set<AgentKind>()

    mutating func record(_ activity: AgentActivity, for kind: AgentKind) {
        states[kind] = activity
        switch activity {
        case .active: lastActive.insert(kind)
        case .idle, .waiting: lastActive.remove(kind)
        case .unavailable: break
        }
    }

    // Protect an in-flight job through a failed read, without treating an
    // unconfigured or idle tool as a permanently running job.
    var needsPower: Bool { states.count < AgentKind.allCases.count || !lastActive.isEmpty }

    var statusText: String {
        let active = names(with: .active)
        let unknown = names(with: .unavailable)
        let waiting = names(with: .waiting)
        var details = [String]()
        if !active.isEmpty { details.append("\(active) 运行中") }
        if !waiting.isEmpty { details.append("\(waiting) 等待操作") }
        if !unknown.isEmpty { details.append("\(unknown) 状态暂不可用") }
        if active.isEmpty && !details.isEmpty {
            details.append(needsPower ? "保持唤醒" : "允许系统休眠")
        }
        if !details.isEmpty { return details.joined(separator: "；") }
        return needsPower ? "正在检测 Agent…" : "Agent 空闲，允许系统休眠"
    }

    private func names(with state: AgentActivity) -> String {
        AgentKind.allCases.filter { states[$0] == state }.map(\.rawValue).joined(separator: "、")
    }
}
