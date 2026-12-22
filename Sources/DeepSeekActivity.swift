import AppKit
import Darwin

/// The DSH host plugin publishes a small atomic snapshot per process/context.
/// No profile, command or session log needs to be opened on the polling path.
final class DeepSeekActivitySource {
    private struct Snapshot: Decodable {
        let pid: Int32
        let created: TimeInterval  // Unix milliseconds when this host context started.
        let activity: AgentActivity
    }

    private let directory: URL
    private let processStart: (pid_t) -> TimeInterval?
    private var activeHosts = [URL: TimeInterval]()

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Work Mode/DeepSeek"),
         processStart: @escaping (pid_t) -> TimeInterval? = ClaudeSessionRegistry.processStart) {
        self.directory = directory
        self.processStart = processStart
    }

    func sample() -> AgentActivity {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        var confirmed = false
        var waiting = false
        // A lost status file is not a completion event. Retain the last
        // confirmed running host until its PID exits or reports a new state.
        for file in Set(files).union(activeHosts.keys) {
            guard let pid = Self.pid(of: file) else { continue }
            guard let started = processStart(pid) else {
                if kill(pid, 0) != 0 && errno == ESRCH {
                    activeHosts[file] = nil
                    // unlink never deletes a directory, even if the entry changes.
                    _ = unlink(file.path)
                }
                continue
            }
            if activeHosts[file] != started { activeHosts[file] = nil }
            guard let properties = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  properties.isRegularFile == true, let size = properties.fileSize, size <= 1024,
                  let data = try? Data(contentsOf: file),
                  let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data), snapshot.pid == pid
            else { continue }
            // macOS may already have reused the PID of an uncleanly exited host.
            guard started <= snapshot.created / 1000 + 0.001 else { continue }
            switch snapshot.activity {
            case .active:
                activeHosts[file] = started
                confirmed = true
            case .waiting, .idle:
                activeHosts[file] = nil
                if snapshot.activity == .waiting { waiting = true }
            case .unavailable: break
            }
        }
        if confirmed { return .active }
        if !activeHosts.isEmpty { return .unavailable }
        return waiting ? .waiting : .idle
    }

    private static func pid(of file: URL) -> pid_t? {
        let name = file.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 1)
        guard file.pathExtension == "json", name.count == 2,
              let pid = Int32(name[0]), pid > 0, UUID(uuidString: String(name[1])) != nil else { return nil }
        return pid
    }

    static func installIfNeeded() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let environment = ProcessInfo.processInfo.environment
        let dsh = environment["DSH_HOME"].flatMap { value -> URL? in
            let path = (value as NSString).expandingTildeInPath
            return path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil
        } ?? home.appendingPathComponent(".dsh")
        let profiles = dsh.appendingPathComponent("profiles")
        guard FileManager.default.fileExists(atPath: profiles.path) else { return nil }

        let desktopIDs = ["com.deepseek.dsh", "com.deepseek.harness"]
        let desktop = desktopIDs.lazy.compactMap {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }.first?.appendingPathComponent("Contents/Resources/runtime/cli/bin/dsh")
        let running = desktopIDs.contains { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated }
        }
        let nodeVersions = home.appendingPathComponent(".nvm/versions/node")
        let versions = (try? FileManager.default.contentsOfDirectory(at: nodeVersions,
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let dirs = [".local/bin", "Library/pnpm", ".npm-global/bin", ".bun/bin", ".volta/bin"]
            .map { home.appendingPathComponent($0).path } + ["/opt/homebrew/bin", "/usr/local/bin"]
            + (environment["PATH"] ?? "/usr/bin:/bin").split(separator: ":").map(String.init)
            + versions.map { $0.appendingPathComponent("bin").path }
        let cli = dirs.lazy.filter { $0.hasPrefix("/") }.map {
            URL(fileURLWithPath: $0).appendingPathComponent("dsh")
        }.first(where: DeepSeekInstaller.isHarnessCLI)
        return DeepSeekInstaller(profiles: profiles,
                                 plugin: Bundle.main.resourceURL?.appendingPathComponent("DeepSeekPlugin"),
                                 cli: cli, desktop: desktop, desktopRunning: running,
                                 searchPath: dirs.joined(separator: ":")).install()
    }
}

