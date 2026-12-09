import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class HistoryStore: @unchecked Sendable {
    public let dbPath: String
    private let lock = NSLock()

    public init(dbPath: String? = nil) {
        if let dbPath {
            self.dbPath = dbPath
        } else {
            let appSupport = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/DiskLens", isDirectory: true)
            try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
            self.dbPath = appSupport.appendingPathComponent("history.sqlite").path
        }
        initializeSchema()
    }

    private func openDB() -> OpaquePointer? {
        let parent = URL(fileURLWithPath: dbPath).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        var db: OpaquePointer?
        if sqlite3_open(dbPath, &db) != SQLITE_OK {
            if let db { sqlite3_close(db) }
            return nil
        }
        sqlite3_exec(db, "PRAGMA foreign_keys = ON; PRAGMA synchronous = NORMAL;", nil, nil, nil)
        return db
    }

    private func initializeSchema() {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }

        let sql = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS snapshots (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            root_path TEXT NOT NULL,
            created_at REAL NOT NULL,
            total_physical_bytes INTEGER NOT NULL,
            total_logical_bytes INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS dir_entries (
            snapshot_id INTEGER NOT NULL,
            path TEXT NOT NULL,
            name TEXT NOT NULL,
            physical_bytes INTEGER NOT NULL,
            depth INTEGER NOT NULL,
            safety_tier TEXT,
            rule_name TEXT,
            FOREIGN KEY(snapshot_id) REFERENCES snapshots(id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_snapshots_root_time ON snapshots(root_path, created_at);
        CREATE INDEX IF NOT EXISTS idx_dir_entries_snap ON dir_entries(snapshot_id);
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    public func recordSnapshot(
        from scanResult: ScanResult,
        at timestamp: Date = Date(),
        maxDepth: Int = 4,
        minBytesThreshold: Int64 = 0
    ) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }

        sqlite3_exec(db, "BEGIN TRANSACTION;", nil, nil, nil)

        var insertSnapStmt: OpaquePointer?
        let snapSQL = "INSERT INTO snapshots (root_path, created_at, total_physical_bytes, total_logical_bytes) VALUES (?, ?, ?, ?);"
        guard sqlite3_prepare_v2(db, snapSQL, -1, &insertSnapStmt, nil) == SQLITE_OK else {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            return
        }
        sqlite3_bind_text(insertSnapStmt, 1, scanResult.summary.rootPath, -1, SQLITE_TRANSIENT)
        sqlite3_bind_double(insertSnapStmt, 2, timestamp.timeIntervalSince1970)
        sqlite3_bind_int64(insertSnapStmt, 3, scanResult.summary.totalPhysicalBytes)
        sqlite3_bind_int64(insertSnapStmt, 4, scanResult.summary.totalLogicalBytes)

        guard sqlite3_step(insertSnapStmt) == SQLITE_DONE else {
            sqlite3_finalize(insertSnapStmt)
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            return
        }
        sqlite3_finalize(insertSnapStmt)

        let snapshotId = sqlite3_last_insert_rowid(db)

        var entryStmt: OpaquePointer?
        let entrySQL = "INSERT INTO dir_entries (snapshot_id, path, name, physical_bytes, depth, safety_tier, rule_name) VALUES (?, ?, ?, ?, ?, ?, ?);"
        if sqlite3_prepare_v2(db, entrySQL, -1, &entryStmt, nil) == SQLITE_OK {
            func insertNode(_ node: FileNode, depth: Int) {
                guard node.isDirectory && depth <= maxDepth else { return }
                if depth > 0 && node.physicalBytes >= minBytesThreshold {
                    sqlite3_reset(entryStmt)
                    sqlite3_bind_int64(entryStmt, 1, snapshotId)
                    sqlite3_bind_text(entryStmt, 2, node.path, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(entryStmt, 3, node.name, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_int64(entryStmt, 4, node.physicalBytes)
                    sqlite3_bind_int(entryStmt, 5, Int32(depth))
                    if let tier = node.safetyTier?.rawValue {
                        sqlite3_bind_text(entryStmt, 6, tier, -1, SQLITE_TRANSIENT)
                    } else {
                        sqlite3_bind_null(entryStmt, 6)
                    }
                    if let ruleName = node.ruleName {
                        sqlite3_bind_text(entryStmt, 7, ruleName, -1, SQLITE_TRANSIENT)
                    } else {
                        sqlite3_bind_null(entryStmt, 7)
                    }
                    sqlite3_step(entryStmt)
                }
                for child in node.children where child.isDirectory {
                    insertNode(child, depth: depth + 1)
                }
            }
            insertNode(scanResult.rootNode, depth: 0)
            sqlite3_finalize(entryStmt)
        }

        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }

    public func pruneOlderThan(days: Int = 90, referenceDate: Date = Date()) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }

        let cutoff = referenceDate.timeIntervalSince1970 - TimeInterval(days * 86400)
        var stmt: OpaquePointer?
        let sql = "DELETE FROM snapshots WHERE created_at < ?;"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_double(stmt, 1, cutoff)
            sqlite3_step(stmt)
            sqlite3_finalize(stmt)
        }
        sqlite3_exec(db, "DELETE FROM dir_entries WHERE snapshot_id NOT IN (SELECT id FROM snapshots);", nil, nil, nil)
    }

    public func computeDiff(
        rootPath: String,
        window: String = "7d",
        limit: Int = 50,
        referenceDate: Date = Date()
    ) -> GrowthDiffReport {
        lock.lock()
        defer { lock.unlock() }
        let standardizedRoot = URL(fileURLWithPath: rootPath).standardizedFileURL.path
        let windowSeconds = Self.secondsForWindow(window)
        let dbSize = Self.fileSize(at: dbPath)

        guard let db = openDB() else {
            return GrowthDiffReport(window: window, rootPath: standardizedRoot, fromTimestamp: nil, toTimestamp: nil, totalDeltaBytes: 0, entries: [], snapshotCount: 0, dbSizeBytes: dbSize)
        }
        defer { sqlite3_close(db) }

        let count = snapshotCount(db: db, rootPath: standardizedRoot)
        guard let latest = fetchLatestSnapshot(db: db, rootPath: standardizedRoot) else {
            return GrowthDiffReport(window: window, rootPath: standardizedRoot, fromTimestamp: nil, toTimestamp: nil, totalDeltaBytes: 0, entries: [], snapshotCount: count, dbSizeBytes: dbSize)
        }

        let targetTime = referenceDate.timeIntervalSince1970 - windowSeconds
        guard let baseline = fetchBaselineSnapshot(db: db, rootPath: standardizedRoot, targetTime: targetTime, excludeId: latest.id) else {
            return GrowthDiffReport(window: window, rootPath: standardizedRoot, fromTimestamp: latest.createdAt, toTimestamp: latest.createdAt, totalDeltaBytes: 0, entries: [], snapshotCount: count, dbSizeBytes: dbSize)
        }

        let currentEntries = fetchDirEntries(db: db, snapshotId: latest.id)
        let previousEntries = fetchDirEntries(db: db, snapshotId: baseline.id)

        var prevMap: [String: (name: String, bytes: Int64)] = [:]
        for p in previousEntries {
            prevMap[p.path] = (p.name, p.bytes)
        }

        var allPaths = Set<String>()
        for c in currentEntries { allPaths.insert(c.path) }
        for p in previousEntries { allPaths.insert(p.path) }

        var currMap: [String: (name: String, bytes: Int64, tier: SafetyTier?, ruleName: String?)] = [:]
        for c in currentEntries {
            currMap[c.path] = (c.name, c.bytes, c.tier, c.ruleName)
        }

        var diffEntries: [GrowthDiffEntry] = []
        for path in allPaths {
            let curr = currMap[path]
            let prev = prevMap[path]
            let currentBytes = curr?.bytes ?? 0
            let previousBytes = prev?.bytes ?? 0
            let delta = currentBytes - previousBytes
            if delta == 0 { continue }

            let pct: Double
            if previousBytes > 0 {
                pct = (Double(delta) / Double(previousBytes)) * 100.0
            } else {
                pct = delta > 0 ? 100.0 : -100.0
            }

            let name = curr?.name ?? prev?.name ?? URL(fileURLWithPath: path).lastPathComponent
            diffEntries.append(
                GrowthDiffEntry(
                    path: path,
                    name: name,
                    previousBytes: previousBytes,
                    currentBytes: currentBytes,
                    deltaBytes: delta,
                    percentChange: (pct * 10).rounded() / 10,
                    safetyTier: curr?.tier,
                    ruleName: curr?.ruleName
                )
            )
        }

        diffEntries.sort { $0.deltaBytes > $1.deltaBytes }
        let limited = Array(diffEntries.prefix(limit))

        return GrowthDiffReport(
            window: window,
            rootPath: standardizedRoot,
            fromTimestamp: baseline.createdAt,
            toTimestamp: latest.createdAt,
            totalDeltaBytes: latest.totalPhysicalBytes - baseline.totalPhysicalBytes,
            entries: limited,
            snapshotCount: count,
            dbSizeBytes: dbSize
        )
    }

    public func databaseSizeBytes() -> Int64 {
        Self.fileSize(at: dbPath)
    }

    private static func fileSize(at path: String) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.size] as? Int64) ?? 0
    }

    private static func secondsForWindow(_ window: String) -> TimeInterval {
        switch window.lowercased() {
        case "24h": return 86400
        case "7d": return 7 * 86400
        case "30d": return 30 * 86400
        case "90d": return 90 * 86400
        default: return 7 * 86400
        }
    }

    private struct SnapRow {
        let id: Int64
        let createdAt: TimeInterval
        let totalPhysicalBytes: Int64
    }

    private func snapshotCount(db: OpaquePointer, rootPath: String) -> Int {
        var stmt: OpaquePointer?
        let sql = "SELECT COUNT(*) FROM snapshots WHERE root_path = ?;"
        var count = 0
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, rootPath, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = Int(sqlite3_column_int64(stmt, 0))
            }
            sqlite3_finalize(stmt)
        }
        return count
    }

    private func fetchLatestSnapshot(db: OpaquePointer, rootPath: String) -> SnapRow? {
        var stmt: OpaquePointer?
        let sql = "SELECT id, created_at, total_physical_bytes FROM snapshots WHERE root_path = ? ORDER BY created_at DESC LIMIT 1;"
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, rootPath, -1, SQLITE_TRANSIENT)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return SnapRow(
                id: sqlite3_column_int64(stmt, 0),
                createdAt: sqlite3_column_double(stmt, 1),
                totalPhysicalBytes: sqlite3_column_int64(stmt, 2)
            )
        }
        return nil
    }

    private func fetchBaselineSnapshot(db: OpaquePointer, rootPath: String, targetTime: TimeInterval, excludeId: Int64) -> SnapRow? {
        // Prefer the snapshot closest to targetTime at or before targetTime; if none older, pick the earliest available snapshot != excludeId
        var stmt: OpaquePointer?
        let sqlOlder = "SELECT id, created_at, total_physical_bytes FROM snapshots WHERE root_path = ? AND id != ? AND created_at <= ? ORDER BY created_at DESC LIMIT 1;"
        if sqlite3_prepare_v2(db, sqlOlder, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, rootPath, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 2, excludeId)
            sqlite3_bind_double(stmt, 3, targetTime)
            if sqlite3_step(stmt) == SQLITE_ROW {
                let row = SnapRow(
                    id: sqlite3_column_int64(stmt, 0),
                    createdAt: sqlite3_column_double(stmt, 1),
                    totalPhysicalBytes: sqlite3_column_int64(stmt, 2)
                )
                sqlite3_finalize(stmt)
                return row
            }
            sqlite3_finalize(stmt)
        }

        let sqlEarliest = "SELECT id, created_at, total_physical_bytes FROM snapshots WHERE root_path = ? AND id != ? ORDER BY created_at ASC LIMIT 1;"
        if sqlite3_prepare_v2(db, sqlEarliest, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, rootPath, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int64(stmt, 2, excludeId)
            if sqlite3_step(stmt) == SQLITE_ROW {
                let row = SnapRow(
                    id: sqlite3_column_int64(stmt, 0),
                    createdAt: sqlite3_column_double(stmt, 1),
                    totalPhysicalBytes: sqlite3_column_int64(stmt, 2)
                )
                sqlite3_finalize(stmt)
                return row
            }
            sqlite3_finalize(stmt)
        }
        return nil
    }

    private struct DirRow {
        let path: String
        let name: String
        let bytes: Int64
        let tier: SafetyTier?
        let ruleName: String?
    }

    private func fetchDirEntries(db: OpaquePointer, snapshotId: Int64) -> [DirRow] {
        var stmt: OpaquePointer?
        let sql = "SELECT path, name, physical_bytes, safety_tier, rule_name FROM dir_entries WHERE snapshot_id = ?;"
        var rows: [DirRow] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_int64(stmt, 1, snapshotId)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let path = String(cString: sqlite3_column_text(stmt, 0))
                let name = String(cString: sqlite3_column_text(stmt, 1))
                let bytes = sqlite3_column_int64(stmt, 2)
                let tierStr = sqlite3_column_text(stmt, 3).map { String(cString: $0) }
                let ruleName = sqlite3_column_text(stmt, 4).map { String(cString: $0) }
                rows.append(DirRow(
                    path: path,
                    name: name,
                    bytes: bytes,
                    tier: tierStr.flatMap { SafetyTier(rawValue: $0) },
                    ruleName: ruleName
                ))
            }
            sqlite3_finalize(stmt)
        }
        return rows
    }
}
