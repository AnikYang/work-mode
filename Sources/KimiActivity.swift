import CoreServices
import Darwin
import Foundation

/// Kimi Code's interactive turns are handled by AgentEvents. A foreground
/// turn can finish before its shell tasks, so check those independently.
final class KimiActivitySource {
    private let codeHome: URL
    private let legacyHome: URL
    private let background: AgentEvents
    private var historyChanges: FSEventStreamRef?
    private var idleRevision: FSEventStreamEventId?
    private var rescanAt: TimeInterval = 0

    private static let taskDirectory = AgentEvents().directory.appendingPathComponent("Kimi Tasks")

    init(codeHome: URL = KimiActivitySource.home("KIMI_CODE_HOME", fallback: ".kimi-code"),
         legacyHome: URL = KimiActivitySource.home("KIMI_SHARE_DIR", fallback: ".kimi"),
         taskDirectory: URL = KimiActivitySource.taskDirectory) {
        self.codeHome = codeHome
        self.legacyHome = legacyHome
        self.background = AgentEvents(directory: taskDirectory)
    }

    deinit {
        if let historyChanges {
            FSEventStreamStop(historyChanges)
            FSEventStreamInvalidate(historyChanges)
            FSEventStreamRelease(historyChanges)
        }
    }

    private static func home(_ key: String, fallback: String) -> URL {
        if let path = ProcessInfo.processInfo.environment[key], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(fallback)
    }

    // TaskStarted does not always have a corresponding completion hook.
    // Attribute it to the specific process writing that task's output, so a
    // long-lived Kimi session cannot keep an already finished task alive.
    static func recordBackgroundTask(payload: [String: Any], ownerPID: pid_t,
                                     taskDirectory: URL = taskDirectory) {
        guard payload["kind"] as? String == "process",
              let task = payload["task_id"] as? String, !task.isEmpty, !task.contains("/"),
              let session = payload["session_id"] as? String, !session.isEmpty,
              let owner = shellTask(parent: ownerPID, matching: { path in
                  path.hasSuffix("/tasks/" + task + "/output.log")
              }) else { return }
        let events = AgentEvents(directory: taskDirectory)
        try? events.record(.kimi, action: .start,
                           payload: ["session_id": session, "agent_id": task], owner: owner)
    }

    private static func shellTask(parent: pid_t, matching: (String) -> Bool) -> AgentEvents.Owner? {
        guard parent > 1 else { return nil }
        var children = [pid_t](repeating: 0, count: 256)
        let bytes = Int32(children.count * MemoryLayout<pid_t>.stride)
        let count = proc_listchildpids(parent, &children, bytes)
        guard count > 0 else { return nil }
        for pid in children.prefix(Int(count)) where pid != getpid() {
            guard let info = AgentEvents.Owner.process(pid), info.pbi_ppid == parent else { continue }
            // The local Kimi shell backend redirects both streams to this
            // file. Inspect only the descriptor path, never its contents.
            for fd in [STDOUT_FILENO, STDERR_FILENO] {
                var file = vnode_fdinfowithpath()
                let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
                guard proc_pidfdinfo(pid, fd, PROC_PIDFDVNODEPATHINFO, &file, size) == size else { continue }
                let path = withUnsafeBytes(of: file.pvip.vip_path) {
                    String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                }
                if matching(path) {
                    return AgentEvents.Owner(pid: pid, birth: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec)
                }
            }
        }
        return nil
    }

    private struct SessionOwner: Decodable {
        let pid: pid_t
        let startedAt: Double
    }

    private struct Task: Decodable {
        let status: String
        let kind: String?
        let pid: pid_t?
        let worker_pid: pid_t?
        let child_pid: pid_t?
        let exitCode: Int?
        let endedAt: Double?
        let finished_at: Double?
    }