/// Use the application's own plugin command so profile locking, compatibility
/// checks and the user's existing bundle order remain under Harness control.
struct DeepSeekInstaller {
    private static let pluginName = "@work-mode/dsh-activity"
    private static let lock = NSLock()
    private static var retries = [URL: Date]()
    private static var installing: Process?

    let profiles: URL
    let plugin: URL?
    let cli: URL?
    let desktop: URL?
    let desktopRunning: Bool
    let searchPath: String

    private static func manifest(in directory: URL) -> [String: Any]? {
        let url = directory.appendingPathComponent("package.json")
        guard let data = try? Data(contentsOf: url), let object = try? JSONSerialization.jsonObject(with: data)
        else { return nil }
        return object as? [String: Any]
    }

    // Other, unrelated utilities also ship a command named "dsh".
    static func isHarnessCLI(_ binary: URL) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: binary.path) else { return false }
        let root = binary.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        if manifest(in: root)?["name"] as? String == "@deepseek-ai/dsh" { return true }
        let dir = binary.deletingLastPathComponent()
        let modules = dir.appendingPathComponent("node_modules/@deepseek-ai/dsh")
        if manifest(in: modules)?["name"] as? String == "@deepseek-ai/dsh" { return true }
        // pnpm global bins are shell shims, not symlinks to the package.
        guard let file = try? FileHandle(forReadingFrom: binary) else { return false }
        defer { try? file.close() }
        guard let prefix = try? file.read(upToCount: 8192), prefix.starts(with: "#!".utf8) else { return false }
        return String(decoding: prefix, as: UTF8.self).contains("@deepseek-ai/dsh/lib/bin.js")
    }

    func install() -> String? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: profiles, includingPropertiesForKeys: nil,
                                                        options: [.skipsHiddenFiles]) else { return nil }
        guard Self.lock.try() else { return nil }
        defer { Self.lock.unlock() }
        if Self.installing?.isRunning == true { return "DeepSeek Harness 正在接入" }
        Self.installing = nil
        var note: String?
        for entry in entries {
            let name = entry.lastPathComponent
            guard !name.hasPrefix("-"), name != "node_modules", !name.contains("\\"),
                  (try? entry.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                  let manifest = Self.manifest(in: entry),
                  let dsh = manifest["dsh"] as? [String: Any], let profile = dsh["profile"] as? [String: Any],
                  let bundles = profile["bundles"] as? [String],
                  bundles.contains(where: { $0.hasPrefix("@deepseek-ai/dsh-") && $0 != "@deepseek-ai/dsh-cua-mcp" })
            else { continue }
            if bundles.contains(Self.pluginName) { continue }
            if (manifest["dependencies"] as? [String: Any])?[Self.pluginName] != nil {
                note = "DeepSeek Harness 的 Work Mode 插件未启用"
                continue
            }
            if name == "desktop" && desktopRunning {
                note = "DeepSeek Harness 完全退出后会自动接入"
                continue
            }
            guard let command = name == "desktop" ? desktop : (cli ?? desktop),
                  fm.isExecutableFile(atPath: command.path) else {
                note = "未找到 DeepSeek Harness 的插件管理命令"
                continue
            }
            guard let plugin, Self.manifest(in: plugin)?["name"] as? String == Self.pluginName else {
                return "未找到 Work Mode 的 DeepSeek Harness 插件"
            }
            if let retry = Self.retries[entry], retry > Date() {
                note = "DeepSeek Harness 接入未完成，将自动重试"
                continue
            }
            Self.retries[entry] = Date().addingTimeInterval(300)
            if !addPlugin(plugin, using: command, profile: name) {
                return "DeepSeek Harness 接入未完成，将自动重试"
            }
            Self.retries[entry] = nil
            note = "DeepSeek Harness 下次启动时加载 Work Mode"
        }
        return note
    }

    private func addPlugin(_ plugin: URL, using command: URL, profile: String) -> Bool {
        let process = Process()
        process.executableURL = command
        process.arguments = ["plugin", "--profile", profile, "add", "file:" + plugin.path, "--ignore-scripts", "--offline"]
        process.currentDirectoryURL = profiles.deletingLastPathComponent()
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = command.deletingLastPathComponent().path + ":" + searchPath
        environment["DSH_HOME"] = profiles.deletingLastPathComponent().path
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return false }
        Self.installing = process
        // Do not interrupt a profile write in progress or stall the sampling queue.
        guard done.wait(timeout: .now() + 20) == .success else { return false }
        return process.terminationStatus == 0
    }
}
