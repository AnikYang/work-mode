import Darwin
import Foundation
import SQLite3

// Independently opened descriptors act as live Codex writers for two test threads.
// Everything lives in a temporary directory, including the SQLite database.
func checkAutomaticMode(defaults: UserDefaults) throws {
    check(WorkMode.off.next == .on && WorkMode.on.next == .auto && WorkMode.auto.next == .off,
          "Shortcut cycles through all three modes")
    check(WorkMode.initial(in: defaults) == .off, "First launch starts in Off")
    WorkMode.auto.save(in: defaults)
    check(WorkMode.initial(in: defaults) == .auto, "Auto is restored after relaunch")
    WorkMode.on.save(in: defaults)
    check(WorkMode.initial(in: defaults) == .off, "Manual On does not keep a later launch awake")

    let power = PowerManager()
    defer { power.disable() }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let locks = directory.appendingPathComponent("thread-writer-locks")
    try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let a = UUID().uuidString.lowercased()
    let b = UUID().uuidString.lowercased()
    func lockWriter(_ thread: String) throws -> Int32 {
        let fd = open(locks.appendingPathComponent(thread + ".lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw POSIXError(.EIO)
        }
        return fd
    }

    var db: OpaquePointer?
    let database = directory.appendingPathComponent("thread_history_1.sqlite")
    guard sqlite3_open(database.path, &db) == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    defer { sqlite3_close(db) }
    func execute(_ sql: String) {
        precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK, String(cString: sqlite3_errmsg(db)))
    }
    let now = Int(Date().timeIntervalSince1970)
    func turn(_ id: String, _ ordinal: Int, _ status: String, startedAt: Int? = nil) {
        execute("INSERT INTO thread_turns VALUES ('\(id)', \(ordinal), '\(status)', \(startedAt ?? now))")
    }
    let codex = CodexActivitySource(codexHome: directory)
    func activity() -> AgentActivity { codex.sample() }
    func apply(_ mode: WorkMode) throws {
        if mode.shouldKeepAwake(agentActive: activity() == .active) { try power.enable() }
        else { power.disable() }
    }

    execute("CREATE TABLE thread_turns (thread_id TEXT, rollout_ordinal INTEGER, status TEXT, started_at INTEGER)")
    let first = try lockWriter(a)
    defer { close(first) }
    let second = try lockWriter(b)
    defer { close(second) }
    check(activity() == .idle, "Open agent threads without any turns are idle")
    turn(a, 0, "inProgress", startedAt: now - 300)
    check(activity() == .idle, "An old unfinished turn is not revived on reopening its thread")
    turn(a, 1, "inProgress")
    turn(b, 1, "inProgress")
    try apply(.auto)
    check(ownedWorkAssertions().count == 2, "Two concurrent agent tasks keep the Mac and display awake")
    try apply(.off)
    check(ownedWorkAssertions().isEmpty, "Off overrides ongoing tasks")
    try apply(.auto)
    turn(a, 2, "completed")
    try apply(.auto)
    check(ownedWorkAssertions().count == 2, "Finishing one task preserves assertions for another")
    turn(b, 2, "interrupted")
    try apply(.auto)
    check(activity() == .idle && ownedWorkAssertions().isEmpty, "Last task ending releases both assertions")
    try apply(.on)
    check(ownedWorkAssertions().count == 2, "Manual On holds both assertions without a running task")

    turn(a, 3, "inProgress")
    check(activity() == .active, "A new turn in a completed thread becomes active again")
    precondition(flock(first, LOCK_UN) == 0)
    check(activity() == .idle, "Stale in-progress row after writer exit does not keep the Mac awake")
    turn(b, 3, "failed")
    check(activity() == .idle, "Failed task is idle")
    execute("DROP TABLE thread_turns")
    check(activity() == .unavailable, "Unavailable agent state is distinct from a completed task")

    let launch = Date(timeIntervalSince1970: TimeInterval(now))
    let buddy = WorkBuddyActivitySource(databaseURL: database, launchDate: { launch })
    check(buddy.sample() == .unavailable, "Running WorkBuddy with an unknown schema reports unavailable")
    execute("CREATE TABLE sessions (transport TEXT, status TEXT, updated_at INTEGER, deleted_at INTEGER)")
    execute("INSERT INTO sessions VALUES ('local','working',\((now - 100) * 1000),NULL)")
    execute("INSERT INTO sessions VALUES ('cloud','working',\(now * 1000),NULL)")
    execute("INSERT INTO sessions VALUES ('local','planning',\(now * 1000),\(now * 1000))")
    check(buddy.sample() == .idle, "WorkBuddy ignores stale, cloud-only and deleted work")
    execute("INSERT INTO sessions VALUES ('local','planning',\(now * 1000),NULL)")
    execute("INSERT INTO sessions VALUES ('local','working',\(now * 1000),-1)")
    check(buddy.sample() == .active, "Live WorkBuddy planning and execution are active")
    execute("UPDATE sessions SET status = 'pending' WHERE status = 'planning'")
    check(buddy.sample() == .active, "WorkBuddy keeps running when only one task is waiting for input")
    execute("UPDATE sessions SET status = 'completed' WHERE status = 'working'")
    check(buddy.sample() == .idle, "WorkBuddy waiting for input is idle after other tasks finish")
    execute("INSERT INTO sessions VALUES ('local','unknown',\(now * 1000),NULL)")
    check(buddy.sample() == .unavailable, "A new WorkBuddy task state is treated conservatively")
    check(WorkBuddyActivitySource(databaseURL: database, launchDate: { nil }).sample() == .idle,
          "WorkBuddy exit releases stale activity")

    let gravity = AntigravityActivitySource(databaseURL: database, latestLaunch: { launch })
    execute("CREATE TABLE conversation_summaries (id INTEGER, status TEXT, not_fully_idle INTEGER, last_modified_time TEXT, killed INTEGER)")
    execute("INSERT INTO conversation_summaries VALUES (1,'CASCADE_RUN_STATUS_BUSY',1,datetime(\(now - 100),'unixepoch'),0)")
    check(gravity.sample() == .idle, "Antigravity ignores stale running rows from a previous launch")
    execute("INSERT INTO conversation_summaries VALUES (2,'CASCADE_RUN_STATUS_RUNNING',0,datetime(\(now),'unixepoch'),0)")
    execute("INSERT INTO conversation_summaries VALUES (3,'CASCADE_RUN_STATUS_IDLE',1,datetime(\(now),'unixepoch'),0)")
    check(gravity.sample() == .active, "Antigravity concurrent cascades are active")
    execute("UPDATE conversation_summaries SET killed = 1 WHERE id = 2")
    check(gravity.sample() == .active, "Unfinished background work survives cancellation of another cascade")
    execute("UPDATE conversation_summaries SET not_fully_idle = 0 WHERE id = 3")
    check(gravity.sample() == .idle, "Antigravity is idle when its last background work finishes")

    func claude(_ json: String) -> AgentActivity { ClaudeActivitySource.activity(from: Data(json.utf8)) }
    check(claude(#"[{"state":"done"},{"state":"working","status":"idle"}]"#) == .active,
          "Claude background work is active between worker steps")
    check(claude(#"[{"status":"busy"}]"#) == .active, "Claude interactive turn is active")
    check(claude(#"[{"state":"done"},{"state":"failed"},{"status":"waiting"}]"#) == .idle,
          "Completed, failed and waiting Claude sessions release keep-awake")
    check(claude(#"[{"status":"idle"},{"state":"unrecognized"}]"#) == .unavailable,
          "An unfamiliar Claude state is not mistaken for idle")
}
