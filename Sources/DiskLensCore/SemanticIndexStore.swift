import Foundation
import SQLite3
import NaturalLanguage
import Accelerate
import Darwin

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class OnDeviceEmbedder: @unchecked Sendable {
    static let shared = OnDeviceEmbedder()

    private let lock = NSLock()
    private var loaded = false
    private var sentenceModel: NLEmbedding?

    private func getModel() -> NLEmbedding? {
        lock.lock()
        defer { lock.unlock() }
        if !loaded {
            sentenceModel = NLEmbedding.sentenceEmbedding(for: .english)
            loaded = true
        }
        return sentenceModel
    }

    func embed(_ text: String) -> [Float]? {
        guard let model = getModel() else { return nil }
        let cleaned = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        let sample = String(cleaned.prefix(1200))
        lock.lock()
        let direct = model.vector(for: sample)
        lock.unlock()

        if let direct, !direct.isEmpty {
            return normalize(direct.map { Float($0) })
        }

        // Fallback: average shorter sentence chunks if full sample failed
        let words = sample.split(separator: " ")
        guard !words.isEmpty else { return nil }
        let dim = model.dimension
        var accum = [Float](repeating: 0, count: dim)
        var count = 0

        var start = 0
        while start < words.count && count < 6 {
            let end = min(words.count, start + 32)
            let chunk = words[start..<end].joined(separator: " ")
            lock.lock()
            let vec = model.vector(for: chunk)
            lock.unlock()
            if let vec, vec.count == dim {
                for i in 0..<dim {
                    accum[i] += Float(vec[i])
                }
                count += 1
            }
            start = end
        }

        guard count > 0 else { return nil }
        return normalize(accum)
    }

    private func normalize(_ vector: [Float]) -> [Float]? {
        guard !vector.isEmpty else { return nil }
        var sumSq: Float = 0
        vDSP_svesq(vector, 1, &sumSq, vDSP_Length(vector.count))
        let norm = sqrtf(sumSq)
        guard norm > 1e-6 else { return nil }
        var divisor = norm
        var out = [Float](repeating: 0, count: vector.count)
        vDSP_vsdiv(vector, 1, &divisor, &out, 1, vDSP_Length(vector.count))
        return out
    }

    static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        vDSP_dotpr(a, 1, b, 1, &dot, vDSP_Length(a.count))
        return dot
    }

    static func encode(_ vector: [Float]) -> Data {
        vector.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func decode(_ data: Data) -> [Float] {
        let count = data.count / MemoryLayout<Float>.size
        guard count > 0 else { return [] }
        return data.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Float.self)
            return Array(ptr.prefix(count))
        }
    }
}

public final class SemanticIndexStore: @unchecked Sendable {
    public let dbPath: String
    private let lock = NSLock()

    private static let skipDirectoryNames: Set<String> = [
        ".git", "node_modules", ".build", "DerivedData", ".Trash", "Caches",
        ".Spotlight-V100", ".fseventsd", ".vol", "Pods", "__pycache__", ".venv", "venv"
    ]

