import Foundation
import SwiftUI
import AppKit
import Observation
import DiskLensCore

enum SidebarSection: String, CaseIterable, Identifiable {
    case overview = "Pulse"
    case spaceMap = "Space Map"
    case quickFind = "Quick Find"
    case duplicates = "Duplicates"
    case categories = "Smart Categories"
    case growthDiff = "Growth Diff"
    case appsOrphans = "Apps & Orphans"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .overview: return "Pulse"
        case .spaceMap: return "Map"
        case .quickFind: return "Find"
        case .duplicates: return "Dupes"
        case .categories: return "Caches"
        case .growthDiff: return "Growth"
        case .appsOrphans: return "Apps"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "waveform.path.ecg"
        case .spaceMap: return "chart.pie.fill"
        case .quickFind: return "magnifyingglass"
        case .duplicates: return "doc.on.doc.fill"
        case .categories: return "sparkles"
        case .growthDiff: return "chart.line.uptrend.xyaxis"
        case .appsOrphans: return "app.badge.checkmark"
        }
    }
}

enum SizeMode: String, CaseIterable, Identifiable {
    case physical = "Physical"
    case logical = "Logical"

    var id: String { rawValue }

    func bytes(for node: FileNode) -> Int64 {
        self == .physical ? node.physicalBytes : node.logicalBytes
    }
}

enum MapMode: String, CaseIterable, Identifiable {
    case sunburst = "Sunburst"
    case treemap = "Treemap"
    case browser = "Browser"

    var id: String { rawValue }
}

enum Haptics {
    @MainActor
    static func tap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    @MainActor
    static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }
}

struct StorageInsight: Identifiable {
    enum ActionKind {
        case openCategories
        case openDuplicates
        case inspectPath(String)
        case openCollector
    }

    let id: String
    let icon: String
    let message: String
    let actionLabel: String?
    let actionKind: ActionKind?
}

@MainActor
@Observable
final class AppState {
    var scanPath: String = FileManager.default.homeDirectoryForCurrentUser.path
    var scanResult: ScanResult?
    var volumeInfo: HiddenSpaceInfo?