    func sample() -> AgentActivity {
        let events = background.sample(.kimi)
        if events == .active { return .active }
        var result = events
        do {
            // A lock proves ownership only. It is common to leave an idle
            // interactive shell open for hours.
            let locks = codeHome.appendingPathComponent("locks/sessions")
            var owners = Set<pid_t>()
            for lock in try contents(locks) where lock.pathExtension == "lock" {
                guard let owner = try? decode(SessionOwner.self, from: lock),
                      let start = ClaudeSessionRegistry.processStart(owner.pid),
                      start <= owner.startedAt / 1000 + 0.001 else { continue }
                owners.insert(owner.pid)
            }
            for pid in owners {
                if Self.shellTask(parent: pid, matching: { path in
                    path.contains("/sessions/") && path.contains("/tasks/") && path.hasSuffix("/output.log")
                }) != nil { return .active }
            }


            let tasks = try taskSnapshots()
            if tasks == .active || events == .idle { result = tasks }
        } catch {
            return .unavailable
        }
        return result
    }

    private func taskSnapshots() throws -> AgentActivity {
        // Avoid re-reading years of inactive task records every two seconds.
        // Cache idle only. Live records must be rechecked even without any
        // file activity because a worker can exit without updating its state.
        let now = ProcessInfo.processInfo.systemUptime
        let revision = historyChanges.map { FSEventStreamGetLatestEventId($0) }
        if let revision, idleRevision == revision, now < rescanAt { return .idle }
        idleRevision = nil
        var result = AgentActivity.idle
        var sessionCount = 0
        let roots = [codeHome, legacyHome].map { $0.appendingPathComponent("sessions") }
        for root in roots {
            for workspace in try contents(root) {
                let sessions = try contents(workspace)
                sessionCount += sessions.count
                for session in sessions {
                    // Kimi Code versions with per-task snapshots use <id>.json.
                    // The original Python CLI uses <id>/runtime.json instead.
                    for entry in try contents(session.appendingPathComponent("tasks")) {
                        let file = entry.pathExtension == "json" ? entry : entry.appendingPathComponent("runtime.json")
                        let state = activity(at: file)
                        if state == .active { return .active }
                        if state == .unavailable || (state == .waiting && result == .idle) { result = state }
                    }
                }
            }
        }
        if result == .idle {
            if sessionCount > 64, historyChanges == nil { observeHistory(roots) }
            idleRevision = revision
            rescanAt = now + 60
        }
        return result
    }

    private func observeHistory(_ roots: [URL]) {
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        // Only the revision matters. Do not examine session content or event paths.
        guard let stream = FSEventStreamCreate(nil, { _, _, _, _, _, _ in }, nil, roots.map(\.path) as CFArray,
                                              FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags)
        else { return }
        FSEventStreamSetDispatchQueue(stream, .global(qos: .utility))
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            return
        }
        historyChanges = stream
    }

    private func activity(at url: URL) -> AgentActivity {
        do {
            let task = try decode(Task.self, from: url)
            guard task.endedAt == nil, task.finished_at == nil, task.exitCode == nil else { return .idle }
            guard ["running", "starting", "awaiting_approval"].contains(task.status) else { return .idle }
            let updated = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            // A stale file is harmless, even if macOS has recycled its PID.
            for pid in [task.pid, task.worker_pid, task.child_pid].compactMap({ $0 }) where pid > 1 {
                guard let born = ClaudeSessionRegistry.processStart(pid),
                      let updated, born <= updated.timeIntervalSince1970 + 0.001 else { continue }
                return task.status == "awaiting_approval" || task.kind == "question" ? .waiting : .active
            }
            return .idle
        } catch CocoaError.fileReadNoSuchFile {
            return .idle
        } catch {
            return .unavailable
        }
    }

    private func contents(_ url: URL) throws -> [URL] {
        do {
            return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                              options: .skipsHiddenFiles)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch let error as NSError where (error.userInfo[NSUnderlyingErrorKey] as? NSError)?.code == Int(ENOTDIR) {
            return []
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, from url: URL) throws -> T {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= 1_048_576 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }
}
