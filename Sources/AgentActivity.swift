import Darwin
import Foundation
import SQLite3

/// Executable names from the current user's process table. Never inspect argv or environment.
enum LocalAgentProcesses {
    static func matching(_ matches: (String, pid_t) -> Bool) -> Set<pid_t>? {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0 else { return nil }
        var processes = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 32)
        size = processes.count * MemoryLayout<kinfo_proc>.stride
        guard processes.withUnsafeMutableBytes({ sysctl(&mib, UInt32(mib.count), $0.baseAddress, &size, nil, 0) }) == 0
        else { return nil }
        var pids = Set<pid_t>()
        for process in processes.prefix(size / MemoryLayout<kinfo_proc>.stride) where process.kp_proc.p_stat != SZOMB {
            let name = withUnsafeBytes(of: process.kp_proc.p_comm) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            if matches(name, process.kp_proc.p_pid) { pids.insert(process.kp_proc.p_pid) }
        }
        return pids
    }
}

/// Read only Codex's turn status and writer-lock metadata. A session's last
/// turn can remain inProgress on disk after its writer crashes.
struct CodexActivitySource {
    let codexHome: URL
    private let runtimeIsRunning: () -> Bool?

    init(codexHome: URL = ProcessInfo.processInfo.environment["CODEX_HOME"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex"),
         runtimeIsRunning: @escaping () -> Bool? = CodexActivitySource.runtimeIsRunning) {
        self.codexHome = codexHome
        self.runtimeIsRunning = runtimeIsRunning
    }

    func sample() -> AgentActivity {
        let directory = codexHome.appendingPathComponent("thread-writer-locks")
        let locks: [URL]
        do {
            locks = try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        } catch {
            let missing = (error as NSError).code == NSFileReadNoSuchFileError
            return missing && runtimeIsRunning() == false ? .idle : .unavailable
        }

        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        let history = codexHome.appendingPathComponent("thread_history_1.sqlite")
        guard sqlite3_open_v2(history.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else { return .unavailable }
        sqlite3_busy_timeout(db, 100)

        let sql = """
            SELECT status, started_at FROM thread_turns WHERE thread_id = ?
            ORDER BY rollout_ordinal DESC LIMIT 1
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return .unavailable }

        var result = AgentActivity.idle
        for lock in locks where lock.pathExtension == "lock" {
            let id = lock.deletingPathExtension().lastPathComponent
            guard UUID(uuidString: id) != nil else { continue }
            switch threadActivity(lock: lock, id: id, query: query) {
            case .active: return .active
            case .unavailable: result = .unavailable
            case .idle, .waiting: continue
            }
        }
        return result
    }

    // This is only needed when the Codex data directory has not been created.
    // Read names for the current user's processes, never their arguments.
    static func runtimeIsRunning() -> Bool? {
        LocalAgentProcesses.matching { name, _ in name == "codex" }.map { !$0.isEmpty }
    }

    private func threadActivity(lock: URL, id: String, query: OpaquePointer?) -> AgentActivity {
        let fd = open(lock.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        // A writer may have exited between enumerating and opening its file.
        guard fd >= 0 else { return errno == ENOENT ? .idle : .unavailable }
        defer { close(fd) }

        var lockInfo = flock()
        lockInfo.l_type = Int16(F_RDLCK)
        lockInfo.l_whence = Int16(SEEK_SET)
        guard fcntl(fd, F_GETLK, &lockInfo) == 0 else { return .unavailable }
        guard lockInfo.l_type == F_WRLCK else { return .idle }
        var fileInfo = stat()
        guard fstat(fd, &fileInfo) == 0 else { return .unavailable }

        // Keep the bound string alive through the step and reset.
        return id.withCString { value in
            guard sqlite3_bind_text(query, 1, value, -1, nil) == SQLITE_OK else { return .unavailable }
            defer {
                sqlite3_reset(query)
                sqlite3_clear_bindings(query)
            }
            switch sqlite3_step(query) {
            case SQLITE_DONE: return .idle
            case SQLITE_ROW:
                guard let status = sqlite3_column_text(query, 0) else { return .unavailable }
                switch String(cString: status) {
                case "completed", "interrupted", "failed": return .idle
                case "inProgress":
                    guard sqlite3_column_type(query, 1) == SQLITE_INTEGER else { return .unavailable }
                    // A newly opened writer can resume a thread with an old
                    // unfinished turn. Timestamps from Codex have second precision.
                    let start = sqlite3_column_int64(query, 1)
                    return start >= Int64(fileInfo.st_birthtimespec.tv_sec) - 2 ? .active : .idle
                default: return .unavailable
                }
            default: return .unavailable
            }
        }
    }
}
