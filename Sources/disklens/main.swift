import Foundation
import DiskLensCore

@main
struct DiskLensCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let subcommand = args.first else {
            printUsage()
            exit(0)
        }

        let rest = Array(args.dropFirst())
        let jsonOutput = rest.contains("--json")
        let rulesPath = valueForFlag("--rules", in: rest)
        let dbPath = valueForFlag("--db-path", in: rest)

        do {
            let registry = try RuleRegistry.load(from: rulesPath)

            switch subcommand {
            case "scan":
                let target = positionalArg(in: rest) ?? FileManager.default.homeDirectoryForCurrentUser.path
                let depth = valueForFlag("--depth", in: rest).flatMap(Int.init) ?? 5
                let noRecord = rest.contains("--no-record")
                let scanner = APFSScanner(ruleRegistry: registry)
                let result = try await scanner.scan(rootPath: target, maxDepth: depth)
                if !noRecord {
                    HistoryStore(dbPath: dbPath).recordSnapshot(from: result)
                }
                if jsonOutput {
                    try printJSON(result)
                } else {
                    printScanHuman(result)
                }

            case "diff":
                let target = positionalArg(in: rest) ?? FileManager.default.homeDirectoryForCurrentUser.path
                let window = valueForFlag("--window", in: rest) ?? "7d"
                let store = HistoryStore(dbPath: dbPath)
                let report = store.computeDiff(rootPath: target, window: window)
                if jsonOutput {
                    try printJSON(report)
                } else {
                    printDiffHuman(report)
                }

            case "clean":
                let target = positionalArg(in: rest) ?? FileManager.default.homeDirectoryForCurrentUser.path
                let categoryFilter = valueForFlag("--category", in: rest)
                let apply = rest.contains("--apply")
                let skipTrash = rest.contains("--skip-trash")
                let confirmPermanent = rest.contains("--confirm-permanent")

                let scanner = APFSScanner(ruleRegistry: registry)
                let scanResult = try await scanner.scan(rootPath: target, maxDepth: 6)
                let matches = scanResult.categoryMatches.filter { match in
                    if let categoryFilter {
                        return match.rule.category.rawValue == categoryFilter
                    }
                    return true
                }

                let actions: [CollectorAction] = matches.map { match in
                    CollectorAction(
                        kind: match.rule.evictOnly ? .evict : .trash,
                        path: match.matchedPath,
                        label: match.rule.name,
                        estimatedBytes: match.physicalBytes,
                        safetyTier: match.rule.safetyTier
                    )
                }

                let engine = CollectorEngine(safetyGuard: SafetyGuard(ruleRegistry: registry))
                if !apply {
                    let dry = engine.dryRun(actions: actions, skipTrash: skipTrash)
                    if jsonOutput {
                        try printJSON(dry)
                    } else {
                        printDryRunHuman(dry)
                    }
                } else {
                    let exec = engine.execute(actions: actions, skipTrash: skipTrash, confirmPermanentDelete: confirmPermanent)
                    if jsonOutput {
                        try printJSON(exec)
                    } else {
                        print("Reclaimed \(formatBytes(exec.totalReclaimedBytes)) (\(exec.succeededCount) succeeded, \(exec.failedCount) failed)")
                    }
                }

            case "snapshots":
                let inspector = HiddenSpaceInspector()
                if let purgeDate = valueForFlag("--purge", in: rest) {
                    let dryRun = rest.contains("--dry-run") || !rest.contains("--apply")
                    let res = inspector.purgeSnapshot(dateString: purgeDate, dryRun: dryRun)
                    if jsonOutput {
                        try printJSON(res)
                    } else {
                        print(res.message)
                    }
                } else {
                    let snaps = inspector.listLocalSnapshots()
                    if jsonOutput {
                        try printJSON(snaps)
                    } else if snaps.isEmpty {
                        print("No local Time Machine snapshots found.")
                    } else {
                        for snap in snaps {
                            print("\(snap.dateString)  (\(snap.name))")
                        }
                    }
                }

            case "orphans":
                let appsDir = valueForFlag("--apps-dir", in: rest)
                let libDir = valueForFlag("--library-dir", in: rest)
                let uninstaller = AppUninstaller(
                    appDirectories: appsDir.map { [$0] },
                    libraryDirectory: libDir
                )
                let report = uninstaller.scanAppsAndOrphans()
                if jsonOutput {
                    try printJSON(report)
                } else {
                    print("Installed Apps: \(report.apps.count) | Orphaned Support Items: \(report.orphans.count)")
                    for orphan in report.orphans.prefix(20) {
                        print("  [\(orphan.category)] \(orphan.name) — \(formatBytes(orphan.physicalBytes))")
                    }
                }

            case "dupes", "duplicates":
                let target = positionalArg(in: rest) ?? FileManager.default.homeDirectoryForCurrentUser.path
                let minSize = valueForFlag("--min-size", in: rest).flatMap(Int64.init) ?? 4096
                let maxGroups = valueForFlag("--max-groups", in: rest).flatMap(Int.init) ?? 200
                let includeBundles = rest.contains("--include-bundles")
                let finder = DuplicateFinder()
                let report = try await finder.findDuplicates(
                    rootPath: target,
                    options: DuplicateFinder.Options(
                        minSizeBytes: minSize,
                        maxGroups: maxGroups,
                        skipAppBundles: !includeBundles
                    )
                )
                if jsonOutput {
                    try printJSON(report)
                } else {
                    printDupesHuman(report)
                }

            case "find":
                let queryTokens = positionalArgs(in: rest)
                let query = queryTokens.joined(separator: " ")
                guard !query.isEmpty else {
                    fputs("Usage: disklens find <query> [--scope P] [--limit N] [--index-db P] [--json]\n", stderr)
                    exit(1)
                }
                let scope = valueForFlag("--scope", in: rest)
                let limit = valueForFlag("--limit", in: rest).flatMap(Int.init) ?? 40
                let indexDb = valueForFlag("--index-db", in: rest)
                let store = SemanticIndexStore(dbPath: indexDb)
                let engine = QuickFindEngine(semanticStore: store)
                let report = await engine.search(
                    query: query,
                    options: QuickFindEngine.Options(scopePath: scope, limit: limit)
                )
                if jsonOutput {
                    try printJSON(report)
                } else {
                    printFindHuman(report)
                }

            case "index":
                let target = positionalArg(in: rest)
                let enableOCR = !rest.contains("--no-ocr")
                let maxFiles = valueForFlag("--max-files", in: rest).flatMap(Int.init) ?? 4000
                let indexDb = valueForFlag("--index-db", in: rest)
                let store = SemanticIndexStore(dbPath: indexDb)

                let roots: [String]
                if let target {
                    roots = [target]
                } else {
                    let home = FileManager.default.homeDirectoryForCurrentUser.path
                    roots = ["Documents", "Desktop", "Downloads"]
                        .map { "\(home)/\($0)" }
                        .filter { FileManager.default.fileExists(atPath: $0) }
                }

                var reports: [SemanticIndexProgress] = []
                for root in roots {
                    let progress = store.indexDirectory(rootPath: root, enableOCR: enableOCR, maxFiles: maxFiles)
                    reports.append(progress)
                }
                let stats = store.stats()

                if jsonOutput {
                    struct IndexCLIOutput: Codable {
                        let runs: [SemanticIndexProgress]
                        let stats: SemanticIndexStats
                    }
                    try printJSON(IndexCLIOutput(runs: reports, stats: stats))
                } else {
                    for r in reports {
                        print("Indexed \(r.rootPath): \(r.indexedFiles) updated, \(r.skippedUnchanged) unchanged, \(r.ocrFiles) OCR (\(r.durationMs)ms)")
                    }
                    print("Total Semantic Index: \(stats.indexedFileCount) files (\(stats.ocrFileCount) OCR, \(stats.vectorCount) vectors) at \(stats.dbPath)")
                }

            case "rules":
                if jsonOutput {
                    try printJSON(registry.rules)
                } else {
                    print("DiskLens Semantic Rule Registry v\(registry.version) (\(registry.rules.count) rules)")
                    for r in registry.rules {
                        print("  [\(r.category.rawValue)] \(r.name) (\(r.safetyTier.label))")
                    }
                }

            case "drives":
                let drives = DriveHealthInspector().inspectConnectedDrives()
                if jsonOutput {
                    try printJSON(drives)
                } else {
                    print("Connected Drives (\(drives.count)):")
                    for d in drives {
                        print("  [\(d.healthStatus.label) \(d.healthScore)/100] \(d.volumeName) (\(d.mountPoint)) — \(d.deviceModel) · \(d.protocolName) · \(d.filesystem) · SMART: \(d.smartStatus) · Free: \(formatBytes(d.availableBytes))/\(formatBytes(d.totalBytes))")
                    }
                }

            case "serve":
                let host = valueForFlag("--host", in: rest) ?? "127.0.0.1"
                let port = valueForFlag("--port", in: rest).flatMap(UInt16.init) ?? 7420
                let defaultRoot = valueForFlag("--root", in: rest) ?? FileManager.default.homeDirectoryForCurrentUser.path
                let staticDir = valueForFlag("--static", in: rest)
                let appsDir = valueForFlag("--apps-dir", in: rest)
                let libraryDir = valueForFlag("--library-dir", in: rest)
                let store = HistoryStore(dbPath: dbPath)
                let server = LocalHTTPServer(
                    host: host,
                    port: port,
                    defaultRoot: defaultRoot,
                    staticDir: staticDir,
                    registry: registry,
                    historyStore: store,
                    appsDir: appsDir,
                    libraryDir: libraryDir
                )
                try server.start()

            case "--help", "-h", "help":
                printUsage()

            default:
                fputs("Unknown subcommand: \(subcommand)\n", stderr)
                printUsage()
                exit(1)
            }
        } catch {
            if jsonOutput {
                let err = ["error": error.localizedDescription]
                if let data = try? JSONSerialization.data(withJSONObject: err),
                   let str = String(data: data, encoding: .utf8) {
                    print(str)
                }
            } else {
                fputs("Error: \(error.localizedDescription)\n", stderr)
            }
            exit(1)
        }
    }

    private static func valueForFlag(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func positionalArg(in args: [String]) -> String? {
        positionalArgs(in: args).first
    }

    private static func positionalArgs(in args: [String]) -> [String] {
        let flagsWithValues: Set<String> = ["--depth", "--db-path", "--index-db", "--max-files", "--rules", "--window", "--category", "--purge", "--apps-dir", "--library-dir", "--host", "--port", "--root", "--static", "--min-size", "--max-groups", "--scope", "--limit"]
        var skipNext = false
        var collected: [String] = []
        for arg in args {
            if skipNext {
                skipNext = false
                continue
            }
            if flagsWithValues.contains(arg) {
                skipNext = true
                continue
            }
            if arg.hasPrefix("-") { continue }
            collected.append(arg)
        }
        return collected
    }

    private static func printJSON<T: Encodable>(_ value: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        if let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private static func printScanHuman(_ res: ScanResult) {
        print("DiskLens Scan: \(res.summary.rootPath)")
        print("Physical: \(formatBytes(res.summary.totalPhysicalBytes)) | Logical: \(formatBytes(res.summary.totalLogicalBytes)) | APFS Clone Savings: \(formatBytes(res.summary.cloneSavingsBytes)) | Duration: \(res.summary.durationMs)ms")
        print("\nTop Entries:")
        for child in res.rootNode.children.prefix(15) {
            let tier = child.safetyTier.map { " [\($0.label)]" } ?? ""
            print("  \(formatBytes(child.physicalBytes).padding(toLength: 10, withPad: " ", startingAt: 0))  \(child.name)\(tier)")
        }
    }

    private static func printDiffHuman(_ report: GrowthDiffReport) {
        print("DiskLens Growth Diff (\(report.window)) — \(report.rootPath)")
        print("Snapshots: \(report.snapshotCount) | Net Change: \(formatBytes(report.totalDeltaBytes))")
        for entry in report.entries.prefix(15) {
            let sign = entry.deltaBytes >= 0 ? "+" : ""
            print("  \(sign)\(formatBytes(entry.deltaBytes)) (\(entry.percentChange)%)  \(entry.path)")
        }
    }

    private static func printDryRunHuman(_ report: DryRunReport) {
        print("DiskLens Clean Dry Run — Estimated Reclaimable: \(formatBytes(report.totalEstimatedBytes))")
        for action in report.approvedActions {
            print("  [\(action.kind.rawValue)] \(action.label): \(action.path) (\(formatBytes(action.estimatedBytes)))")
        }
        if !report.blockedActions.isEmpty {
            print("\nBlocked by Safety Guard:")
            for b in report.blockedActions {
                print("  \(b.path): \(b.reason)")
            }
        }
    }

    private static func printDupesHuman(_ report: DuplicateScanReport) {
        print("DiskLens Duplicate Finder: \(report.rootPath)")
        print("Groups: \(report.groupCount) | Redundant Files: \(report.totalDuplicateFiles) | Reclaimable: \(formatBytes(report.totalReclaimableBytes)) | APFS Clones: \(report.apfsCloneCount) | Duration: \(report.durationMs)ms")
        for group in report.groups.prefix(15) {
            print("\n  [\(formatBytes(group.fileSizeBytes)) × \(group.files.count)] Reclaimable: \(formatBytes(group.reclaimableBytes)) (sha256: \(group.sha256.prefix(12))…)")
            for f in group.files {
                let tag = f.isSuggestedKeep ? "KEEP" : (f.isAPFSClone ? "CLONE 0B" : "DUP")
                print("    [\(tag)] \(f.path)")
            }
        }
    }

    private static func printFindHuman(_ report: QuickFindReport) {
        print("DiskLens Quick Find: \"\(report.query)\" (\(report.totalCount) match(es), \(report.durationMs)ms)")
        for item in report.results {
            let size = item.isDirectory ? "Folder" : formatBytes(item.physicalBytes)
            print("  [\(item.matchReason)] \(item.name) (\(size)) — \(item.path)")
            if let snippet = item.snippet, !snippet.isEmpty {
                print("      \(snippet)")
            }
        }
    }

    private static func printUsage() {
        print("""
        DiskLens — Explainable macOS Storage Intelligence

        Usage:
          disklens scan [path] [--json] [--depth N] [--no-record] [--db-path P] [--rules P]
          disklens find <query> [--scope P] [--limit N] [--index-db P] [--json]
          disklens index [path] [--no-ocr] [--max-files N] [--index-db P] [--json]
          disklens dupes [path] [--min-size B] [--max-groups N] [--include-bundles] [--json]
          disklens diff [path] [--window 24h|7d|30d|90d] [--json] [--db-path P]
          disklens clean [path] [--dry-run | --apply] [--skip-trash --confirm-permanent] [--category C] [--json]
          disklens snapshots [--purge <date>] [--dry-run | --apply] [--json]
          disklens orphans [--apps-dir D] [--library-dir D] [--json]
          disklens drives [--json]
          disklens rules [--rules P] [--json]
          disklens serve [--host 127.0.0.1] [--port 7420] [--root P] [--static web/dist] [--db-path P] [--rules P]
        """)
    }
}
