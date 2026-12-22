import AppKit
import SQLite3

/// Qoder Desktop publishes currently executing turns in a small, dedicated
/// table. Session and turn history are intentionally outside this query.
struct QoderActivitySource {
    struct Profile {
        let database: URL
        let launchedAt: Date
    }

    private let runningProfiles: () -> [Profile]

    init(runningProfiles: @escaping () -> [Profile] = QoderActivitySource.desktopProfiles) {
        self.runningProfiles = runningProfiles
    }

    func sample() -> AgentActivity {
        sample(ignoringSessions: [])
    }

    // A turn may still be present while Qoder is waiting for a user response.
    // Exclude only matching sessions; another turn can still need protection.
    func sample(ignoringSessions: Set<String>) -> AgentActivity {
        var result = AgentActivity.idle
        for profile in runningProfiles() {
            let state = readTurns(profile, ignoringSessions: ignoringSessions)
            if state == .active { return .active }
            if state == .unavailable { result = .unavailable }
        }
        return result
    }

    private static func desktopProfiles() -> [Profile] {
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
        return ["com.qodercn.app", "com.qoder.app"].flatMap { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .compactMap { app -> Profile? in
                    guard !app.isTerminated, let launch = app.launchDate else { return nil }
                    let database = support.appendingPathComponent(bundleID + ".stable/main.sqlite")
                    return Profile(database: database, launchedAt: launch)
                }
        }
    }

    private func readTurns(_ profile: Profile, ignoringSessions: Set<String>) -> AgentActivity {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        // A checkpointed WAL database without sidecars may reject a read-only
        // open. Use a fresh immutable snapshot only while there is no live WAL.
        let hasWAL = FileManager.default.fileExists(atPath: profile.database.path + "-wal")
        let uri = profile.database.absoluteString + (hasWAL ? "?mode=ro" : "?mode=ro&immutable=1")
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_URI
        guard sqlite3_open_v2(uri, &db, flags, nil) == SQLITE_OK else {
            return .unavailable
        }
        sqlite3_busy_timeout(db, 100)
        let sql = """
            SELECT active.session_id, active.observed_at
            FROM chat_session_active_turns AS active
            JOIN chat_sessions AS session USING (session_id)
            WHERE session.execution_kind = 'local'
              AND session.deleted_at IS NULL AND session.archived = 0
            """
        var query: OpaquePointer?
        defer { sqlite3_finalize(query) }
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK else { return .unavailable }

        while true {
            switch sqlite3_step(query) {
            case SQLITE_DONE: return .idle
            case SQLITE_ROW:
                guard sqlite3_column_type(query, 1) == SQLITE_INTEGER else { return .unavailable }
                // A crash can leave an active row from an earlier app run.
                let observed = sqlite3_column_double(query, 1)
                let seconds = observed >= 1_000_000_000_000 ? observed / 1000 : observed
                guard seconds >= floor(profile.launchedAt.timeIntervalSince1970) else { continue }
                if ignoringSessions.isEmpty { return .active }
                guard let id = sqlite3_column_text(query, 0) else { return .unavailable }
                if !ignoringSessions.contains(AgentEvents.digest(String(cString: id))) { return .active }
            default: return .unavailable
            }
        }
    }
}
