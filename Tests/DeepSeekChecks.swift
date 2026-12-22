import Foundation

func checkDeepSeek() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    var born: TimeInterval = 100
    let source = DeepSeekActivitySource(directory: root, processStart: { _ in born })
    func host() -> URL {
        root.appendingPathComponent("\(getpid())-\(UUID().uuidString).json")
    }
    func report(_ file: URL, _ activity: String) throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "pid": getpid(), "created": 101000, "activity": activity
        ])
        try data.write(to: file, options: .atomic)
    }

    let desktop = host()
    let cli = host()
    check(source.sample() == .idle, "A missing DeepSeek host is idle")
    try report(desktop, "waiting")
    try report(cli, "active")
    check(source.sample() == .active, "A DeepSeek CLI task takes priority over a waiting Desktop task")
    try fm.removeItem(at: cli)
    check(source.sample() == .unavailable, "Losing a live DeepSeek task's signal does not report completion")
    try report(cli, "idle")
    check(source.sample() == .waiting, "DeepSeek releases power when all remaining tasks are waiting")
    try report(desktop, "active")
    check(source.sample() == .active, "DeepSeek resumes after a user reply")
    born = 200
    check(source.sample() == .idle, "A reused DeepSeek PID cannot revive a crashed task")

    let profiles = root.appendingPathComponent("profiles")
    let profile = profiles.appendingPathComponent("desktop")
    let plugin = root.appendingPathComponent("Work Mode plugin")
    for directory in [profile, plugin] {
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    let package = profile.appendingPathComponent("package.json")
    func writeProfile(_ bundles: [String]) throws {
        try JSONSerialization.data(withJSONObject: ["dsh": ["profile": ["bundles": bundles]]])
            .write(to: package, options: .atomic)
    }
    let base = "@deepseek-ai/dsh-base"
    let name = "@work-mode/dsh-activity"
    try writeProfile([base])
    try JSONSerialization.data(withJSONObject: ["name": name])
        .write(to: plugin.appendingPathComponent("package.json"))
    let command = root.appendingPathComponent("dsh")
    let receipt = root.appendingPathComponent("arguments")
    try """
    #!/bin/sh
    printf '%s\\n' "$@" > "$DSH_HOME/arguments"
    """.write(to: command, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: command.path)
    func connect(desktopRunning: Bool) -> String? {
        DeepSeekInstaller(profiles: profiles, plugin: plugin, cli: nil, desktop: command,
                          desktopRunning: desktopRunning, searchPath: "/usr/bin:/bin").install()
    }
    check(connect(desktopRunning: true) != nil && !fm.fileExists(atPath: receipt.path),
          "DeepSeek installation waits for Desktop to fully exit")
    _ = connect(desktopRunning: false)
    let args = try String(contentsOf: receipt, encoding: .utf8).split(separator: "\n").map(String.init)
    check(args.prefix(5) == ["plugin", "--profile", "desktop", "add", "file:" + plugin.path],
          "DeepSeek receives a local plugin path as a single argument")
    try writeProfile([base, name])
    try fm.removeItem(at: receipt)
    check(connect(desktopRunning: false) == nil && !fm.fileExists(atPath: receipt.path),
          "An installed DeepSeek plugin is never added twice")
}
