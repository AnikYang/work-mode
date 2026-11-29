import AppKit
import SQLite3

/// Antigravity's desktop app maintains a summary row per conversation. Query
/// lifecycle flags only, without loading conversation IDs, titles or bodies.
final class AntigravityActivitySource {
    private let databaseURL: URL
    private let latestLaunch: () -> Date?

    init(databaseURL: URL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".gemini/antigravity/conversation_summaries.db"),
         latestLaunch: @escaping () -> Date? = {
             let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.antigravity")
                 .filter { !$0.isTerminated }
             guard !apps.isEmpty else { return nil }
             return apps.map { $0.launchDate ?? .distantPast }.min()
         }) {
        self.databaseURL = databaseURL
        self.latestLaunch = latestLaunch
    }

    func sample() -> AgentActivity {
        guard let launch = latestLaunch() else { return .idle }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else { return .unavailable }
        sqlite3_busy_timeout(db, 100)

        // An interrupted previous launch can leave a stale busy row. Only
        // consider nonterminal rows updated in this lifetime of the app.
        let sql = """
            SELECT status, not_fully_idle, CAST(strftime('%s', last_modified_time) AS INTEGER)
            FROM conversation_summaries
            WHERE killed = 0 AND (status <> 'CASCADE_RUN_STATUS_IDLE' OR not_fully_idle <> 0)
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return .unavailable }

        var result = AgentActivity.idle
        while true {
            switch sqlite3_step(query) {
            case SQLITE_DONE: return result
            case SQLITE_ROW:
                guard sqlite3_column_type(query, 2) == SQLITE_INTEGER,
                      let status = sqlite3_column_text(query, 0) else {
                    result = .unavailable
                    continue
                }
                if sqlite3_column_int64(query, 2) < Int64(launch.timeIntervalSince1970) - 1 { continue }
                if sqlite3_column_int(query, 1) != 0 { return .active }
                switch String(cString: status) {
                case "CASCADE_RUN_STATUS_RUNNING", "CASCADE_RUN_STATUS_BUSY", "CASCADE_RUN_STATUS_CANCELING":
                    return .active
                default: result = .unavailable
                }
            default: return .unavailable
            }
        }
    }
}