    var activeSection: SidebarSection = .overview
    var sizeMode: SizeMode = .physical
    var mapMode: MapMode = .sunburst
    var theme: AppTheme = AppTheme(persistedRawValue: UserDefaults.standard.string(forKey: "disklens.theme") ?? "") {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "disklens.theme")
        }
    }
    var appearance: AppAppearance = AppAppearance(rawValue: UserDefaults.standard.string(forKey: "disklens.appearance") ?? "") ?? .system {
        didSet {
            UserDefaults.standard.set(appearance.rawValue, forKey: "disklens.appearance")
        }
    }

    var celebrationTrigger: Int = 0
    var lastReclaimedBytes: Int64 = 0
    var dismissedInsightID: String?

    var zoomPath: String = ""
    var selectedPath: String = ""

    var duplicateReport: DuplicateScanReport?
    var dupeMinSizeBytes: Int64 = 1_048_576

    var quickFindQuery: String = ""
    var quickFindScopeToFolder: Bool = false
    var quickFindReport: QuickFindReport?
    var selectedQuickFindPath: String?
    var isSearchingQuickFind: Bool = false
    var quickFindFocusNonce: Int = 0

    var filterQuery: String = ""
    var filterFocusNonce: Int = 0

    var semanticStats: SemanticIndexStats
    var semanticProgress: SemanticIndexProgress?
    var isIndexingSemantic: Bool = false

    var connectedDrives: [ConnectedDriveInfo] = []
    var selectedDriveMount: String?
    var isLoadingDrives: Bool = false

    var diffWindow: String = "7d"
    var diffReport: GrowthDiffReport?
    var appsReport: AppsAndOrphansReport?

    var stagedActions: [CollectorAction] = []
    var isCollectorPresented: Bool = false
    var skipTrash: Bool = false
    var dryRunReport: DryRunReport?

    var isScanning: Bool = false
    var isScanningDupes: Bool = false
    var isLoadingApps: Bool = false
    var isExecutingCollector: Bool = false

    var statusMessage: String?
    var errorMessage: String?

    private let registry: RuleRegistry
    private let scanner: APFSScanner
    private let historyStore: HistoryStore
    private let collector: CollectorEngine
    private let duplicateFinder: DuplicateFinder
    private let semanticStore: SemanticIndexStore
    private let quickFindEngine: QuickFindEngine
    private let hiddenInspector: HiddenSpaceInspector
    private let uninstaller: AppUninstaller
    private let driveInspector = DriveHealthInspector()

    init() {
        let reg = (try? RuleRegistry.load()) ?? RuleRegistry(rules: RuleRegistry.embeddedDefaultRules)
        self.registry = reg
        self.hiddenInspector = HiddenSpaceInspector()
        self.scanner = APFSScanner(ruleRegistry: reg, hiddenSpaceInspector: hiddenInspector)
        self.historyStore = HistoryStore()
        self.collector = CollectorEngine(safetyGuard: SafetyGuard(ruleRegistry: reg), snapshotInspector: hiddenInspector)
        self.duplicateFinder = DuplicateFinder()
        let semStore = SemanticIndexStore()
        self.semanticStore = semStore
        self.semanticStats = semStore.stats()
        self.quickFindEngine = QuickFindEngine(semanticStore: semStore)
        self.uninstaller = AppUninstaller()
        self.volumeInfo = hiddenInspector.inspect(volumePath: "/")
    }

    var zoomedNode: FileNode? {
        guard let root = scanResult?.rootNode else { return nil }
        return Self.findNode(in: root, path: zoomPath) ?? root
    }

    var selectedNode: FileNode? {
        guard let root = scanResult?.rootNode else { return nil }
        return Self.findNode(in: root, path: selectedPath) ?? zoomedNode ?? root
    }

    var breadcrumbs: [FileNode] {
        guard let root = scanResult?.rootNode, let zoom = zoomedNode else { return [] }
        return Self.resolveTrail(from: root, to: zoom.path)
    }

    var stagedPathSet: Set<String> {
        Set(stagedActions.map(\.path))
    }

    var totalStagedBytes: Int64 {
        stagedActions.reduce(0) { $0 + max(0, $1.estimatedBytes) }
    }

    var safeToCleanMatches: [RuleMatch] {
        (scanResult?.categoryMatches ?? []).filter {
            $0.rule.safetyTier == .safeToPurge || $0.rule.safetyTier == .regenerableCache
        }
    }

    var safeToCleanBytes: Int64 {
        safeToCleanMatches.reduce(0) { $0 + $1.physicalBytes }
    }

    var topInsight: StorageInsight? {
        guard let scan = scanResult else { return nil }
        let safeMatches = scan.categoryMatches.filter {
            $0.rule.safetyTier == .safeToPurge || $0.rule.safetyTier == .regenerableCache
        }
        let safeTotal = safeMatches.reduce(Int64(0)) { $0 + $1.physicalBytes }
        if safeTotal >= 500_000_000 {
            let id = "caches-\(scan.summary.rootPath)-\(safeTotal)"
            if dismissedInsightID != id {
                let analogy = Self.humanScaleAnalogy(for: safeTotal).map { " (\($0))" } ?? ""
                return StorageInsight(
                    id: id,
                    icon: "sparkles",
                    message: "\(Self.formatBytes(safeTotal))\(analogy) of safe-to-clean caches detected across \(safeMatches.count) item(s).",
                    actionLabel: "Review Caches",
                    actionKind: .openCategories
                )
            }
        }

        if scan.summary.cloneSavingsBytes >= 100_000_000 {
            let id = "clones-\(scan.summary.rootPath)-\(scan.summary.cloneSavingsBytes)"
            if dismissedInsightID != id {
                return StorageInsight(
                    id: id,
                    icon: "doc.on.doc",
                    message: "APFS Copy-on-Write clones are saving \(Self.formatBytes(scan.summary.cloneSavingsBytes)) of real SSD space here.",
                    actionLabel: nil,
                    actionKind: nil
                )
            }
        }

        if let topChild = scan.rootNode.children.first, scan.summary.totalPhysicalBytes > 0 {
            let pct = Int((Double(topChild.physicalBytes) / Double(scan.summary.totalPhysicalBytes)) * 100)
            if pct >= 35 {
                let id = "hotspot-\(topChild.path)-\(topChild.physicalBytes)"
                if dismissedInsightID != id {
                    return StorageInsight(
                        id: id,
                        icon: "flame.fill",
                        message: "Top hotspot: \(topChild.name) uses \(Self.formatBytes(topChild.physicalBytes)) (\(pct)% of this folder).",
                        actionLabel: "Inspect",
                        actionKind: .inspectPath(topChild.path)
                    )
                }
            }
        }

        if let vol = volumeInfo, vol.purgeableBytes >= 1_000_000_000 {
            let id = "purgeable-\(vol.purgeableBytes)"
            if dismissedInsightID != id {
                return StorageInsight(
                    id: id,
                    icon: "clock.arrow.circlepath",
                    message: "macOS holds \(Self.formatBytes(vol.purgeableBytes)) of purgeable space & local snapshots.",
                    actionLabel: nil,
                    actionKind: nil
                )
            }
        }
        return nil
    }

    func performInsightAction(_ insight: StorageInsight) {
        Haptics.tap()
        guard let kind = insight.actionKind else { return }
        switch kind {
        case .openCategories:
            activeSection = .categories
        case .openDuplicates:
            activeSection = .duplicates
        case .inspectPath(let path):
            activeSection = .spaceMap
            selectedPath = path
            if let root = scanResult?.rootNode,
               let node = Self.findNode(in: root, path: path),
               node.isDirectory && !node.children.isEmpty {
                zoomPath = path
            }
        case .openCollector:
            isCollectorPresented = true
        }
    }

    static func humanScaleAnalogy(for bytes: Int64) -> String? {
        if bytes >= 100_000_000_000 {
            let games = max(1, Int(bytes / 75_000_000_000))
            return "≈ \(games) AAA game\(games == 1 ? "" : "s")"
        }
        if bytes >= 10_000_000_000 {
            let hours = max(1, Int(bytes / 21_000_000_000))
            return "≈ \(hours) hr\(hours == 1 ? "" : "s") of 4K ProRes"
        }
        if bytes >= 500_000_000 {
            let photos = max(1, Int(bytes / 3_500_000))
            return "≈ \(photos.formatted()) iPhone photos"
        }
        if bytes >= 50_000_000 {
            let tracks = max(1, Int(bytes / 30_000_000))
            return "≈ \(tracks.formatted()) lossless tracks"
        }
        return nil
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Folder"
        panel.directoryURL = URL(fileURLWithPath: scanPath)
        if panel.runModal() == .OK, let url = panel.url {
            scanPath = url.path
            Task {
                await runScan()
                if activeSection == .duplicates {
                    await runDuplicateScan()
                }
            }
        }
    }

    func runScan() async {
        let target = scanPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        isScanning = true
        errorMessage = nil
        do {
            let result = try await Task.detached(priority: .userInitiated) { [scanner, historyStore] in
                let res = try await scanner.scan(rootPath: target, maxDepth: 6)
                historyStore.recordSnapshot(from: res)
                return res
            }.value
            scanResult = result
            volumeInfo = result.hiddenSpace
            zoomPath = result.rootNode.path
            selectedPath = result.rootNode.children.first?.path ?? result.rootNode.path
            if activeSection == .growthDiff {
                await loadDiff()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isScanning = false
    }

    func runDuplicateScan() async {
        let target = scanPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return }
        isScanningDupes = true
        errorMessage = nil
        let minSize = dupeMinSizeBytes
        do {
            let report = try await Task.detached(priority: .userInitiated) { [duplicateFinder] in
                try await duplicateFinder.findDuplicates(
                    rootPath: target,
                    options: DuplicateFinder.Options(minSizeBytes: minSize, maxGroups: 300, skipAppBundles: true)
                )
            }.value
            duplicateReport = report
        } catch {
            errorMessage = error.localizedDescription
        }
        isScanningDupes = false
    }

    func loadDiff() async {
        let root = scanResult?.summary.rootPath ?? scanPath
        let window = diffWindow
        let report = await Task.detached(priority: .userInitiated) { [historyStore] in
            historyStore.computeDiff(rootPath: root, window: window)
        }.value
        diffReport = report
    }

    func loadAppsAndOrphans(force: Bool = false) async {
        if appsReport != nil && !force { return }
        isLoadingApps = true
        let report = await Task.detached(priority: .userInitiated) { [uninstaller] in
            uninstaller.scanAppsAndOrphans()
        }.value
        appsReport = report
        isLoadingApps = false
    }

    func stage(_ action: CollectorAction) {
        if stagedActions.contains(where: { $0.path == action.path && $0.kind == action.kind }) {
            return
        }
        stagedActions.append(action)
    }

    func unstage(path: String, kind: CollectorActionKind) {
        stagedActions.removeAll { $0.path == path && $0.kind == kind }
    }

    func refreshDryRun() {
        if stagedActions.isEmpty {
            dryRunReport = nil
            return
        }
        dryRunReport = collector.dryRun(actions: stagedActions, skipTrash: skipTrash)
    }

    func executeCollector(confirmPermanent: Bool) async {
        guard !stagedActions.isEmpty else { return }
        isExecutingCollector = true
        errorMessage = nil
        let actions = stagedActions
        let skip = skipTrash
        let result = await Task.detached(priority: .userInitiated) { [collector] in
            collector.execute(actions: actions, skipTrash: skip, confirmPermanentDelete: confirmPermanent)
        }.value

        isCollectorPresented = false
        stagedActions.removeAll()
        dryRunReport = nil
        isExecutingCollector = false
        if result.totalReclaimedBytes > 0 {
            lastReclaimedBytes = result.totalReclaimedBytes
            celebrationTrigger += 1
            Haptics.success()
        }
        statusMessage = "Cleanup complete: reclaimed \(Self.formatBytes(result.totalReclaimedBytes)) (\(result.succeededCount) succeeded, \(result.failedCount) failed)."

        await runScan()
        if activeSection == .duplicates {
            await runDuplicateScan()
        }
        if activeSection == .appsOrphans {
            await loadAppsAndOrphans(force: true)
        }
    }

    func revealInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func quickLook(_ path: String) {
        _ = SystemActions.quickLook(path: path)
    }

    func runQuickFind() async {
        let trimmed = quickFindQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            quickFindReport = nil
            selectedQuickFindPath = nil
            return
        }
        isSearchingQuickFind = true
        let scope = quickFindScopeToFolder ? scanPath : nil
        let report = await Task.detached(priority: .userInitiated) { [quickFindEngine] in
            await quickFindEngine.search(query: trimmed, options: QuickFindEngine.Options(scopePath: scope, limit: 60))
        }.value
        quickFindReport = report
        selectedQuickFindPath = report.results.first?.path
        isSearchingQuickFind = false
    }

    func openFile(_ path: String) {
        _ = SystemActions.openFile(path: path)
    }

    func copyPath(_ path: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        statusMessage = "Copied path to clipboard."
    }

    func sendToOpenDialog(_ path: String) {
        let ok = SystemActions.sendToOpenDialog(path: path)
        if !ok {
            errorMessage = "Send to Open Dialog requires Accessibility permission in System Settings > Privacy & Security."
        }
    }

    func inspectFolderInSpaceMap(_ folderPath: String) {
        scanPath = folderPath
        activeSection = .spaceMap
        Task { await runScan() }
    }

    func loadConnectedDrives() async {
        isLoadingDrives = true
        let inspector = self.driveInspector
        let drives = await Task.detached(priority: .utility) {
            inspector.inspectConnectedDrives()
        }.value
        connectedDrives = drives
        if selectedDriveMount == nil || !drives.contains(where: { $0.mountPoint == selectedDriveMount }) {
            selectedDriveMount = drives.first?.mountPoint
        }
        isLoadingDrives = false
    }

    func scanDrive(_ drive: ConnectedDriveInfo) {
        Haptics.tap()
        scanPath = drive.mountPoint == "/" ? FileManager.default.homeDirectoryForCurrentUser.path : drive.mountPoint
        activeSection = .spaceMap
        Task { await runScan() }
    }

    func ejectDrive(_ drive: ConnectedDriveInfo) {
        guard drive.isEjectable && drive.mountPoint != "/" else { return }
        let ok = DriveHealthInspector.ejectVolume(mountPoint: drive.mountPoint)
        if ok {
            Haptics.success()
            statusMessage = "Ejected \(drive.volumeName) safely."
            Task { await loadConnectedDrives() }
        } else {
            errorMessage = "Could not eject \(drive.volumeName). Make sure no files are in use."
        }
    }

    func focusSearch() {
        if activeSection == .quickFind {
            quickFindFocusNonce += 1
        } else {
            filterFocusNonce += 1
        }
    }

    func pivotToQuickFind(query: String? = nil) {
        let q = (query ?? filterQuery).trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            quickFindQuery = q
        }
        activeSection = .quickFind
        quickFindFocusNonce += 1
        if !quickFindQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Task { await runQuickFind() }
        }
    }

    static func searchNodes(in root: FileNode, query: String, limit: Int = 40) -> [FileNode] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        var matches: [FileNode] = []

        func walk(_ node: FileNode) {
            if matches.count >= limit * 3 { return }
            if node.path != root.path {
                if node.name.lowercased().contains(q)
                    || node.path.lowercased().contains(q)
                    || (node.ruleName?.lowercased().contains(q) ?? false) {
                    matches.append(node)
                }
            }
            for child in node.children {
                walk(child)
            }
        }

        walk(root)
        matches.sort {
            let aNameMatch = $0.name.lowercased().contains(q)
            let bNameMatch = $1.name.lowercased().contains(q)
            if aNameMatch != bNameMatch { return aNameMatch }
            return $0.physicalBytes > $1.physicalBytes
        }
        return Array(matches.prefix(limit))
    }

    func refreshSemanticStats() {
        semanticStats = semanticStore.stats()
    }

    func chooseFolderToIndex() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Index Folder"
        panel.directoryURL = URL(fileURLWithPath: scanPath)
        if panel.runModal() == .OK, let url = panel.url {
            Task { await indexSemanticFolder(url.path) }
        }
    }

    func indexSemanticFolder(_ folderPath: String? = nil) async {
        let target = folderPath ?? scanPath
        guard !target.isEmpty, !isIndexingSemantic else { return }
        isIndexingSemantic = true
        semanticProgress = nil
        let store = self.semanticStore
        let reportProgress: @Sendable (SemanticIndexProgress) -> Void = { [weak self] prog in
            Task { @MainActor in
                self?.semanticProgress = prog
            }
        }
        let progress = await Task.detached(priority: .utility) {
            store.indexDirectory(rootPath: target, enableOCR: true, maxFiles: 3000, onProgress: reportProgress)
        }.value
        semanticProgress = progress
        semanticStats = semanticStore.stats()
        isIndexingSemantic = false
        statusMessage = "Indexed \(progress.indexedFiles) file(s) (\(progress.ocrFiles) OCR, \(progress.skippedUnchanged) unchanged) in \(progress.durationMs) ms."
        if !quickFindQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            await runQuickFind()
        }
    }

    func indexDefaultFolders() async {
        guard !isIndexingSemantic else { return }
        isIndexingSemantic = true
        semanticProgress = nil
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let roots = ["Documents", "Desktop", "Downloads"]
            .map { "\(home)/\($0)" }
            .filter { FileManager.default.fileExists(atPath: $0) }

        var totalIndexed = 0
        var totalOCR = 0
        let store = self.semanticStore
        let reportProgress: @Sendable (SemanticIndexProgress) -> Void = { [weak self] prog in
            Task { @MainActor in
                self?.semanticProgress = prog
            }
        }
        for root in roots {
            let prog = await Task.detached(priority: .utility) {
                store.indexDirectory(rootPath: root, enableOCR: true, maxFiles: 2000, onProgress: reportProgress)
            }.value
            totalIndexed += prog.indexedFiles
            totalOCR += prog.ocrFiles
        }
        semanticStats = semanticStore.stats()
        isIndexingSemantic = false
        statusMessage = "Semantic index updated: \(totalIndexed) new/updated file(s) (\(totalOCR) OCR). Total indexed: \(semanticStats.indexedFileCount)."
        if !quickFindQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            await runQuickFind()
        }
    }

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func findNode(in root: FileNode, path: String) -> FileNode? {
        if root.path == path { return root }
        for child in root.children {
            if path == child.path || path.hasPrefix(child.path + "/") || root.path == "/" {
                if let found = findNode(in: child, path: path) {
                    return found
                }
            }
        }
        return nil
    }

    static func resolveTrail(from root: FileNode, to targetPath: String) -> [FileNode] {
        var trail: [FileNode] = [root]
        if root.path == targetPath { return trail }
        var current = root
        while current.path != targetPath {
            guard let next = current.children.first(where: { targetPath == $0.path || targetPath.hasPrefix($0.path + "/") }) else {
                break
            }
            trail.append(next)
            current = next
        }
        return trail
    }
}
