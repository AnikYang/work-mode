import Foundation

/// Configure only tools that have created a user profile. No project files
/// are changed. Installation is independent of the latency-sensitive probes.
struct AgentIntegrations {
    typealias Rules = [String: AgentEvents.Action]
    let home: URL
    let helper: URL
    let openCodeTemplate: URL?
    let environment: [String: String]
    private let fm = FileManager.default

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         helper: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/WorkModeEvent"),
         openCodeTemplate: URL? = Bundle.main.url(forResource: "OpenCode", withExtension: "js"),
         environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.home = home
        self.helper = helper
        self.openCodeTemplate = openCodeTemplate
        self.environment = environment
    }

    func install() -> [String] {
        guard fm.isExecutableFile(atPath: helper.path) else { return ["未找到任务检测组件"] }
        var issues = [String]()
        func configure(_ name: String, _ body: () throws -> Void) {
            do { try body() }
            catch { issues.append(name + " 自动接入受限，请检查配置和写入权限") }
        }
        for folder in [".qoder-cn", ".qoder"] {
            let dir = home.appendingPathComponent(folder)
            guard isDirectory(dir) else { continue }
            configure(folder == ".qoder-cn" ? "Qoder CN" : "Qoder") {
                var rules: Rules = [
                    "UserPromptSubmit": .start, "Stop": .stop, "StopFailure": .stop,
                    "SessionEnd": .end, "SubagentStart": .childStart, "SubagentStop": .childStop,
                    "PermissionRequest": .wait, "PermissionDenied": .resume, "PostToolUse": .resume,
                    "PostToolUseFailure": .resume, "Elicitation": .wait, "ElicitationResult": .resume
                ]
                if isCLIInstalled(["qodercli", "qodercncli", "qodercli-cn"]) { rules["QueryEnd"] = .stop }
                try mergeJSON(dir.appendingPathComponent("settings.json"), kind: .qoder, rules: rules)
            }
        }
        let modern = configFolder("KIMI_CODE_HOME", fallback: ".kimi-code")
        let legacy = configFolder("KIMI_SHARE_DIR", fallback: ".kimi")
        for folder in Set([modern, legacy]) {
            let file = folder.appendingPathComponent("config.toml")
            guard fm.fileExists(atPath: file.path) || (folder == modern && isDirectory(folder)) else { continue }
            configure("Kimi Code") { try installKimi(file, modern: folder == modern) }
        }
        if isDirectory(home.appendingPathComponent(".cursor")) {
            configure("Cursor") {
                try mergeJSON(home.appendingPathComponent(".cursor/hooks.json"), kind: .cursor, rules: [
                    "beforeSubmitPrompt": .start, "stop": .stop, "sessionEnd": .end,
                    "subagentStart": .childStart, "subagentStop": .childStop
                ])
            }
        }
        let gemini = home.appendingPathComponent(".gemini")
        if isDirectory(gemini), isCLIInstalled(["gemini"]) || fm.fileExists(atPath: gemini.appendingPathComponent("settings.json").path) {
            configure("Gemini CLI") {
                try mergeJSON(gemini.appendingPathComponent("settings.json"), kind: .gemini,
                              rules: ["BeforeAgent": .start, "AfterAgent": .stop, "SessionEnd": .end])
            }
        }
        let copilot = configFolder("COPILOT_HOME", fallback: ".copilot")
        if isDirectory(copilot) {
            configure("GitHub Copilot CLI") {
                try mergeJSON(copilot.appendingPathComponent("hooks/work-mode.json"), kind: .copilot, rules: [
                    "userPromptSubmitted": .start, "agentStop": .stop, "sessionEnd": .end,
                    "subagentStart": .childStart, "subagentStop": .childStop
                ])
            }
        }
        let configHome = configFolder("XDG_CONFIG_HOME", fallback: ".config")
        let openCode = environment["OPENCODE_CONFIG_DIR"].flatMap(Self.absoluteURL)
            ?? configHome.appendingPathComponent("opencode")
        if isDirectory(openCode) || isDirectory(home.appendingPathComponent(".local/share/opencode")) {
            configure("OpenCode") { try installOpenCode(openCode) }
        }
        return issues
    }

    private static func absoluteURL(_ value: String) -> URL? {
        value.hasPrefix("/") ? URL(fileURLWithPath: value) : nil
    }

    private func configFolder(_ variable: String, fallback: String) -> URL {
        environment[variable].flatMap(Self.absoluteURL) ?? home.appendingPathComponent(fallback)
    }

    private func isDirectory(_ url: URL) -> Bool {
        var directory: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &directory) && directory.boolValue
    }

    private func isCLIInstalled(_ names: [String]) -> Bool {
        let locations = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
            + ["/opt/homebrew/bin", "/usr/local/bin", home.appendingPathComponent(".local/bin").path]
        return locations.contains { path in
            path.hasPrefix("/") && names.contains { fm.isExecutableFile(atPath: path + "/" + $0) }
        }
    }

    private func command(_ kind: AgentKind, _ action: AgentEvents.Action) -> String {
        let path = "'" + helper.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "if [ -x \(path) ]; then exec \(path) '\(kind.rawValue)' \(action.rawValue); fi"
    }

    private func mergeJSON(_ file: URL, kind: AgentKind, rules: Rules) throws {
        let original = try contents(file)
        var root: [String: Any] = [:]
        if let original {
            guard let object = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            root = object
        }
        guard root["disableAllHooks"] as? Bool != true, root["hooksDisabled"] as? Bool != true,
              root["hooks"] == nil || root["hooks"] is [String: Any] else {
            throw CocoaError(.fileWriteNoPermission)
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        let flat = kind == .cursor || kind == .copilot
        if flat && root["version"] == nil { root["version"] = 1 }
        var changed = false
        for (event, action) in rules {
            guard var handlers = (hooks[event] ?? []) as? [[String: Any]] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let key = kind == .copilot ? "bash" : "command"
            let invocation = command(kind, action)
            var entry: [String: Any] = [key: invocation]
            if kind != .cursor { entry["type"] = "command" }
            let rule: [String: Any] = flat ? entry : ["hooks": [entry]]
            let index = handlers.firstIndex { handler in
                let commands = flat ? [handler] : handler["hooks"] as? [[String: Any]] ?? []
                guard commands.count == 1, let saved = commands.first?[key] as? String else { return false }
                return saved.hasPrefix("if [ -x '") && saved.contains("/Contents/Helpers/WorkModeEvent' '\(kind.rawValue)' ")
            }
            if let index {
                if NSDictionary(dictionary: handlers[index]).isEqual(to: rule) { continue }
                handlers[index] = rule
            } else {
                handlers.append(rule)
            }
            hooks[event] = handlers
            changed = true
        }
        guard changed else { return }
        root["hooks"] = hooks
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try save(data, at: file, replacing: original)
    }

    private func installKimi(_ file: URL, modern: Bool) throws {
        let original = try contents(file)
        guard var text = String(data: original ?? Data(), encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        let begin = "# Work Mode events (managed)"
        let end = "# End Work Mode events"
        if let start = text.range(of: begin) {
            guard let finish = text.range(of: end, range: start.upperBound..<text.endIndex) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            text.removeSubrange(start.lowerBound..<finish.upperBound)
        }
        guard text.range(of: #"(?m)^\s*hooks\s*="#, options: .regularExpression) == nil else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var rules: Rules = ["Stop": .stop, "SessionEnd": .end, "StopFailure": .stop]
        if modern {
            rules["TurnStarted"] = .start
            rules["PermissionRequest"] = .wait
            rules["PermissionResult"] = .resume
            rules["Interrupt"] = .stop
            rules["TaskStarted"] = .background
        } else {
            rules["UserPromptSubmit"] = .start
        }
        while text.hasSuffix("\n") { text.removeLast() }
        if !text.isEmpty { text += "\n\n" }
        text += begin + "\n"
        for key in rules.keys.sorted() {
            let cmd = command(.kimi, rules[key]!)
            let encoded = try JSONSerialization.data(withJSONObject: cmd, options: [.fragmentsAllowed, .withoutEscapingSlashes])
            text += "[[hooks]]\nevent = \"\(key)\"\ncommand = " + String(decoding: encoded, as: UTF8.self) + "\n"
        }
        text += end + "\n"
        try save(Data(text.utf8), at: file, replacing: original)
    }

    private func installOpenCode(_ folder: URL) throws {
        guard let openCodeTemplate else { throw CocoaError(.fileNoSuchFile) }
        let file = folder.appendingPathComponent("plugins/work-mode.js")
        let original = try contents(file)
        if let original, !original.starts(with: "// Work Mode · OpenCode session events".utf8) {
            throw CocoaError(.fileWriteFileExists)
        }
        let template = try String(contentsOf: openCodeTemplate, encoding: .utf8)
        let path = try JSONEncoder().encode(helper.path)
        let plugin = template.replacingOccurrences(of: "__WORK_MODE_HELPER__", with: String(decoding: path, as: UTF8.self))
        try save(Data(plugin.utf8), at: file, replacing: original)
    }

    private func contents(_ file: URL) throws -> Data? {
        do {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true,
                  let size = values.fileSize, size <= 8 * 1024 * 1024 else { throw CocoaError(.fileWriteNoPermission) }
            return try Data(contentsOf: file)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    private func save(_ data: Data, at file: URL, replacing original: Data?) throws {
        guard data != original else { return }
        let directory = file.deletingLastPathComponent()
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let temporary = directory.appendingPathComponent(".work-mode-" + UUID().uuidString)
        let mode = (try? fm.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber) ?? 0o600
        guard fm.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: mode]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        defer { try? fm.removeItem(at: temporary) }
        // A concurrently edited file is retried on the next discovery pass.
        guard try contents(file) == original else { throw CocoaError(.fileWriteFileExists) }
        if original == nil { try fm.moveItem(at: temporary, to: file) }
        else { _ = try fm.replaceItemAt(file, withItemAt: temporary) }
    }
}