    public init(dbPath: String? = nil) {
        if let dbPath {
            self.dbPath = dbPath
        } else {
            let appSupport = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/DiskLens", isDirectory: true)
            try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
            self.dbPath = appSupport.appendingPathComponent("semantic-index.sqlite").path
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
        CREATE TABLE IF NOT EXISTS indexed_files (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            path TEXT UNIQUE NOT NULL,
            name TEXT NOT NULL,
            directory TEXT NOT NULL,
            mtime REAL NOT NULL,
            size INTEGER NOT NULL,
            extraction_kind TEXT NOT NULL,
            used_ocr INTEGER NOT NULL DEFAULT 0,
            preview_snippet TEXT,
            embedding BLOB,
            indexed_at REAL NOT NULL
        );
        CREATE VIRTUAL TABLE IF NOT EXISTS files_fts USING fts5(
            name,
            path,
            content,
            tokenize='porter unicode61'
        );
        CREATE TABLE IF NOT EXISTS indexed_roots (
            root_path TEXT PRIMARY KEY,
            last_indexed_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_indexed_files_dir ON indexed_files(directory);
        CREATE INDEX IF NOT EXISTS idx_indexed_files_path ON indexed_files(path);
        """
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    // MARK: - Indexing

    public func indexDirectory(
        rootPath: String,
        enableOCR: Bool = true,
        maxFiles: Int = 4000,
        onProgress: (@Sendable (SemanticIndexProgress) -> Void)? = nil
    ) -> SemanticIndexProgress {
        let start = DispatchTime.now()
        let standardizedRoot = URL(fileURLWithPath: rootPath).standardizedFileURL.path

        var rootStat = stat()
        guard lstat(standardizedRoot, &rootStat) == 0, (rootStat.st_mode & S_IFMT) == S_IFDIR else {
            return SemanticIndexProgress(
                rootPath: standardizedRoot,
                scannedFiles: 0,
                indexedFiles: 0,
                skippedUnchanged: 0,
                ocrFiles: 0,
                currentFile: nil,
                isComplete: true,
                durationMs: 1
            )
        }
        let rootDev = rootStat.st_dev

        // Snapshot existing metadata under this root for incremental skipping
        let existingMeta = fetchExistingMetadata(underRoot: standardizedRoot)
        var seenPaths = Set<String>()

        var candidates: [(path: String, name: String, directory: String, mtime: TimeInterval, size: Int64)] = []
        candidates.reserveCapacity(min(maxFiles, 1024))

        func walk(_ dirPath: String, depth: Int) {
            if depth > 10 || candidates.count >= maxFiles { return }
            guard let entries = FastFileSystem.readDirectoryBulk(at: dirPath) else { return }

            for entry in entries {
                if candidates.count >= maxFiles { break }
                if entry.name.hasPrefix(".") { continue }

                let childPath = dirPath == "/" ? "/\(entry.name)" : "\(dirPath)/\(entry.name)"
                if entry.isDirectory {
                    if Self.skipDirectoryNames.contains(entry.name)
                        || entry.name.hasSuffix(".app")
                        || entry.name.hasSuffix(".xcodeproj")
                        || entry.name.hasSuffix(".xcworkspace")
                        || entry.name.hasSuffix(".photoslibrary") {
                        continue
                    }
                    var cst = stat()
                    if lstat(childPath, &cst) == 0 && cst.st_dev == rootDev {
                        walk(childPath, depth: depth + 1)
                    }
                } else if entry.isRegularFile {
                    guard DocumentTextExtractor.isSupportedFile(path: childPath, enableOCR: enableOCR) else { continue }
                    // Skip giant media/log files (> 40 MB) during content extraction
                    guard entry.totalSize <= 40_000_000 else { continue }
                    candidates.append((
                        path: childPath,
                        name: entry.name,
                        directory: dirPath,
                        mtime: entry.mtime,
                        size: entry.totalSize
                    ))
                }
            }
        }

        walk(standardizedRoot, depth: 0)

        var scanned = 0
        var indexed = 0
        var skipped = 0
        var ocrCount = 0

        struct PendingUpsert {
            let path: String
            let name: String
            let directory: String
            let mtime: TimeInterval
            let size: Int64
            let kind: String
            let usedOCR: Bool
            let snippet: String
            let content: String
            let embeddingData: Data?
        }

        var batch: [PendingUpsert] = []
        batch.reserveCapacity(32)

        for item in candidates {
            scanned += 1
            seenPaths.insert(item.path)

            if let prev = existingMeta[item.path],
               abs(prev.mtime - item.mtime) < 0.001,
               prev.size == item.size {
                skipped += 1
                continue
            }

            guard let extracted = DocumentTextExtractor.extract(fromPath: item.path, enableOCR: enableOCR) else {
                continue
            }

            if extracted.usedOCR {
                ocrCount += 1
            }

            let snippet = Self.makePreviewSnippet(from: extracted.text)
            let embedInput = "\(item.name). \(extracted.text.prefix(1000))"
            let vector = OnDeviceEmbedder.shared.embed(embedInput)
            let embedData = vector.map { OnDeviceEmbedder.encode($0) }

            batch.append(PendingUpsert(
                path: item.path,
                name: item.name,
                directory: item.directory,
                mtime: item.mtime,
                size: item.size,
                kind: extracted.kind,
                usedOCR: extracted.usedOCR,
                snippet: snippet,
                content: extracted.text,
                embeddingData: embedData
            ))
            indexed += 1

            if batch.count >= 25 {
                flushBatch(batch.map {
                    (
                        path: $0.path,
                        name: $0.name,
                        directory: $0.directory,
                        mtime: $0.mtime,
                        size: $0.size,
                        kind: $0.kind,
                        usedOCR: $0.usedOCR,
                        snippet: $0.snippet,
                        content: $0.content,
                        embeddingData: $0.embeddingData
                    )
                })
                batch.removeAll(keepingCapacity: true)

                if let onProgress {
                    let nowMs = max(1, Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))
                    onProgress(SemanticIndexProgress(
                        rootPath: standardizedRoot,
                        scannedFiles: scanned,
                        indexedFiles: indexed,
                        skippedUnchanged: skipped,
                        ocrFiles: ocrCount,
                        currentFile: item.name,
                        isComplete: false,
                        durationMs: nowMs
                    ))
                }
            }
        }

        if !batch.isEmpty {
            flushBatch(batch.map {
                (
                    path: $0.path,
                    name: $0.name,
                    directory: $0.directory,
                    mtime: $0.mtime,
                    size: $0.size,
                    kind: $0.kind,
                    usedOCR: $0.usedOCR,
                    snippet: $0.snippet,
                    content: $0.content,
                    embeddingData: $0.embeddingData
                )
            })
        }

        pruneDeleted(underRoot: standardizedRoot, existingPaths: existingMeta.keys, seenPaths: seenPaths)
        recordRoot(standardizedRoot)

        let end = DispatchTime.now()
        let durationMs = max(1, Int((end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))
        let finalProgress = SemanticIndexProgress(
            rootPath: standardizedRoot,
            scannedFiles: scanned,
            indexedFiles: indexed,
            skippedUnchanged: skipped,
            ocrFiles: ocrCount,
            currentFile: nil,
            isComplete: true,
            durationMs: durationMs
        )
        onProgress?(finalProgress)
        return finalProgress
    }

    // MARK: - Search (FTS5 + Vector Cosine Fusion)

    public func search(
        query: String,
        terms: [String],
        scopePath: String? = nil,
        kindFilter: String? = nil,
        extFilter: String? = nil,
        minSizeBytes: Int64? = nil,
        limit: Int = 50
    ) -> [SemanticSearchHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || kindFilter != nil || extFilter != nil || minSizeBytes != nil else {
            return []
        }

        let normalizedScope = scopePath.map { URL(fileURLWithPath: $0).standardizedFileURL.path }

        var ftsHits: [String: (row: IndexedRowMeta, bm25: Double, snippet: String?)] = [:]
        if !terms.isEmpty {
            ftsHits = runFTSSearch(terms: terms, scopePath: normalizedScope, minSizeBytes: minSizeBytes, limit: max(60, limit * 2))
        }

        var vectorHits: [String: (row: IndexedRowMeta, cosine: Double)] = [:]
        let vectorQueryText = terms.isEmpty ? trimmed : terms.joined(separator: " ")
        if !vectorQueryText.isEmpty, let queryVec = OnDeviceEmbedder.shared.embed(vectorQueryText) {
            vectorHits = runVectorSearch(
                queryVector: queryVec,
                scopePath: normalizedScope,
                minSizeBytes: minSizeBytes,
                limit: max(60, limit * 2)
            )
        }

        let allPaths = Set(ftsHits.keys).union(vectorHits.keys)
        guard !allPaths.isEmpty else { return [] }

        var results: [SemanticSearchHit] = []
        results.reserveCapacity(allPaths.count)

        for path in allPaths {
            let fts = ftsHits[path]
            let vec = vectorHits[path]
            guard let row = fts?.row ?? vec?.row else { continue }

            if !Self.matchesFilters(name: row.name, kindFilter: kindFilter, extFilter: extFilter) {
                continue
            }

            let ftsScore: Double
            if let rawBM25 = fts?.bm25 {
                // SQLite bm25() is negative where more negative = better match
                ftsScore = min(1.0, max(0.15, (-rawBM25) / 10.0 + 0.35))
            } else {
                ftsScore = 0
            }

            let semScore = vec?.cosine ?? 0
            let combined = (ftsScore * 65.0) + (semScore * 45.0)

            let reason: String
            if fts != nil {
                if row.usedOCR {
                    reason = "OCR Text"
                } else if row.kind == "pdf" {
                    reason = "PDF Text"
                } else {
                    reason = "Full Text"
                }
            } else {
                reason = "Semantic"
            }

            let snippet = (fts?.snippet?.isEmpty == false ? fts?.snippet : nil) ?? row.previewSnippet

            results.append(SemanticSearchHit(
                path: row.path,
                name: row.name,
                directory: row.directory,
                extractionKind: row.kind,
                snippet: snippet,
                ftsScore: ftsScore,
                semanticScore: semScore,
                combinedScore: combined,
                matchReason: reason,
                mtime: row.mtime,
                size: row.size
            ))
        }

        results.sort {
            if $0.combinedScore != $1.combinedScore {
                return $0.combinedScore > $1.combinedScore
            }
            return $0.mtime > $1.mtime
        }

        return Array(results.prefix(limit))
    }

    // MARK: - Stats & Maintenance

    public func stats() -> SemanticIndexStats {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else {
            return SemanticIndexStats(
                dbPath: dbPath,
                indexedFileCount: 0,
                ocrFileCount: 0,
                vectorCount: 0,
                totalIndexedBytes: 0,
                lastIndexedAt: nil,
                indexedRoots: []
            )
        }
        defer { sqlite3_close(db) }

        var count = 0
        var ocrCount = 0
        var vecCount = 0
        var totalBytes: Int64 = 0
        var lastAt: TimeInterval?

        let sql = """
        SELECT COUNT(*),
               COALESCE(SUM(used_ocr), 0),
               COALESCE(SUM(CASE WHEN embedding IS NOT NULL THEN 1 ELSE 0 END), 0),
               COALESCE(SUM(size), 0),
               MAX(indexed_at)
        FROM indexed_files;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                count = Int(sqlite3_column_int64(stmt, 0))
                ocrCount = Int(sqlite3_column_int64(stmt, 1))
                vecCount = Int(sqlite3_column_int64(stmt, 2))
                totalBytes = sqlite3_column_int64(stmt, 3)
                if sqlite3_column_type(stmt, 4) != SQLITE_NULL {
                    lastAt = sqlite3_column_double(stmt, 4)
                }
            }
        }

        var roots: [String] = []
        var rootStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT root_path FROM indexed_roots ORDER BY last_indexed_at DESC;", -1, &rootStmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(rootStmt) }
            while sqlite3_step(rootStmt) == SQLITE_ROW {
                if let ptr = sqlite3_column_text(rootStmt, 0) {
                    roots.append(String(cString: ptr))
                }
            }
        }

