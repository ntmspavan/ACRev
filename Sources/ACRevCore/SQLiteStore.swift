import Foundation
import ACRevIPC
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case execFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case schemaNewerThanApp(dbVersion: Int, appVersion: Int)
    case insufficientDiskSpace(requiredMB: Int64, availableMB: Int64)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): "SQLite open failed: \(msg)"
        case .execFailed(let msg): "SQLite exec failed: \(msg)"
        case .prepareFailed(let msg): "SQLite prepare failed: \(msg)"
        case .stepFailed(let msg): "SQLite step failed: \(msg)"
        case .schemaNewerThanApp(let dbV, let appV):
            "Database schema version \(dbV) is newer than this app supports (\(appV)). Please upgrade ACRev."
        case .insufficientDiskSpace(let req, let avail):
            "Insufficient free disk space for pre-migration backup (need \(req) MB, available \(avail) MB)."
        }
    }
}

public actor SQLiteStore {
    public static let currentSchemaVersion = 1

    nonisolated(unsafe) private var db: OpaquePointer?
    private let databaseURL: URL
    private let backupsURL: URL
    private var lastEventSeqCache: Int64 = 0

    public init(databaseURL: URL, backupsURL: URL) throws {
        self.databaseURL = databaseURL
        self.backupsURL = backupsURL

        let fm = FileManager.default
        let parent = databaseURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        if !fm.fileExists(atPath: backupsURL.path) {
            try fm.createDirectory(at: backupsURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(databaseURL.path, &handle, flags, nil)
        guard rc == SQLITE_OK, let opened = handle else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(handle)
            throw SQLiteError.openFailed(msg)
        }
        self.db = opened
        _ = chmod(databaseURL.path, 0o600)

        try Self.exec(db: opened, sql: "PRAGMA journal_mode = WAL;")
        try Self.exec(db: opened, sql: "PRAGMA foreign_keys = ON;")
        try Self.exec(db: opened, sql: "PRAGMA busy_timeout = 5000;")
        try Self.exec(db: opened, sql: "PRAGMA synchronous = FULL;")
        try Self.exec(db: opened, sql: "PRAGMA fullfsync = ON;")
        try Self.exec(db: opened, sql: "PRAGMA secure_delete = ON;")

        try Self.migrateIfNeeded(db: opened, databaseURL: databaseURL, backupsURL: backupsURL)
        self.lastEventSeqCache = try Self.queryInt64(db: opened, sql: "SELECT COALESCE(MAX(event_seq), 0) FROM events;")
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    public func close() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    public func schemaVersion() throws -> Int {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        return Int(try Self.queryInt64(db: db, sql: "PRAGMA user_version;"))
    }

    /// Clears demo tables when an older demo build wrote incompatible JSON rows.
    /// Callers MUST restrict this strictly to `.demo` mode.
    public func resetAllTablesForDemoRecovery() throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        try Self.exec(
            db: db,
            sql: """
            BEGIN IMMEDIATE;
            DELETE FROM publish_ledger;
            DELETE FROM findings;
            DELETE FROM diffs;
            DELETE FROM review_jobs;
            DELETE FROM repo_intelligence;
            DELETE FROM repositories;
            DELETE FROM integrations;
            DELETE FROM skills;
            DELETE FROM settings;
            DELETE FROM events;
            DELETE FROM audit_log;
            COMMIT;
            """
        )
        self.lastEventSeqCache = 0
    }

    /// Clears all PR review jobs, findings, diffs, publish ledger, and events while
    /// preserving integrations, repositories, custom skills, and settings.
    public func resetStatsAndReviews() throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        try Self.exec(
            db: db,
            sql: """
            BEGIN IMMEDIATE;
            DELETE FROM publish_ledger;
            DELETE FROM findings;
            DELETE FROM diffs;
            DELETE FROM review_jobs;
            DELETE FROM events;
            COMMIT;
            VACUUM;
            """
        )
        self.lastEventSeqCache = 0
    }

    public func backupDatabase(tag: String = "manual") throws -> URL {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let backupURL = backupsURL.appendingPathComponent("acrev-\(tag)-\(stamp).db")
        let escaped = backupURL.path.replacingOccurrences(of: "'", with: "''")
        try Self.exec(db: db, sql: "VACUUM INTO '\(escaped)';")
        _ = chmod(backupURL.path, 0o600)
        return backupURL
    }

    // MARK: - Migrations

    private static func migrateIfNeeded(db: OpaquePointer, databaseURL: URL, backupsURL: URL) throws {
        let existingVersion = Int(try queryInt64(db: db, sql: "PRAGMA user_version;"))
        if existingVersion > currentSchemaVersion {
            throw SQLiteError.schemaNewerThanApp(dbVersion: existingVersion, appVersion: currentSchemaVersion)
        }
        if existingVersion == currentSchemaVersion {
            return
        }

        // Pre-migration backup when upgrading an existing non-empty database
        if existingVersion > 0 {
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: databaseURL.path)[.size] as? Int64) ?? 0
            let requiredBytes = max(fileSize * 2, 10 * 1024 * 1024)
            let attrs = try? FileManager.default.attributesOfFileSystem(forPath: databaseURL.deletingLastPathComponent().path)
            if let free = (attrs?[.systemFreeSize] as? NSNumber)?.int64Value, free < requiredBytes {
                throw SQLiteError.insufficientDiskSpace(
                    requiredMB: requiredBytes / (1024 * 1024),
                    availableMB: free / (1024 * 1024)
                )
            }
            let backupURL = backupsURL.appendingPathComponent("pre-migration-v\(existingVersion)-to-v\(currentSchemaVersion).db")
            let escaped = backupURL.path.replacingOccurrences(of: "'", with: "''")
            try exec(db: db, sql: "VACUUM INTO '\(escaped)';")
            _ = chmod(backupURL.path, 0o600)
        }

        try exec(
            db: db,
            sql: """
            BEGIN IMMEDIATE;

            CREATE TABLE IF NOT EXISTS repositories (
                id TEXT PRIMARY KEY,
                json_payload BLOB NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS repo_intelligence (
                repo_id TEXT PRIMARY KEY,
                json_payload BLOB NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS review_jobs (
                id TEXT PRIMARY KEY,
                repo_id TEXT NOT NULL,
                status TEXT NOT NULL,
                json_payload BLOB NOT NULL,
                updated_at TEXT NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_review_jobs_status ON review_jobs(status);

            CREATE TABLE IF NOT EXISTS findings (
                id TEXT PRIMARY KEY,
                job_id TEXT NOT NULL,
                fingerprint TEXT NOT NULL,
                json_payload BLOB NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_findings_job_id ON findings(job_id);

            CREATE TABLE IF NOT EXISTS diffs (
                job_id TEXT PRIMARY KEY,
                json_payload BLOB NOT NULL
            );

            CREATE TABLE IF NOT EXISTS integrations (
                id TEXT PRIMARY KEY,
                json_payload BLOB NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS skills (
                id TEXT PRIMARY KEY,
                json_payload BLOB NOT NULL
            );

            CREATE TABLE IF NOT EXISTS publish_ledger (
                idem_key TEXT PRIMARY KEY,
                job_id TEXT NOT NULL,
                finding_id TEXT NOT NULL,
                head_sha TEXT NOT NULL,
                created_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS settings (
                key TEXT PRIMARY KEY,
                json_payload BLOB NOT NULL
            );

            CREATE TABLE IF NOT EXISTS events (
                event_seq INTEGER PRIMARY KEY AUTOINCREMENT,
                kind TEXT NOT NULL,
                job_id TEXT,
                message TEXT NOT NULL,
                timestamp TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS audit_log (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                action TEXT NOT NULL,
                target TEXT NOT NULL,
                detail TEXT NOT NULL,
                timestamp TEXT NOT NULL
            );

            PRAGMA user_version = \(currentSchemaVersion);
            COMMIT;
            """
        )
    }

    // MARK: - Repositories & Intelligence

    public func upsertRepository(_ repo: RepositoryRecord) throws {
        try upsertJSON(table: "repositories", idColumn: "id", id: repo.id, value: repo, includeUpdatedAt: true)
    }

    public func listRepositories() throws -> [RepositoryRecord] {
        try listJSON(table: "repositories", as: RepositoryRecord.self, orderBy: "updated_at DESC")
    }

    public func getRepository(id: String) throws -> RepositoryRecord? {
        try getJSON(table: "repositories", idColumn: "id", id: id, as: RepositoryRecord.self)
    }

    public func upsertRepoIntelligence(_ intel: RepositoryIntelligence) throws {
        try upsertJSON(table: "repo_intelligence", idColumn: "repo_id", id: intel.repoID, value: intel, includeUpdatedAt: true)
    }

    public func getRepoIntelligence(repoID: String) throws -> RepositoryIntelligence? {
        try getJSON(table: "repo_intelligence", idColumn: "repo_id", id: repoID, as: RepositoryIntelligence.self)
    }

    // MARK: - Review Jobs, Findings, Diffs

    public func upsertJob(_ job: ReviewJob) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let payload = try RPCCodec.encode(job)
        let now = ISO8601DateFormatter().string(from: job.updatedAt)
        let sql = """
            INSERT INTO review_jobs (id, repo_id, status, json_payload, updated_at)
            VALUES (?1, ?2, ?3, ?4, ?5)
            ON CONFLICT(id) DO UPDATE SET
                repo_id = excluded.repo_id,
                status = excluded.status,
                json_payload = excluded.json_payload,
                updated_at = excluded.updated_at;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, job.id, -1, sqliteTransient)
        sqlite3_bind_text(s, 2, job.repoID, -1, sqliteTransient)
        sqlite3_bind_text(s, 3, job.status.rawValue, -1, sqliteTransient)
        Self.bindBlob(stmt: s, index: 4, data: payload)
        sqlite3_bind_text(s, 5, now, -1, sqliteTransient)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func getJob(id: String) throws -> ReviewJob? {
        try getJSON(table: "review_jobs", idColumn: "id", id: id, as: ReviewJob.self)
    }

    public func listJobs() throws -> [ReviewJob] {
        try listJSON(table: "review_jobs", as: ReviewJob.self, orderBy: "updated_at DESC")
    }

    public func recoverInterruptedJobs() throws -> [ReviewJob] {
        let jobs = try listJobs()
        var recovered: [ReviewJob] = []
        for var job in jobs where job.status == .preparing || job.status == .running {
            job.status = .queued
            job.errorMessage = "Recovered after service restart; re-queued automatically."
            job.updatedAt = Date()
            for idx in job.agentRuns.indices where job.agentRuns[idx].status == .running {
                job.agentRuns[idx].status = .queued
            }
            try upsertJob(job)
            recovered.append(job)
        }
        return recovered
    }

    public func replaceFindings(for jobID: String, findings: [Finding]) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        try Self.exec(db: db, sql: "BEGIN IMMEDIATE;")
        do {
            let delSQL = "DELETE FROM findings WHERE job_id = ?1;"
            var delStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, delSQL, -1, &delStmt, nil) == SQLITE_OK, let ds = delStmt else {
                throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            sqlite3_bind_text(ds, 1, jobID, -1, sqliteTransient)
            _ = sqlite3_step(ds)
            sqlite3_finalize(ds)

            let insSQL = "INSERT INTO findings (id, job_id, fingerprint, json_payload) VALUES (?1, ?2, ?3, ?4);"
            var insStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, insSQL, -1, &insStmt, nil) == SQLITE_OK, let s = insStmt else {
                throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(s) }
            for finding in findings {
                sqlite3_reset(s)
                sqlite3_clear_bindings(s)
                let data = try RPCCodec.encode(finding)
                sqlite3_bind_text(s, 1, finding.id, -1, sqliteTransient)
                sqlite3_bind_text(s, 2, jobID, -1, sqliteTransient)
                sqlite3_bind_text(s, 3, finding.fingerprint, -1, sqliteTransient)
                Self.bindBlob(stmt: s, index: 4, data: data)
                guard sqlite3_step(s) == SQLITE_DONE else {
                    throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }
            try Self.exec(db: db, sql: "COMMIT;")
        } catch {
            try? Self.exec(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    public func listFindings(jobID: String) throws -> [Finding] {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "SELECT json_payload FROM findings WHERE job_id = ?1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, jobID, -1, sqliteTransient)
        var results: [Finding] = []
        while sqlite3_step(s) == SQLITE_ROW {
            if let blob = Self.readBlob(stmt: s, index: 0) {
                results.append(try RPCCodec.decode(Finding.self, from: blob))
            }
        }
        return results.sorted { $0.severity > $1.severity }
    }

    public func getFinding(id: String) throws -> Finding? {
        try getJSON(table: "findings", idColumn: "id", id: id, as: Finding.self)
    }

    public func deleteJob(id: String) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        try Self.exec(db: db, sql: "BEGIN IMMEDIATE;")
        do {
            for sql in [
                "DELETE FROM findings WHERE job_id = ?1;",
                "DELETE FROM diffs WHERE job_id = ?1;",
                "DELETE FROM review_jobs WHERE id = ?1;",
            ] {
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
                    throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
                }
                defer { sqlite3_finalize(s) }
                sqlite3_bind_text(s, 1, id, -1, sqliteTransient)
                guard sqlite3_step(s) == SQLITE_DONE else {
                    throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }
            try Self.exec(db: db, sql: "COMMIT;")
        } catch {
            try? Self.exec(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    public func upsertFinding(_ finding: Finding) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let data = try RPCCodec.encode(finding)
        let sql = """
            INSERT INTO findings (id, job_id, fingerprint, json_payload) VALUES (?1, ?2, ?3, ?4)
            ON CONFLICT(id) DO UPDATE SET json_payload = excluded.json_payload;
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, finding.id, -1, sqliteTransient)
        sqlite3_bind_text(s, 2, finding.jobID, -1, sqliteTransient)
        sqlite3_bind_text(s, 3, finding.fingerprint, -1, sqliteTransient)
        Self.bindBlob(stmt: s, index: 4, data: data)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func saveDiffs(jobID: String, files: [DiffFile]) throws {
        try upsertJSON(table: "diffs", idColumn: "job_id", id: jobID, value: files, includeUpdatedAt: false)
    }

    public func getDiffs(jobID: String) throws -> [DiffFile] {
        try getJSON(table: "diffs", idColumn: "job_id", id: jobID, as: [DiffFile].self) ?? []
    }

    // MARK: - Integrations & Skills

    public func upsertIntegration(_ integration: IntegrationConfig) throws {
        try upsertJSON(table: "integrations", idColumn: "id", id: integration.id, value: integration, includeUpdatedAt: true)
    }

    public func listIntegrations() throws -> [IntegrationConfig] {
        try listJSON(table: "integrations", as: IntegrationConfig.self, orderBy: "updated_at DESC")
    }

    public func getIntegration(id: String) throws -> IntegrationConfig? {
        try getJSON(table: "integrations", idColumn: "id", id: id, as: IntegrationConfig.self)
    }

    public func deleteIntegration(id: String) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "DELETE FROM integrations WHERE id = ?1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, id, -1, sqliteTransient)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func upsertSkill(_ skill: SkillPack) throws {
        try upsertJSON(table: "skills", idColumn: "id", id: skill.id, value: skill, includeUpdatedAt: false)
    }

    public func listSkills() throws -> [SkillPack] {
        try listJSON(table: "skills", as: SkillPack.self, orderBy: "id ASC")
    }

    public func deleteSkill(id: String) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "DELETE FROM skills WHERE id = ?1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, id, -1, sqliteTransient)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    // MARK: - Publish Idempotency Ledger

    public func hasPublished(idemKey: String) throws -> Bool {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "SELECT COUNT(1) FROM publish_ledger WHERE idem_key = ?1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, idemKey, -1, sqliteTransient)
        if sqlite3_step(s) == SQLITE_ROW {
            return sqlite3_column_int64(s, 0) > 0
        }
        return false
    }

    public func recordPublished(idemKey: String, jobID: String, findingID: String, headSHA: String) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "INSERT OR IGNORE INTO publish_ledger (idem_key, job_id, finding_id, head_sha, created_at) VALUES (?1, ?2, ?3, ?4, ?5);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, idemKey, -1, sqliteTransient)
        sqlite3_bind_text(s, 2, jobID, -1, sqliteTransient)
        sqlite3_bind_text(s, 3, findingID, -1, sqliteTransient)
        sqlite3_bind_text(s, 4, headSHA, -1, sqliteTransient)
        sqlite3_bind_text(s, 5, ISO8601DateFormatter().string(from: Date()), -1, sqliteTransient)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    // MARK: - Settings, Events & Audit

    public func loadSettings() throws -> AppSettingsSnapshot {
        try getJSON(table: "settings", idColumn: "key", id: "app", as: AppSettingsSnapshot.self) ?? AppSettingsSnapshot()
    }

    public func saveSettings(_ settings: AppSettingsSnapshot) throws {
        try upsertJSON(table: "settings", idColumn: "key", id: "app", value: settings, includeUpdatedAt: false)
    }

    public func recordRuntimeCheck(_ result: RuntimeCheckResult, key: String) throws {
        var settings = try loadSettings()
        var checks = settings.runtimeChecks ?? [:]
        checks[key] = result
        settings.runtimeChecks = checks
        try saveSettings(settings)
        _ = try appendEvent(kind: "integration.runtime_test", message: result.ok ? "Runtime test succeeded." : "Runtime test requires attention.")
    }

    @discardableResult
    public func appendEvent(kind: String, jobID: String? = nil, message: String) throws -> ReviewEvent {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let now = Date()
        let sql = "INSERT INTO events (kind, job_id, message, timestamp) VALUES (?1, ?2, ?3, ?4);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, kind, -1, sqliteTransient)
        if let jobID {
            sqlite3_bind_text(s, 2, jobID, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(s, 2)
        }
        sqlite3_bind_text(s, 3, message, -1, sqliteTransient)
        sqlite3_bind_text(s, 4, ISO8601DateFormatter().string(from: now), -1, sqliteTransient)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
        let seq = sqlite3_last_insert_rowid(db)
        lastEventSeqCache = seq
        return ReviewEvent(eventSeq: seq, kind: kind, jobID: jobID, message: message, timestamp: now)
    }

    public func listEvents(sinceSeq: Int64) throws -> [ReviewEvent] {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "SELECT event_seq, kind, job_id, message, timestamp FROM events WHERE event_seq > ?1 ORDER BY event_seq ASC LIMIT 200;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_int64(s, 1, sinceSeq)
        let iso = ISO8601DateFormatter()
        var events: [ReviewEvent] = []
        while sqlite3_step(s) == SQLITE_ROW {
            let seq = sqlite3_column_int64(s, 0)
            let kind = String(cString: sqlite3_column_text(s, 1))
            let jobID: String? = sqlite3_column_type(s, 2) == SQLITE_NULL ? nil : String(cString: sqlite3_column_text(s, 2))
            let msg = String(cString: sqlite3_column_text(s, 3))
            let tsStr = String(cString: sqlite3_column_text(s, 4))
            events.append(ReviewEvent(eventSeq: seq, kind: kind, jobID: jobID, message: msg, timestamp: iso.date(from: tsStr) ?? Date()))
        }
        return events
    }

    public func lastEventSeq() -> Int64 { lastEventSeqCache }

    public func recordAudit(action: String, target: String, detail: String) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "INSERT INTO audit_log (action, target, detail, timestamp) VALUES (?1, ?2, ?3, ?4);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, action, -1, sqliteTransient)
        sqlite3_bind_text(s, 2, target, -1, sqliteTransient)
        sqlite3_bind_text(s, 3, detail, -1, sqliteTransient)
        sqlite3_bind_text(s, 4, ISO8601DateFormatter().string(from: Date()), -1, sqliteTransient)
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func vacuumSecure() throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        try Self.exec(db: db, sql: "VACUUM;")
        try Self.exec(db: db, sql: "PRAGMA wal_checkpoint(TRUNCATE);")
    }

    // MARK: - Generic Helpers

    private func upsertJSON<T: Encodable>(table: String, idColumn: String, id: String, value: T, includeUpdatedAt: Bool) throws {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let data = try RPCCodec.encode(value)
        let sql: String
        if includeUpdatedAt {
            sql = """
                INSERT INTO \(table) (\(idColumn), json_payload, updated_at) VALUES (?1, ?2, ?3)
                ON CONFLICT(\(idColumn)) DO UPDATE SET json_payload = excluded.json_payload, updated_at = excluded.updated_at;
                """
        } else {
            sql = """
                INSERT INTO \(table) (\(idColumn), json_payload) VALUES (?1, ?2)
                ON CONFLICT(\(idColumn)) DO UPDATE SET json_payload = excluded.json_payload;
                """
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, id, -1, sqliteTransient)
        Self.bindBlob(stmt: s, index: 2, data: data)
        if includeUpdatedAt {
            sqlite3_bind_text(s, 3, ISO8601DateFormatter().string(from: Date()), -1, sqliteTransient)
        }
        guard sqlite3_step(s) == SQLITE_DONE else {
            throw SQLiteError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func getJSON<T: Decodable>(table: String, idColumn: String, id: String, as type: T.Type) throws -> T? {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "SELECT json_payload FROM \(table) WHERE \(idColumn) = ?1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        sqlite3_bind_text(s, 1, id, -1, sqliteTransient)
        if sqlite3_step(s) == SQLITE_ROW, let blob = Self.readBlob(stmt: s, index: 0) {
            return try RPCCodec.decode(type, from: blob)
        }
        return nil
    }

    private func listJSON<T: Decodable>(table: String, as type: T.Type, orderBy: String) throws -> [T] {
        guard let db else { throw SQLiteError.openFailed("Database is closed") }
        let sql = "SELECT json_payload FROM \(table) ORDER BY \(orderBy);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        var items: [T] = []
        while sqlite3_step(s) == SQLITE_ROW {
            if let blob = Self.readBlob(stmt: s, index: 0) {
                items.append(try RPCCodec.decode(type, from: blob))
            }
        }
        return items
    }

    private static func exec(db: OpaquePointer, sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            sqlite3_free(errMsg)
            throw SQLiteError.execFailed(msg)
        }
    }

    private static func queryInt64(db: OpaquePointer, sql: String) throws -> Int64 {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let s = stmt else {
            throw SQLiteError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(s) }
        if sqlite3_step(s) == SQLITE_ROW {
            return sqlite3_column_int64(s, 0)
        }
        return 0
    }

    private static func bindBlob(stmt: OpaquePointer, index: Int32, data: Data) {
        _ = data.withUnsafeBytes { raw in
            sqlite3_bind_blob(stmt, index, raw.baseAddress, Int32(raw.count), sqliteTransient)
        }
    }

    private static func readBlob(stmt: OpaquePointer, index: Int32) -> Data? {
        guard let ptr = sqlite3_column_blob(stmt, index) else { return nil }
        let len = Int(sqlite3_column_bytes(stmt, index))
        return Data(bytes: ptr, count: len)
    }
}
