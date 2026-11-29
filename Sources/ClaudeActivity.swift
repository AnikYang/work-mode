import Darwin
import Foundation

final class ClaudeActivitySource {
    let registry = ClaudeSessionRegistry()
    // The automatic-mode monitor calls each source on its own serial queue.
    private var confirmedIdleJobs: [URL: Date]?

    func sample() -> AgentActivity {
        let fallback = registry.sample(allowIdle: true)
        if let fallback, fallback != .unavailable {
            confirmedIdleJobs = nil
            return fallback
        }
        // A nil compatibility result here means no unaccounted live PID but
        // possible background jobs (including completed ones retained on disk).
        // Use the official CLI for their state, and recheck when any job changes.
        let revisions = fallback == nil ? jobRevisions() : nil
        if let revisions, confirmedIdleJobs == revisions { return .idle }
        confirmedIdleJobs = nil
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = [".local/bin", ".volta/bin", ".npm-global/bin", ".bun/bin"]
            .map { home.appendingPathComponent($0).path }
            + ["/opt/homebrew/bin", "/usr/local/bin"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
        let binary = folders.lazy.filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0).appendingPathComponent("claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
        guard let binary else {
            if let fallback { return fallback }
            do {
                let jobs = try FileManager.default.contentsOfDirectory(atPath: registry.configDirectory.appendingPathComponent("jobs").path)
                return jobs.isEmpty ? .idle : .unavailable
            } catch {
                return (error as NSError).code == NSFileReadNoSuchFileError ? .idle : .unavailable
            }
        }
        guard let data = Self.listSessions(binary) else { return .unavailable }
        let result = Self.activity(from: data)
        if result == .idle { confirmedIdleJobs = revisions }
        return result
    }

    private func jobRevisions() -> [URL: Date]? {
        let directory = registry.configDirectory.appendingPathComponent("jobs")
        do {
            let jobs = try FileManager.default.contentsOfDirectory(at: directory,
                            includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            var revisions: [URL: Date] = [:]
            for job in jobs where try job.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                let state = job.appendingPathComponent("state.json")
                guard let modified = try state.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                else { return nil }
                revisions[state] = modified
            }
            return revisions
        } catch { return nil }
    }

    // Schema of "claude agents --json": background sessions can be working
    // between steps even when no individual worker process is currently busy.
    static func activity(from data: Data) -> AgentActivity {
        struct Session: Decodable {
            let state: String?
            let status: String?
        }
        guard let sessions = try? JSONDecoder().decode([Session].self, from: data) else { return .unavailable }
        var result = AgentActivity.idle
        for session in sessions {
            if session.state == "working" || session.status == "busy" { return .active }
            switch (session.state, session.status) {
            case ("blocked", _), ("done", _), ("failed", _), ("stopped", _),
                 (nil, "waiting"), (nil, "idle"): break
            default: result = .unavailable
            }
        }
        return result
    }

    private static func listSessions(_ binary: URL) -> Data? {
        let process = Process()
        process.executableURL = binary
        process.arguments = ["agents", "--json"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = binary.deletingLastPathComponent().path + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        env["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        env["DISABLE_AUTOUPDATER"] = "1"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        do { try process.run() } catch { return nil }
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        // Bound both runtime and output. A stuck CLI must not tie up the
        // sampler indefinitely or block other agents from releasing power.
        var fd = pollfd(fd: pipe.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 8192)
        let deadline = ProcessInfo.processInfo.systemUptime + 4
        while ProcessInfo.processInfo.systemUptime < deadline && data.count < 2 * 1024 * 1024 {
            let ready = poll(&fd, 1, 150)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { return nil }
            let count = read(fd.fd, &bytes, bytes.count)
            if count == 0 {
                if !process.isRunning { return process.terminationStatus == 0 ? data : nil }
                Thread.sleep(forTimeInterval: 0.02)
            } else if count > 0 {
                data.append(bytes, count: count)
            } else if errno != EINTR { return nil }
        }
        return nil
    }
}
