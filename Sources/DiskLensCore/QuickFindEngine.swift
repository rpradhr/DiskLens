import Foundation
import CoreServices
import Darwin

public final class QuickFindEngine: Sendable {
    public struct Options: Sendable {
        public let scopePath: String?
        public let limit: Int
        public let includeBuildDirs: Bool

        public init(
            scopePath: String? = nil,
            limit: Int = 50,
            includeBuildDirs: Bool = false
        ) {
            self.scopePath = scopePath
            self.limit = max(1, min(500, limit))
            self.includeBuildDirs = includeBuildDirs
        }
    }

    public struct ParsedQuery: Sendable, Equatable {
        public let rawQuery: String
        public let terms: [String]
        public let kindFilter: String?
        public let extensionFilter: String?
        public let minSizeBytes: Int64?
        public let semanticOnly: Bool

        public var isEmpty: Bool {
            terms.isEmpty && kindFilter == nil && extensionFilter == nil && minSizeBytes == nil
        }
    }

    private static let ignoredPathSegments = ["/.git/", "/node_modules/", "/.build/", "/DerivedData/"]
    private let semanticStore: SemanticIndexStore?

    public init(semanticStore: SemanticIndexStore? = SemanticIndexStore()) {
        self.semanticStore = semanticStore
    }

    public static func parseQuery(_ raw: String) -> ParsedQuery {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var terms: [String] = []
        var kindFilter: String?
        var extFilter: String?
        var minSize: Int64?
        var semanticOnly = false

        for token in trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init) {
            let lower = token.lowercased()
            if lower == "mode:semantic" {
                semanticOnly = true
            } else if lower.hasPrefix("~") && token.count > 1 {
                semanticOnly = true
                terms.append(String(token.dropFirst()))
            } else if lower.hasPrefix("kind:") {
                let k = String(lower.dropFirst(5))
                if !k.isEmpty { kindFilter = k }
            } else if lower.hasPrefix("ext:") {
                let e = String(lower.dropFirst(4)).trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if !e.isEmpty { extFilter = e }
            } else if lower.hasPrefix(">"), let bytes = parseSizeToken(String(lower.dropFirst())) {
                minSize = max(minSize ?? 0, bytes)
            } else {
                terms.append(token)
            }
        }

