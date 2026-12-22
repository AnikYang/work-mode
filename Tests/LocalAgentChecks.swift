import Darwin
import Foundation
import SQLite3

func checkLocalAgents() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    try checkQoder(in: root)
    try checkKimi(in: root)
}

private func checkQoder(in root: URL) throws {
    let path = root.appendingPathComponent("Qoder CN.sqlite")
    var db: OpaquePointer?
    guard sqlite3_open(path.path, &db) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    defer { sqlite3_close(db) }
    func execute(_ sql: String) {
        precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    }
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let profile = QoderActivitySource.Profile(database: path, launchedAt: start)
    let qoder = QoderActivitySource(runningProfiles: { [profile] })
    check(qoder.sample() == .unavailable, "Unsupported Qoder schema is not an idle signal")
    execute("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE chat_sessions(session_id TEXT PRIMARY KEY, execution_kind TEXT, deleted_at INTEGER, archived INTEGER);
        CREATE TABLE chat_session_active_turns(session_id TEXT PRIMARY KEY, observed_at INTEGER);
        INSERT INTO chat_sessions VALUES ('a','local',NULL,0),('b','local',NULL,0),
            ('c','local',42,0),('d','cloud',NULL,0),('e','local',NULL,1);
        INSERT INTO chat_session_active_turns VALUES ('a',1799999990000),('c',1800000001000),
            ('d',1800000001000),('e',1800000001000);
        """)
    check(qoder.sample() == .idle, "Qoder ignores previous launches, cloud, deleted and archived turns")
    execute("UPDATE chat_session_active_turns SET observed_at=1800000002000 WHERE session_id='a'")
    let waiting: Set<String> = [AgentEvents.digest("a")]
    check(qoder.sample() == .active, "Qoder sees a local task committed to the live WAL")
    check(qoder.sample(ignoringSessions: waiting) == .idle, "An approval wait excludes only its matching Qoder turn")
    execute("INSERT INTO chat_session_active_turns VALUES ('b',1800000003000)")
    check(qoder.sample(ignoringSessions: waiting) == .active, "Another Qoder session keeps running during a wait")
    check(QoderActivitySource(runningProfiles: { [] }).sample() == .idle, "Qoder exit clears all active turns")
    execute("DELETE FROM chat_session_active_turns")
    check(qoder.sample() == .idle, "Qoder releases protection when the final running turn ends")
}

private func checkKimi(in root: URL) throws {
    let files = FileManager.default
    let home = root.appendingPathComponent("code")
    let legacy = root.appendingPathComponent("legacy")
    let events = root.appendingPathComponent("events")
    let source = KimiActivitySource(codeHome: home, legacyHome: legacy, taskDirectory: events)
    let lock = home.appendingPathComponent("locks/sessions/one.lock")
    let task = home.appendingPathComponent("sessions/work/one/tasks/process-abcdefgh.json")
    let oldTask = legacy.appendingPathComponent("sessions/work/two/tasks/one/runtime.json")
    func save(_ url: URL, _ values: [String: Any]) throws {
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: values).write(to: url, options: .atomic)
    }
    check(source.sample() == .idle, "Absent Kimi profiles are idle")
    try save(lock, ["pid": getpid(), "startedAt": Date().timeIntervalSince1970 * 1000])
    check(source.sample() == .idle, "An open Kimi session is not an active task")
    try save(task, ["pid": getpid(), "kind": "process", "status": "running"])
    check(source.sample() == .active, "A live Kimi background process prevents sleep")
    try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: task.path)
    check(source.sample() == .idle, "A reused PID cannot revive a stale Kimi task")
    try save(task, ["pid": getpid(), "kind": "process", "status": "completed", "exitCode": 0])
    try save(oldTask, ["worker_pid": getpid(), "status": "awaiting_approval"])
    check(source.sample() == .waiting, "Kimi CLI waiting for approval permits idle sleep")
    try save(oldTask, ["worker_pid": getpid(), "status": "running"])
    check(source.sample() == .active, "Kimi CLI work resumes after approval")
    try save(oldTask, ["worker_pid": getpid(), "status": "killed"])
    check(source.sample() == .idle, "Kimi CLI cancellation releases protection")

    // Reproduce Kimi Code's local node shell backend with a real child task.
    let output = home.appendingPathComponent("sessions/work/one/agents/main/tasks/process-abcdefgh/output.log")
    try files.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data().write(to: output)
    let stream = try FileHandle(forWritingTo: output)
    defer { try? stream.close() }
    let child = Process()
    child.executableURL = URL(fileURLWithPath: "/bin/sleep")
    child.arguments = ["15"]
    child.standardOutput = stream
    try child.run()
    defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
    check(source.sample() == .active, "Kimi Code finds a pre-existing shell task without a JSON snapshot")
    try files.removeItem(at: lock)
    func receive(_ id: String) {
        KimiActivitySource.recordBackgroundTask(
            payload: ["kind": "process", "session_id": "one", "task_id": id],
            ownerPID: getpid(), taskDirectory: events)
    }
    receive("process-unrelated")
    check(source.sample() == .idle, "Unrelated child processes do not match a Kimi hook")
    receive("process-abcdefgh")
    check(source.sample() == .active, "Kimi hook tracks the matching background process after turn completion")
    child.terminate()
    child.waitUntilExit()
    check(source.sample() == .idle, "Kimi shell completion is detected without an end hook")
}