        return SemanticIndexStats(
            dbPath: dbPath,
            indexedFileCount: count,
            ocrFileCount: ocrCount,
            vectorCount: vecCount,
            totalIndexedBytes: totalBytes,
            lastIndexedAt: lastAt,
            indexedRoots: roots
        )
    }

    public func clearIndex() {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }
        sqlite3_exec(db, "DELETE FROM files_fts; DELETE FROM indexed_files; DELETE FROM indexed_roots;", nil, nil, nil)
    }

    // MARK: - Private SQLite Helpers

    private struct IndexedRowMeta {
        let id: Int64
        let path: String
        let name: String
        let directory: String
        let mtime: TimeInterval
        let size: Int64
        let kind: String
        let usedOCR: Bool
        let previewSnippet: String?
    }

    private func fetchExistingMetadata(underRoot root: String) -> [String: (mtime: TimeInterval, size: Int64)] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return [:] }
        defer { sqlite3_close(db) }

        let prefix = root == "/" ? "/" : root + "/"
        let sql = "SELECT path, mtime, size FROM indexed_files WHERE path = ? OR path LIKE ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, root, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, prefix + "%", -1, SQLITE_TRANSIENT)

        var map: [String: (mtime: TimeInterval, size: Int64)] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let ptr = sqlite3_column_text(stmt, 0) else { continue }
            let p = String(cString: ptr)
            let mtime = sqlite3_column_double(stmt, 1)
            let size = sqlite3_column_int64(stmt, 2)
            map[p] = (mtime, size)
        }
        return map
    }

    private func flushBatch(
        _ rows: [(
            path: String,
            name: String,
            directory: String,
            mtime: TimeInterval,
            size: Int64,
            kind: String,
            usedOCR: Bool,
            snippet: String,
            content: String,
            embeddingData: Data?
        )]
    ) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }

        sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)

        let now = Date().timeIntervalSince1970
        let findSql = "SELECT id FROM indexed_files WHERE path = ?;"
        let insertFileSql = """
        INSERT INTO indexed_files(path, name, directory, mtime, size, extraction_kind, used_ocr, preview_snippet, embedding, indexed_at)
        VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        let updateFileSql = """
        UPDATE indexed_files
        SET name = ?, directory = ?, mtime = ?, size = ?, extraction_kind = ?, used_ocr = ?, preview_snippet = ?, embedding = ?, indexed_at = ?
        WHERE id = ?;
        """
        let deleteFtsSql = "DELETE FROM files_fts WHERE rowid = ?;"
        let insertFtsSql = "INSERT INTO files_fts(rowid, name, path, content) VALUES(?, ?, ?, ?);"

        var findStmt: OpaquePointer?
        var insStmt: OpaquePointer?
        var updStmt: OpaquePointer?
        var delFtsStmt: OpaquePointer?
        var insFtsStmt: OpaquePointer?

        sqlite3_prepare_v2(db, findSql, -1, &findStmt, nil)
        sqlite3_prepare_v2(db, insertFileSql, -1, &insStmt, nil)
        sqlite3_prepare_v2(db, updateFileSql, -1, &updStmt, nil)
        sqlite3_prepare_v2(db, deleteFtsSql, -1, &delFtsStmt, nil)
        sqlite3_prepare_v2(db, insertFtsSql, -1, &insFtsStmt, nil)

        defer {
            if let findStmt { sqlite3_finalize(findStmt) }
            if let insStmt { sqlite3_finalize(insStmt) }
            if let updStmt { sqlite3_finalize(updStmt) }
            if let delFtsStmt { sqlite3_finalize(delFtsStmt) }
            if let insFtsStmt { sqlite3_finalize(insFtsStmt) }
        }

        for row in rows {
            var existingId: Int64?
            if let findStmt {
                sqlite3_reset(findStmt)
                sqlite3_clear_bindings(findStmt)
                sqlite3_bind_text(findStmt, 1, row.path, -1, SQLITE_TRANSIENT)
                if sqlite3_step(findStmt) == SQLITE_ROW {
                    existingId = sqlite3_column_int64(findStmt, 0)
                }
            }

            let rowId: Int64
            if let id = existingId, let updStmt {
                sqlite3_reset(updStmt)
                sqlite3_clear_bindings(updStmt)
                sqlite3_bind_text(updStmt, 1, row.name, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(updStmt, 2, row.directory, -1, SQLITE_TRANSIENT)
                sqlite3_bind_double(updStmt, 3, row.mtime)
                sqlite3_bind_int64(updStmt, 4, row.size)
                sqlite3_bind_text(updStmt, 5, row.kind, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int(updStmt, 6, row.usedOCR ? 1 : 0)
                sqlite3_bind_text(updStmt, 7, row.snippet, -1, SQLITE_TRANSIENT)
                if let emb = row.embeddingData {
                    _ = emb.withUnsafeBytes { ptr in
                        sqlite3_bind_blob(updStmt, 8, ptr.baseAddress, Int32(emb.count), SQLITE_TRANSIENT)
                    }
                } else {
                    sqlite3_bind_null(updStmt, 8)
                }
                sqlite3_bind_double(updStmt, 9, now)
                sqlite3_bind_int64(updStmt, 10, id)
                sqlite3_step(updStmt)
                rowId = id

                if let delFtsStmt {
                    sqlite3_reset(delFtsStmt)
                    sqlite3_bind_int64(delFtsStmt, 1, id)
                    sqlite3_step(delFtsStmt)
                }
            } else if let insStmt {
                sqlite3_reset(insStmt)
                sqlite3_clear_bindings(insStmt)
                sqlite3_bind_text(insStmt, 1, row.path, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(insStmt, 2, row.name, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(insStmt, 3, row.directory, -1, SQLITE_TRANSIENT)
                sqlite3_bind_double(insStmt, 4, row.mtime)
                sqlite3_bind_int64(insStmt, 5, row.size)
                sqlite3_bind_text(insStmt, 6, row.kind, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int(insStmt, 7, row.usedOCR ? 1 : 0)
                sqlite3_bind_text(insStmt, 8, row.snippet, -1, SQLITE_TRANSIENT)
                if let emb = row.embeddingData {
                    _ = emb.withUnsafeBytes { ptr in
                        sqlite3_bind_blob(insStmt, 9, ptr.baseAddress, Int32(emb.count), SQLITE_TRANSIENT)
                    }
                } else {
                    sqlite3_bind_null(insStmt, 9)
                }
                sqlite3_bind_double(insStmt, 10, now)
                sqlite3_step(insStmt)
                rowId = sqlite3_last_insert_rowid(db)
            } else {
                continue
            }

            if let insFtsStmt {
                sqlite3_reset(insFtsStmt)
                sqlite3_clear_bindings(insFtsStmt)
                sqlite3_bind_int64(insFtsStmt, 1, rowId)
                sqlite3_bind_text(insFtsStmt, 2, row.name, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(insFtsStmt, 3, row.path, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(insFtsStmt, 4, row.content, -1, SQLITE_TRANSIENT)
                sqlite3_step(insFtsStmt)
            }
        }

        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }

    private func pruneDeleted<S: Sequence>(underRoot root: String, existingPaths: S, seenPaths: Set<String>) where S.Element == String {
        let toDelete = existingPaths.filter { !seenPaths.contains($0) }
        guard !toDelete.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }

        sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
        var selStmt: OpaquePointer?
        var delFtsStmt: OpaquePointer?
        var delFileStmt: OpaquePointer?
        sqlite3_prepare_v2(db, "SELECT id FROM indexed_files WHERE path = ?;", -1, &selStmt, nil)
        sqlite3_prepare_v2(db, "DELETE FROM files_fts WHERE rowid = ?;", -1, &delFtsStmt, nil)
        sqlite3_prepare_v2(db, "DELETE FROM indexed_files WHERE id = ?;", -1, &delFileStmt, nil)
        defer {
            if let selStmt { sqlite3_finalize(selStmt) }
            if let delFtsStmt { sqlite3_finalize(delFtsStmt) }
            if let delFileStmt { sqlite3_finalize(delFileStmt) }
        }

        for path in toDelete {
            guard let selStmt else { continue }
            sqlite3_reset(selStmt)
            sqlite3_bind_text(selStmt, 1, path, -1, SQLITE_TRANSIENT)
            if sqlite3_step(selStmt) == SQLITE_ROW {
                let id = sqlite3_column_int64(selStmt, 0)
                if let delFtsStmt {
                    sqlite3_reset(delFtsStmt)
                    sqlite3_bind_int64(delFtsStmt, 1, id)
                    sqlite3_step(delFtsStmt)
                }
                if let delFileStmt {
                    sqlite3_reset(delFileStmt)
                    sqlite3_bind_int64(delFileStmt, 1, id)
                    sqlite3_step(delFileStmt)
                }
            }
        }
        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }

    private func recordRoot(_ root: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return }
        defer { sqlite3_close(db) }
        let sql = """
        INSERT INTO indexed_roots(root_path, last_indexed_at) VALUES(?, ?)
        ON CONFLICT(root_path) DO UPDATE SET last_indexed_at = excluded.last_indexed_at;
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, root, -1, SQLITE_TRANSIENT)
            sqlite3_bind_double(stmt, 2, Date().timeIntervalSince1970)
            sqlite3_step(stmt)
        }
    }

    private func runFTSSearch(
        terms: [String],
        scopePath: String?,
        minSizeBytes: Int64?,
        limit: Int
    ) -> [String: (row: IndexedRowMeta, bm25: Double, snippet: String?)] {
        let tokens = terms.flatMap { Self.sanitizeFTSTokens($0) }
        guard !tokens.isEmpty else { return [:] }

        let andExpr = tokens.map { "\"\($0)\"*" }.joined(separator: " AND ")
        let firstPass = executeFTSQuery(ftsMatch: andExpr, scopePath: scopePath, minSizeBytes: minSizeBytes, limit: limit)
        if !firstPass.isEmpty || tokens.count <= 1 {
            return firstPass
        }

        let orExpr = tokens.map { "\"\($0)\"*" }.joined(separator: " OR ")
        return executeFTSQuery(ftsMatch: orExpr, scopePath: scopePath, minSizeBytes: minSizeBytes, limit: limit)
    }

    private func executeFTSQuery(
        ftsMatch: String,
        scopePath: String?,
        minSizeBytes: Int64?,
        limit: Int
    ) -> [String: (row: IndexedRowMeta, bm25: Double, snippet: String?)] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return [:] }
        defer { sqlite3_close(db) }

        var whereClauses = ["files_fts MATCH ?"]
        if scopePath != nil {
            whereClauses.append("(f.path = ? OR f.path LIKE ?)")
        }
        if minSizeBytes != nil {
            whereClauses.append("f.size >= ?")
        }

        let sql = """
        SELECT f.id, f.path, f.name, f.directory, f.mtime, f.size, f.extraction_kind, f.used_ocr, f.preview_snippet,
               bm25(files_fts) AS rank_score,
               snippet(files_fts, 2, '', '', '…', 20) AS hit_snippet
        FROM files_fts
        JOIN indexed_files f ON f.id = files_fts.rowid
        WHERE \(whereClauses.joined(separator: " AND "))
        ORDER BY rank_score
        LIMIT ?;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }

        var bindIdx: Int32 = 1
        sqlite3_bind_text(stmt, bindIdx, ftsMatch, -1, SQLITE_TRANSIENT); bindIdx += 1
        if let scopePath {
            let prefix = scopePath == "/" ? "/" : scopePath + "/"
            sqlite3_bind_text(stmt, bindIdx, scopePath, -1, SQLITE_TRANSIENT); bindIdx += 1
            sqlite3_bind_text(stmt, bindIdx, prefix + "%", -1, SQLITE_TRANSIENT); bindIdx += 1
        }
        if let minSizeBytes {
            sqlite3_bind_int64(stmt, bindIdx, minSizeBytes); bindIdx += 1
        }
        sqlite3_bind_int(stmt, bindIdx, Int32(limit))

        var out: [String: (row: IndexedRowMeta, bm25: Double, snippet: String?)] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let pathPtr = sqlite3_column_text(stmt, 1),
                  let namePtr = sqlite3_column_text(stmt, 2),
                  let dirPtr = sqlite3_column_text(stmt, 3),
                  let kindPtr = sqlite3_column_text(stmt, 6) else { continue }
            let preview = sqlite3_column_text(stmt, 8).map { String(cString: $0) }
            let bm25 = sqlite3_column_double(stmt, 9)
            let hitSnippet = sqlite3_column_text(stmt, 10).map { String(cString: $0) }

            let row = IndexedRowMeta(
                id: sqlite3_column_int64(stmt, 0),
                path: String(cString: pathPtr),
                name: String(cString: namePtr),
                directory: String(cString: dirPtr),
                mtime: sqlite3_column_double(stmt, 4),
                size: sqlite3_column_int64(stmt, 5),
                kind: String(cString: kindPtr),
                usedOCR: sqlite3_column_int(stmt, 7) != 0,
                previewSnippet: preview
            )
            out[row.path] = (row, bm25, hitSnippet)
        }
        return out
    }

    private func runVectorSearch(
        queryVector: [Float],
        scopePath: String?,
        minSizeBytes: Int64?,
        limit: Int
    ) -> [String: (row: IndexedRowMeta, cosine: Double)] {
        lock.lock()
        defer { lock.unlock() }
        guard let db = openDB() else { return [:] }
        defer { sqlite3_close(db) }

        var whereClauses = ["embedding IS NOT NULL"]
        if scopePath != nil {
            whereClauses.append("(path = ? OR path LIKE ?)")
        }
        if minSizeBytes != nil {
            whereClauses.append("size >= ?")
        }

        let sql = """
        SELECT id, path, name, directory, mtime, size, extraction_kind, used_ocr, preview_snippet, embedding
        FROM indexed_files
        WHERE \(whereClauses.joined(separator: " AND "));
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }

        var bindIdx: Int32 = 1
        if let scopePath {
            let prefix = scopePath == "/" ? "/" : scopePath + "/"
            sqlite3_bind_text(stmt, bindIdx, scopePath, -1, SQLITE_TRANSIENT); bindIdx += 1
            sqlite3_bind_text(stmt, bindIdx, prefix + "%", -1, SQLITE_TRANSIENT); bindIdx += 1
        }
        if let minSizeBytes {
            sqlite3_bind_int64(stmt, bindIdx, minSizeBytes)
        }

        var scored: [(row: IndexedRowMeta, cosine: Double)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let pathPtr = sqlite3_column_text(stmt, 1),
                  let namePtr = sqlite3_column_text(stmt, 2),
                  let dirPtr = sqlite3_column_text(stmt, 3),
                  let kindPtr = sqlite3_column_text(stmt, 6),
                  let blobPtr = sqlite3_column_blob(stmt, 9) else { continue }

            let blobLen = Int(sqlite3_column_bytes(stmt, 9))
            guard blobLen >= MemoryLayout<Float>.size else { continue }
            let data = Data(bytes: blobPtr, count: blobLen)
            let docVec = OnDeviceEmbedder.decode(data)
            let cosine = Double(OnDeviceEmbedder.cosineSimilarity(queryVector, docVec))
            guard cosine >= 0.42 else { continue }

            let preview = sqlite3_column_text(stmt, 8).map { String(cString: $0) }
            let row = IndexedRowMeta(
                id: sqlite3_column_int64(stmt, 0),
                path: String(cString: pathPtr),
                name: String(cString: namePtr),
                directory: String(cString: dirPtr),
                mtime: sqlite3_column_double(stmt, 4),
                size: sqlite3_column_int64(stmt, 5),
                kind: String(cString: kindPtr),
                usedOCR: sqlite3_column_int(stmt, 7) != 0,
                previewSnippet: preview
            )
            scored.append((row, cosine))
        }

        scored.sort { $0.cosine > $1.cosine }
        var out: [String: (row: IndexedRowMeta, cosine: Double)] = [:]
        for item in scored.prefix(limit) {
            out[item.row.path] = item
        }
        return out
    }

    private static func sanitizeFTSTokens(_ raw: String) -> [String] {
        raw.split { !$0.isLetter && !$0.isNumber && $0 != "_" }
            .map { String($0).lowercased() }
            .filter { !$0.isEmpty }
    }

    private static func makePreviewSnippet(from text: String) -> String {
        let singleLine = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count <= 180 { return singleLine }
        return String(singleLine.prefix(177)) + "…"
    }

    private static func matchesFilters(name: String, kindFilter: String?, extFilter: String?) -> Bool {
        let lowerName = name.lowercased()
        let ext = URL(fileURLWithPath: lowerName).pathExtension

        if let extFilter, ext != extFilter.lowercased() {
            return false
        }

        if let kind = kindFilter?.lowercased() {
            switch kind {
            case "pdf": return ext == "pdf"
            case "image", "img", "photo": return DocumentTextExtractor.supportedImageExtensions.contains(ext)
            case "code", "source": return DocumentTextExtractor.supportedCodeExtensions.contains(ext)
            case "doc", "document", "docs":
                return ext == "pdf" || ext == "rtf" || ext == "txt" || ext == "md" || ext == "markdown"
            case "app", "application": return lowerName.hasSuffix(".app")
            default: return true
            }
        }
        return true
    }
}
