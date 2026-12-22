import CryptoKit
import Darwin
import Foundation

/// A short-lived helper receives the tool's JSON on stdin. Only opaque IDs,
/// process identity and activity flags cross the boundary into Work Mode.
struct AgentEvents {
    enum Action: String {
        case start, wait, resume, stop, end, childStart, childStop, background
    }

    struct Owner: Codable, Equatable {
        let pid: pid_t
        let birth: UInt64

        private static func lookup(_ pid: pid_t) -> proc_bsdinfo? {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
            return info
        }

        static func process(_ pid: pid_t) -> proc_bsdinfo? {
            guard let info = lookup(pid), info.pbi_uid == getuid(), info.pbi_status != SZOMB else { return nil }
            return info
        }

        static func host() -> Owner? {
            var pid = getppid()
            // Some hook runners keep a shell alive until the command exits.
            for _ in 0..<6 {
                guard let info = process(pid) else { return nil }
                let name = withUnsafeBytes(of: info.pbi_comm) {
                    String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                }
                if !["bash", "dash", "zsh", "sh", "fish", "env"].contains(name) {
                    return Owner(pid: pid, birth: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
                }
                pid = pid_t(info.pbi_ppid)
            }
            return nil
        }

        var alive: Bool {
            guard pid > 1 else { return false }
            guard let info = Self.lookup(pid) else {
                return kill(pid, 0) == 0 || errno == EPERM
            }
            return info.pbi_status != SZOMB && info.pbi_uid == getuid()
                && birth == info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
        }
    }

    struct Entry: Codable, Equatable {
        let session: String
        let actor: String
        let owner: Owner
        var waiting: Bool
    }

    let directory: URL
    private let recent = RecentOwners()

    // An interrupted read must not end an active turn. Keep the process
    // identities so a subsequent host exit can still release the assertion.
    private final class RecentOwners {
        private let lock = NSLock()
        private var owners = [AgentKind: [Owner]]()

        func read(_ kind: AgentKind, jobs: [Entry]?) -> AgentActivity? {
            lock.lock()
            defer { lock.unlock() }
            if let jobs {
                owners[kind] = jobs.filter { !$0.waiting }.map(\.owner)
                return nil
            }
            guard let known = owners[kind], !known.isEmpty else { return nil }
            return known.contains(where: \.alive) ? .unavailable : .idle
        }
    }

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Work Mode/Events")) {
        self.directory = directory
    }

    static func digest(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func file(_ kind: AgentKind) -> URL {
        directory.appendingPathComponent(kind.rawValue + ".json")
    }

    private func readFile(_ kind: AgentKind) throws -> [Entry]? {
        do {
            let data = try Data(contentsOf: file(kind))
            return try JSONDecoder().decode([Entry].self, from: data).filter { $0.owner.alive }
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func entries(for kind: AgentKind) throws -> [Entry] {
        try readFile(kind) ?? []
    }

    func record(_ kind: AgentKind, action: Action, payload: [String: Any], owner: Owner) throws {
        func field(_ keys: String...) -> String? {
            for key in keys {
                if let value = payload[key] as? String, !value.isEmpty { return value }
            }
            return nil
        }
        guard let sessionID = field("session_id", "sessionId", "sessionID", "conversation_id") else { return }
        let session = Self.digest(sessionID)
        let child = action == .childStart || action == .childStop
        var agent = field("subagent_id", "agent_id", "agentId")
        if kind == .cursor && !child { agent = nil }
        if child && agent == nil { agent = field("agent_name", "agentName") }
        guard !child || agent != nil else { return }
        let actor = Self.digest(agent ?? "main")
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        // Writers for concurrent agents can arrive in separate processes.
        // A stable lock inode protects the entire read/modify/atomic-rename.
        let lock = open(directory.appendingPathComponent("events.lock").path,
                        O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileWriteUnknown) }
        var entries = try entries(for: kind)
        let original = entries
        let sameActor: (Entry) -> Bool = { $0.session == session && $0.actor == actor }
        switch action {
        case .background: return
        case .start, .childStart:
            entries.removeAll(where: sameActor)
            entries.append(Entry(session: session, actor: actor, owner: owner, waiting: false))
        case .wait, .resume:
            if let index = entries.firstIndex(where: sameActor) {
                entries[index].waiting = action == .wait
            } else if action == .wait {
                entries.append(Entry(session: session, actor: actor, owner: owner, waiting: true))
            }
        case .stop, .childStop:
            entries.removeAll(where: sameActor)
        case .end:
            entries.removeAll { $0.session == session }
        }
        guard entries != original else { return }
        try JSONEncoder().encode(entries).write(to: file(kind), options: .atomic)
    }

    func sample(_ kind: AgentKind, local: (Set<String>) -> AgentActivity = { _ in .idle }) -> AgentActivity {
        let jobs: [Entry]?
        let readFailed: Bool
        do {
            jobs = try readFile(kind)
            readFailed = false
        } catch {
            jobs = nil
            readFailed = true
        }
        let fallback = recent.read(kind, jobs: jobs)
        if jobs?.contains(where: { !$0.waiting }) == true { return .active }
        let waiting = Set((jobs ?? []).map(\.session))
        let other = local(waiting)
        if other == .active { return .active }
        if other == .unavailable || fallback == .unavailable || (readFailed && fallback == nil) { return .unavailable }
        return waiting.isEmpty ? other : .waiting
    }
}