        return ParsedQuery(
            rawQuery: trimmed,
            terms: terms,
            kindFilter: kindFilter,
            extensionFilter: extFilter,
            minSizeBytes: minSize,
            semanticOnly: semanticOnly
        )
    }

    private static func parseSizeToken(_ raw: String) -> Int64? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let multipliers: [(suffix: String, mult: Int64)] = [
            ("GB", 1_000_000_000),
            ("G", 1_000_000_000),
            ("MB", 1_000_000),
            ("M", 1_000_000),
            ("KB", 1_000),
            ("K", 1_000),
            ("B", 1)
        ]
        for (suffix, mult) in multipliers where s.hasSuffix(suffix) {
            let numStr = String(s.dropLast(suffix.count))
            if let val = Double(numStr), val >= 0 {
                return Int64(val * Double(mult))
            }
            return nil
        }
        if let val = Int64(s), val >= 0 {
            return val
        }
        return nil
    }

    public func search(query rawQuery: String, options: Options = Options()) async -> QuickFindReport {
        let start = DispatchTime.now()
        let parsed = Self.parseQuery(rawQuery)
        let normalizedScope = options.scopePath.flatMap { s -> String? in
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : URL(fileURLWithPath: t).standardizedFileURL.path
        }

        guard !parsed.isEmpty else {
            return QuickFindReport(query: parsed.rawQuery, scopePath: normalizedScope, durationMs: 1, totalCount: 0, results: [])
        }

        var items: [QuickFindResultItem] = []
        if !parsed.semanticOnly {
            items = runSpotlightQuery(parsed: parsed, scopePath: normalizedScope, options: options)
            if items.isEmpty, let scope = normalizedScope {
                items = runFilesystemFallback(parsed: parsed, scopePath: scope, options: options)
            }
        }

        let semanticHits = semanticStore?.search(
            query: parsed.terms.isEmpty ? parsed.rawQuery : parsed.terms.joined(separator: " "),
            terms: parsed.terms,
            scopePath: normalizedScope,
            kindFilter: parsed.kindFilter,
            extFilter: parsed.extensionFilter,
            minSizeBytes: parsed.minSizeBytes,
            limit: options.limit
        ) ?? []

        var byPath: [String: QuickFindResultItem] = [:]
        byPath.reserveCapacity(items.count + semanticHits.count)
        for item in items {
            byPath[item.path] = item
        }

        for hit in semanticHits {
            if let existing = byPath[hit.path] {
                let boost = hit.ftsScore > 0 ? 35.0 : 20.0
                let keepNameReason = ["Exact", "Prefix", "Filename"].contains(existing.matchReason)
                byPath[hit.path] = QuickFindResultItem(
                    path: existing.path,
                    name: existing.name,
                    directory: existing.directory,
                    contentType: existing.contentType,
                    logicalBytes: existing.logicalBytes,
                    physicalBytes: existing.physicalBytes,
                    lastModifiedAt: existing.lastModifiedAt,
                    lastUsedAt: existing.lastUsedAt,
                    isDirectory: existing.isDirectory,
                    isApplication: existing.isApplication,
                    matchScore: existing.matchScore + boost,
                    matchReason: keepNameReason ? existing.matchReason : hit.matchReason,
                    snippet: hit.snippet ?? existing.snippet
                )
            } else {
                var st = stat()
                guard lstat(hit.path, &st) == 0 else { continue }
                let physical = Int64(st.st_blocks) * 512
                let logical = max(hit.size, Int64(st.st_size))
                if let minSize = parsed.minSizeBytes, max(logical, physical) < minSize {
                    continue
                }
                byPath[hit.path] = QuickFindResultItem(
                    path: hit.path,
                    name: hit.name,
                    directory: hit.directory,
                    contentType: nil,
                    logicalBytes: logical,
                    physicalBytes: physical,
                    lastModifiedAt: hit.mtime,
                    lastUsedAt: nil,
                    isDirectory: false,
                    isApplication: false,
                    matchScore: hit.combinedScore,
                    matchReason: hit.matchReason,
                    snippet: hit.snippet
                )
            }
        }

        items = Array(byPath.values)

        items.sort {
            if $0.matchScore != $1.matchScore {
                return $0.matchScore > $1.matchScore
            }
            let aRecent = $0.lastUsedAt ?? $0.lastModifiedAt ?? 0
            let bRecent = $1.lastUsedAt ?? $1.lastModifiedAt ?? 0
            if aRecent != bRecent {
                return aRecent > bRecent
            }
            return $0.path.count < $1.path.count
        }

        let limited = Array(items.prefix(options.limit))
        let end = DispatchTime.now()
        let durationMs = max(1, Int((end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))

        return QuickFindReport(
            query: parsed.rawQuery,
            scopePath: normalizedScope,
            durationMs: durationMs,
            totalCount: items.count,
            results: limited
        )
    }

    // MARK: - Spotlight MDQuery

    private func runSpotlightQuery(parsed: ParsedQuery, scopePath: String?, options: Options) -> [QuickFindResultItem] {
        guard let predicate = buildSpotlightPredicate(parsed: parsed) else { return [] }
        guard let query = MDQueryCreate(kCFAllocatorDefault, predicate as CFString, nil, nil) else {
            return []
        }

        if let scopePath {
            MDQuerySetSearchScope(query, [scopePath as CFString] as CFArray, 0)
        }
        MDQuerySetMaxCount(query, max(200, options.limit * 4))

        let executed = MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        guard executed else { return [] }

        let count = MDQueryGetResultCount(query)
        guard count > 0 else { return [] }

        var results: [QuickFindResultItem] = []
        results.reserveCapacity(min(count, options.limit * 2))

        for idx in 0..<count {
            guard let rawPtr = MDQueryGetResultAtIndex(query, idx) else { continue }
            let mdItem = Unmanaged<MDItem>.fromOpaque(rawPtr).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(mdItem, kMDItemPath) as? String else { continue }

            if !options.includeBuildDirs && Self.shouldSkipPath(path, queryTerms: parsed.terms) {
                continue
            }

            let name = (MDItemCopyAttribute(mdItem, kMDItemFSName) as? String)
                ?? URL(fileURLWithPath: path).lastPathComponent
            let directory = URL(fileURLWithPath: path).deletingLastPathComponent().path
            let contentType = MDItemCopyAttribute(mdItem, kMDItemContentType) as? String
            let logical = (MDItemCopyAttribute(mdItem, kMDItemFSSize) as? NSNumber)?.int64Value ?? 0
            let modDate = (MDItemCopyAttribute(mdItem, kMDItemFSContentChangeDate) as? Date)?.timeIntervalSince1970
            let usedDate = (MDItemCopyAttribute(mdItem, kMDItemLastUsedDate) as? Date)?.timeIntervalSince1970

            var st = stat()
            let exists = lstat(path, &st) == 0
            guard exists else { continue }
            let isDir = (st.st_mode & S_IFMT) == S_IFDIR
            let physical = isDir ? logical : Int64(st.st_blocks) * 512
            let actualLogical = isDir ? logical : max(logical, Int64(st.st_size))

            if let minSize = parsed.minSizeBytes, max(actualLogical, physical) < minSize {
                continue
            }

            let isApp = name.hasSuffix(".app") || contentType == "com.apple.application-bundle"
            let (score, reason) = Self.scoreMatch(
                name: name,
                path: path,
                terms: parsed.terms,
                isApplication: isApp,
                lastUsedAt: usedDate,
                lastModifiedAt: modDate ?? TimeInterval(st.st_mtimespec.tv_sec),
                fromSpotlightContent: true
            )

            results.append(QuickFindResultItem(
                path: path,
                name: name,
                directory: directory,
                contentType: contentType,
                logicalBytes: actualLogical,
                physicalBytes: physical,
                lastModifiedAt: modDate ?? TimeInterval(st.st_mtimespec.tv_sec),
                lastUsedAt: usedDate,
                isDirectory: isDir,
                isApplication: isApp,
                matchScore: score,
                matchReason: reason
            ))
        }

        return results
    }

    private func buildSpotlightPredicate(parsed: ParsedQuery) -> String? {
        var clauses: [String] = []

        for term in parsed.terms {
            let escaped = Self.escapeSpotlightString(term)
            clauses.append("(kMDItemFSName == \"*\(escaped)*\"cdw || kMDItemDisplayName == \"*\(escaped)*\"cdw || kMDItemTextContent == \"*\(escaped)*\"cdw)")
        }

        if let ext = parsed.extensionFilter {
            let escaped = Self.escapeSpotlightString(ext)
            clauses.append("kMDItemFSName == \"*.\(escaped)\"cd")
        }

        if let kind = parsed.kindFilter {
            if let kindClause = Self.spotlightKindClause(kind) {
                clauses.append(kindClause)
            }
        }

        if let minSize = parsed.minSizeBytes {
            clauses.append("kMDItemFSSize >= \(minSize)")
        }

        guard !clauses.isEmpty else { return nil }
        return clauses.joined(separator: " && ")
    }

    private static func spotlightKindClause(_ kind: String) -> String? {
        switch kind {
        case "pdf": return "kMDItemContentTypeTree == \"com.adobe.pdf\""
        case "image", "img", "photo": return "kMDItemContentTypeTree == \"public.image\""
        case "video", "movie": return "kMDItemContentTypeTree == \"public.movie\""
        case "audio", "music": return "kMDItemContentTypeTree == \"public.audio\""
        case "doc", "document", "docs": return "(kMDItemContentTypeTree == \"public.text\" || kMDItemContentTypeTree == \"com.adobe.pdf\" || kMDItemContentTypeTree == \"org.openxmlformats.wordprocessingml.document\")"
        case "code", "source": return "kMDItemContentTypeTree == \"public.source-code\""
        case "archive", "zip": return "kMDItemContentTypeTree == \"public.archive\""
        case "app", "application": return "kMDItemContentTypeTree == \"com.apple.application-bundle\""
        default: return nil
        }
    }

    private static func escapeSpotlightString(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "*", with: "\\*")
    }

    // MARK: - Fast Filesystem Fallback (for unindexed/sandbox scopes)

    private func runFilesystemFallback(parsed: ParsedQuery, scopePath: String, options: Options) -> [QuickFindResultItem] {
        var st = stat()
        guard lstat(scopePath, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return [] }
        let rootDev = st.st_dev
        var results: [QuickFindResultItem] = []

        func walk(_ dirPath: String, depth: Int) {
            if depth > 10 || results.count >= options.limit * 4 { return }
            if let entries = FastFileSystem.readDirectoryBulk(at: dirPath) {
                for entry in entries {
                    let childPath = dirPath == "/" ? "/\(entry.name)" : "\(dirPath)/\(entry.name)"
                    if !options.includeBuildDirs && Self.shouldSkipPath(childPath + "/", queryTerms: parsed.terms) {
                        continue
                    }

                    if entry.isDirectory {
                        let isApp = entry.name.hasSuffix(".app")
                        if Self.matchesFallback(name: entry.name, path: childPath, isDir: true, logical: 0, physical: 0, parsed: parsed) {
                            let (score, reason) = Self.scoreMatch(
                                name: entry.name,
                                path: childPath,
                                terms: parsed.terms,
                                isApplication: isApp,
                                lastUsedAt: entry.atime,
                                lastModifiedAt: entry.mtime,
                                fromSpotlightContent: false
                            )
                            results.append(QuickFindResultItem(
                                path: childPath,
                                name: entry.name,
                                directory: dirPath,
                                contentType: isApp ? "com.apple.application-bundle" : "public.folder",
                                logicalBytes: 0,
                                physicalBytes: 0,
                                lastModifiedAt: entry.mtime,
                                lastUsedAt: entry.atime,
                                isDirectory: true,
                                isApplication: isApp,
                                matchScore: score,
                                matchReason: reason
                            ))
                        }
                        if !isApp {
                            var cst = stat()
                            if lstat(childPath, &cst) == 0 && cst.st_dev == rootDev {
                                walk(childPath, depth: depth + 1)
                            }
                        }
                    } else if entry.isRegularFile {
                        if Self.matchesFallback(name: entry.name, path: childPath, isDir: false, logical: entry.totalSize, physical: entry.allocSize, parsed: parsed) {
                            let (score, reason) = Self.scoreMatch(
                                name: entry.name,
                                path: childPath,
                                terms: parsed.terms,
                                isApplication: false,
                                lastUsedAt: entry.atime,
                                lastModifiedAt: entry.mtime,
                                fromSpotlightContent: false
                            )
                            results.append(QuickFindResultItem(
                                path: childPath,
                                name: entry.name,
                                directory: dirPath,
                                contentType: nil,
                                logicalBytes: entry.totalSize,
                                physicalBytes: entry.allocSize,
                                lastModifiedAt: entry.mtime,
                                lastUsedAt: entry.atime,
                                isDirectory: false,
                                isApplication: false,
                                matchScore: score,
                                matchReason: reason
                            ))
                        }
                    }
                }
            }
        }

        walk(scopePath, depth: 0)
        return results
    }

    private static func matchesFallback(
        name: String,
        path: String,
        isDir: Bool,
        logical: Int64,
        physical: Int64,
        parsed: ParsedQuery
    ) -> Bool {
        if let minSize = parsed.minSizeBytes {
            if isDir || max(logical, physical) < minSize { return false }
        }
        let lowerName = name.lowercased()
        let lowerPath = path.lowercased()
        if let ext = parsed.extensionFilter, !lowerName.hasSuffix(".\(ext)") {
            return false
        }
        if let kind = parsed.kindFilter, !matchesFallbackKind(name: lowerName, isDir: isDir, kind: kind) {
            return false
        }
        for term in parsed.terms {
            let lt = term.lowercased()
            if !lowerName.contains(lt) && !lowerPath.contains(lt) {
                return false
            }
        }
        return true
    }

    private static func matchesFallbackKind(name: String, isDir: Bool, kind: String) -> Bool {
        let ext = URL(fileURLWithPath: name).pathExtension
        switch kind {
        case "pdf": return ext == "pdf"
        case "image", "img", "photo": return ["png", "jpg", "jpeg", "webp", "gif", "heic", "svg"].contains(ext)
        case "video", "movie": return ["mp4", "mov", "mkv", "m4v", "avi"].contains(ext)
        case "audio", "music": return ["mp3", "m4a", "wav", "aac", "flac"].contains(ext)
        case "doc", "document", "docs": return ["pdf", "txt", "md", "rtf", "doc", "docx", "pages"].contains(ext)
        case "code", "source": return ["swift", "ts", "tsx", "js", "py", "rs", "go", "c", "cpp", "h", "json"].contains(ext)
        case "archive", "zip": return ["zip", "tar", "gz", "dmg", "pkg", "7z"].contains(ext)
        case "app", "application": return isDir && name.hasSuffix(".app")
        default: return true
        }
    }

    // MARK: - Deterministic Scoring

    private static func scoreMatch(
        name: String,
        path: String,
        terms: [String],
        isApplication: Bool,
        lastUsedAt: TimeInterval?,
        lastModifiedAt: TimeInterval?,
        fromSpotlightContent: Bool
    ) -> (Double, String) {
        let lowerName = name.lowercased()
        let joinedTerms = terms.joined(separator: " ").lowercased()

        var score = 0.0
        var reason = fromSpotlightContent ? "Content" : "Path"

        if !joinedTerms.isEmpty {
            if lowerName == joinedTerms {
                score += 100
                reason = "Exact"
            } else if lowerName.hasPrefix(joinedTerms) {
                score += 75
                reason = "Prefix"
            } else if terms.allSatisfy({ lowerName.contains($0.lowercased()) }) {
                score += 50
                reason = "Filename"
            } else if terms.allSatisfy({ path.lowercased().contains($0.lowercased()) }) {
                score += 30
                reason = "Path"
            } else if fromSpotlightContent {
                score += 20
                reason = "Content"
            }
        } else {
            score += 25
            reason = "Filter"
        }

        if isApplication {
            score += 25
        }

        // Recency boost (up to +15 within last 30 days)
        let now = Date().timeIntervalSince1970
        if let recent = lastUsedAt ?? lastModifiedAt {
            let ageDays = max(0, (now - recent) / 86_400)
            score += max(0, 15.0 * (1.0 - min(ageDays, 30.0) / 30.0))
        }

        return (score, reason)
    }

    private static func shouldSkipPath(_ path: String, queryTerms: [String]) -> Bool {
        let lowerTerms = queryTerms.map { $0.lowercased() }
        for seg in ignoredPathSegments {
            let clean = seg.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            if lowerTerms.contains(where: { $0.contains(clean) }) { continue }
            if path.contains(seg) { return true }
        }
        return false
    }
}
