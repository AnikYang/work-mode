import Darwin
import Foundation

/// Compatibility for Claude Code builds that publish a live status in their
/// per-PID session registry. Older entries without a status are inconclusive.
struct ClaudeSessionRegistry {
    let configDirectory: URL
    private let processStart: (pid_t) -> TimeInterval?
    private let nativeProcesses: () -> Set<pid_t>?

    init(configDirectory: URL = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
    } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude"),
         processStart: @escaping (pid_t) -> TimeInterval? = ClaudeSessionRegistry.processStart,
         nativeProcesses: @escaping () -> Set<pid_t>? = ClaudeSessionRegistry.nativeProcesses) {
        self.configDirectory = configDirectory
        self.processStart = processStart
        self.nativeProcesses = nativeProcesses
    }

    private struct Entry: Decodable {
        let pid: Int32
        let startedAt: Double       // Claude records Unix milliseconds.
        let status: String?
        let parkedJobId: String?
    }

    /// nil means the caller should query the official CLI. Only return idle as
    /// a fallback for live, fully understood sessions without background jobs.
    func sample(allowIdle: Bool = false) -> AgentActivity? {
        let fm = FileManager.default
        let sessions = configDirectory.appendingPathComponent("sessions")
        let files: [URL]
        do {
            files = try fm.contentsOfDirectory(at: sessions, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        } catch {
            guard (error as NSError).code == NSFileReadNoSuchFileError else { return .unavailable }
            files = []
        }
        var knownIdlePIDs = Set<pid_t>()
        var incomplete = false
        for file in files where file.pathExtension == "json" {
            guard let pid = Int32(file.deletingPathExtension().lastPathComponent), pid > 0 else { continue }
            guard let born = processStart(pid) else {
                if kill(pid, 0) == 0 || errno == EPERM { incomplete = true }
                continue
            }
            guard let properties = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  properties.isRegularFile == true, let size = properties.fileSize, size <= 1_048_576,
                  let data = try? Data(contentsOf: file),
                  let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.pid == pid else {
                incomplete = true
                continue
            }
            // A crashed process can leave its record behind and macOS can reuse the PID.
            guard born <= entry.startedAt / 1000 + 0.001 else { continue }
            // A parked interactive session can retain its former "busy" status.
            guard entry.parkedJobId == nil else { incomplete = true; continue }
            switch entry.status {
            case "busy": return .active
            case "idle", "waiting": knownIdlePIDs.insert(pid)
            default: incomplete = true
            }
        }
        guard allowIdle else { return nil }
        if incomplete { return .unavailable }
        // A live native process without a usable record may be starting or running an
        // older release. npm sessions use their verified per-PID record above; a
        // generic Node process (also used by many unrelated apps) proves nothing.
        guard let running = nativeProcesses(), running.isSubset(of: knownIdlePIDs) else { return .unavailable }
        let jobs = configDirectory.appendingPathComponent("jobs")
        do {
            let entries = try fm.contentsOfDirectory(atPath: jobs.path)
            return entries.isEmpty ? .idle : nil
        } catch {
            return (error as NSError).code == NSFileReadNoSuchFileError ? .idle : .unavailable
        }
    }

    static func nativeProcesses() -> Set<pid_t>? {
        LocalAgentProcesses.matching { name, pid in
            if name == "claude" || name == "claude-code" { return true }
            // Anthropic's native installer symlinks bin/claude to a version-numbered binary.
            guard name.first?.isNumber == true else { return false }
            var path = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(pid, &path, UInt32(path.count)) > 0 else { return false }
            return String(cString: path).contains("/claude/versions/")
        }
    }

    static func processStart(_ pid: pid_t) -> TimeInterval? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_uid == getuid(), info.pbi_status != SZOMB else { return nil }
        return Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
    }
}
