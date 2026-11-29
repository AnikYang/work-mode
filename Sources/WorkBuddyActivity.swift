import AppKit
import SQLite3

/// WorkBuddy's desktop SessionManager persists each local session's derived
/// task status and transition time (Unix milliseconds) in workbuddy.db.
struct WorkBuddyActivitySource {
    let databaseURL: URL
    let launchDate: () -> Date?

    init(databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".workbuddy/workbuddy.db"),
         launchDate: @escaping () -> Date? = {
             NSRunningApplication.runningApplications(withBundleIdentifier: "com.tencent.workbuddy.mac")
                 .filter { !$0.isTerminated }.map { $0.launchDate ?? .distantPast }.min()
         }) {
        self.databaseURL = databaseURL
        self.launchDate = launchDate
    }

    func sample() -> AgentActivity {
        guard let launch = launchDate() else { return .idle }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else { return .unavailable }
        sqlite3_busy_timeout(db, 100)

        // A crash can leave a "working" row behind. Ignore transitions from
        // previous launches, soft-deleted sessions and cloud-only sessions.
        let sql = """
            SELECT status FROM sessions
            WHERE transport = 'local' AND (deleted_at IS NULL OR deleted_at < 0)
              AND updated_at >= ?
              AND (status IS NULL OR status NOT IN
                    ('idle','active','pending','completed','archived','failed','error','terminated'))
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
              sqlite3_bind_int64(query, 1, Int64(launch.timeIntervalSince1970 * 1000)) == SQLITE_OK
        else { return .unavailable }

        var result = AgentActivity.idle
        while true {
            switch sqlite3_step(query) {
            case SQLITE_DONE: return result
            case SQLITE_ROW:
                if let value = sqlite3_column_text(query, 0) {
                    switch String(cString: value) {
                    case "working", "planning": return .active
                    default: break
                    }
                }
                result = .unavailable
            default: return .unavailable
            }
        }
    }
}
