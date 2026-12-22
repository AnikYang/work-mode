import Foundation

func checkAgentIntegrations() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    func write(_ path: String, _ text: String) throws {
        let file = root.appendingPathComponent(path)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }
    let files = [".qoder-cn/settings.json", ".qoder/settings.json", ".kimi-code/config.toml",
                 ".kimi/config.toml", ".cursor/hooks.json", ".gemini/settings.json",
                 ".copilot/hooks/work-mode.json", ".config/opencode/plugins/work-mode.js"]
    let helper = root.appendingPathComponent("Work Mode.app/Contents/Helpers/WorkModeEvent")
    try write("Work Mode.app/Contents/Helpers/WorkModeEvent", "#!/bin/sh\nexit 0\n")
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
    let template = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/OpenCode.js")
    let setup = AgentIntegrations(home: root, helper: helper, openCodeTemplate: template, environment: [:])
    check(setup.install().isEmpty && !fm.fileExists(atPath: root.appendingPathComponent(".qoder").path),
          "Discovery does not create profiles for absent agents")
    try write(files[0], #"{"enabledPlugins":{"sample":true},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"existing"}]}]}}"#)
    try write(files[1], "{}")
    let toml = "# user's rule\n[[hooks]]\nevent = \"Stop\"\ncommand = \"test\"\n"
    for file in files[2...3] { try write(file, toml) }
    for file in files[4...5] { try write(file, "{}") }
    try write(".copilot/settings.json", "{}")
    try write(".config/opencode/opencode.json", "{}")
    check(setup.install().isEmpty, "Automatic integration discovers eight local profiles")
    let saved = try files.map { try Data(contentsOf: root.appendingPathComponent($0)) }
    let json = try JSONSerialization.jsonObject(with: saved[0]) as! [String: Any]
    let hooks = json["hooks"] as! [String: [[String: Any]]]
    check((json["enabledPlugins"] as? [String: Bool])?["sample"] == true && hooks["Stop"]?.count == 2,
          "Existing plugin settings and hook rules survive")
    check(saved[2].starts(with: toml.utf8) && String(decoding: saved[2], as: UTF8.self).contains("PermissionResult"),
          "Kimi keeps the original TOML and observes approval completion")
    check(setup.install().isEmpty, "Re-running discovery succeeds")
    let repeated = try files.map { try Data(contentsOf: root.appendingPathComponent($0)) }
    check(saved == repeated, "Repeated installation has no duplicate entries or content changes")
    try write("custom/kimi/config.toml", toml)
    let customHome = root.appendingPathComponent("custom/kimi")
    let customSetup = AgentIntegrations(home: root, helper: helper, openCodeTemplate: template,
        environment: ["KIMI_CODE_HOME": customHome.path])
    check(customSetup.install().isEmpty, "Discover Kimi at its configured location")
    let custom = try String(contentsOf: customHome.appendingPathComponent("config.toml"), encoding: .utf8)
    check(custom.hasPrefix(toml) && custom.contains("TurnStarted"), "Use modern hooks at a custom Kimi home")
    try write(files[0], "{invalid")
    try write(files[1], #"{"disableAllHooks":true}"#)
    check(setup.install().count == 2, "Disabled and unreadable configurations are reported")
    let original = try String(contentsOf: root.appendingPathComponent(files[0]), encoding: .utf8)
    check(original == "{invalid", "An unreadable configuration is never overwritten")

    let events = AgentEvents(directory: root.appendingPathComponent("test-events"))
    let process = AgentEvents.Owner.process(getpid())!
    let owner = AgentEvents.Owner(pid: getpid(), birth: process.pbi_start_tvsec * 1_000_000 + process.pbi_start_tvusec)
    let session = ["session_id": "session-name", "prompt": "private-text"]
    let subagent = ["session_id": "session-name", "agent_id": "child"]
    try events.record(.qoder, action: .start, payload: session, owner: owner)
    try events.record(.qoder, action: .childStart, payload: subagent, owner: owner)
    try events.record(.qoder, action: .wait, payload: session, owner: owner)
    check(events.sample(.qoder) == .active, "A working subagent outweighs a waiting parent")
    try events.record(.qoder, action: .childStop, payload: subagent, owner: owner)
    check(events.sample(.qoder) { ignored in
        ignored.contains(AgentEvents.digest("session-name")) ? .idle : .active
    } == .waiting, "Confirmed waiting sessions are excluded from the busy desktop query")
    try events.record(.qoder, action: .resume, payload: session, owner: owner)
    check(events.sample(.qoder) == .active, "A user response resumes the session")
    let metadata = try String(contentsOf: events.directory.appendingPathComponent("Qoder.json"), encoding: .utf8)
    check(!metadata.contains("session-name") && !metadata.contains("private-text"), "Task snapshots omit user and session text")
    try events.record(.qoder, action: .stop, payload: session, owner: owner)
    check(events.sample(.qoder) == .idle, "Turn completion releases protection")
    try events.record(.cursor, action: .start, payload: ["conversation_id": "test"],
                      owner: .init(pid: getpid(), birth: 0))
    check(events.sample(.cursor) == .idle, "Stale task owner cannot survive PID reuse")
    for kind in [AgentKind.kimi, .cursor, .copilot, .gemini, .openCode] {
        try events.record(kind, action: .start, payload: session, owner: owner)
        check(events.sample(kind) == .active, "\(kind.rawValue) accepts activity")
        try events.record(kind, action: .end, payload: session, owner: owner)
        check(events.sample(kind) == .idle, "\(kind.rawValue) accepts session end")
    }
    let processHost = Process()
    processHost.executableURL = URL(fileURLWithPath: "/bin/sleep")
    processHost.arguments = ["12"]
    try processHost.run()
    defer { if processHost.isRunning { processHost.terminate(); processHost.waitUntilExit() } }
    let pid = processHost.processIdentifier
    let host = AgentEvents.Owner.process(pid)!
    let identity = AgentEvents.Owner(pid: pid, birth: host.pbi_start_tvsec * 1_000_000 + host.pbi_start_tvusec)
    try events.record(.openCode, action: .start, payload: session, owner: identity)
    check(events.sample(.openCode) == .active, "A live hook host starts a task")
    let cache = events.directory.appendingPathComponent("OpenCode.json")
    try fm.removeItem(at: cache)
    check(events.sample(.openCode) == .unavailable, "Losing the event file does not imply a completed task")
    try Data("{".utf8).write(to: cache)
    check(events.sample(.openCode) == .unavailable, "Keep a running job through an unreadable snapshot")
    processHost.terminate()
    processHost.waitUntilExit()
    check(events.sample(.openCode) == .idle, "A confirmed host exit releases protection even after a read failure")
}
