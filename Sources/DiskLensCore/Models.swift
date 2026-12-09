import Foundation

public enum SafetyTier: String, Codable, Sendable, CaseIterable {
    case regenerableCache = "regenerable_cache"
    case safeToPurge = "safe_to_purge"
    case evictLocalOnly = "evict_local_only"
    case userDataCaution = "user_data_caution"

    public var label: String {
        switch self {
        case .regenerableCache: return "Regenerable Cache"
        case .safeToPurge: return "Safe to Purge"
        case .evictLocalOnly: return "Evict Local Copy Only"
        case .userDataCaution: return "User Data - Caution"
        }
    }
}

public enum RuleCategory: String, Codable, Sendable, CaseIterable {
    case developer
    case ai
    case containers
    case macos
    case cloud
}

public struct RuleDefinition: Codable, Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let category: RuleCategory
    public let safetyTier: SafetyTier
    public let pathPatterns: [String]
    public let plainEnglishReason: String
    public let rebuildsAutomatically: Bool
    public let evictOnly: Bool
    public let cliHint: String?

    public init(
        id: String,
        name: String,
        category: RuleCategory,
        safetyTier: SafetyTier,
        pathPatterns: [String],
        plainEnglishReason: String,
        rebuildsAutomatically: Bool,
        evictOnly: Bool,
        cliHint: String? = nil
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.safetyTier = safetyTier
        self.pathPatterns = pathPatterns
        self.plainEnglishReason = plainEnglishReason
        self.rebuildsAutomatically = rebuildsAutomatically
        self.evictOnly = evictOnly
        self.cliHint = cliHint
    }
}

public struct RuleRegistryFile: Codable, Sendable {
    public let version: String
    public let updatedAt: String
    public let rules: [RuleDefinition]
}

public struct RuleMatch: Codable, Sendable, Identifiable {
    public var id: String { "\(rule.id)::\(matchedPath)" }
    public let rule: RuleDefinition
    public let matchedPath: String
    public let physicalBytes: Int64
    public let logicalBytes: Int64
    public let lastAccessedAt: TimeInterval?
    public let itemCount: Int

    public init(
        rule: RuleDefinition,
        matchedPath: String,
        physicalBytes: Int64,
        logicalBytes: Int64,
        lastAccessedAt: TimeInterval?,
        itemCount: Int
    ) {
        self.rule = rule
        self.matchedPath = matchedPath
        self.physicalBytes = physicalBytes
        self.logicalBytes = logicalBytes
        self.lastAccessedAt = lastAccessedAt
        self.itemCount = itemCount
    }
}

public struct FileNode: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let physicalBytes: Int64
    public let logicalBytes: Int64
    public let cloneSavingsBytes: Int64
    public let fileCount: Int
    public let lastAccessedAt: TimeInterval?
    public let lastModifiedAt: TimeInterval?
    public let safetyTier: SafetyTier?
    public let ruleId: String?
    public let ruleName: String?
    public let ruleReason: String?
    public let evictOnly: Bool
    public let children: [FileNode]

    public init(
        name: String,
        path: String,
        isDirectory: Bool,
        physicalBytes: Int64,
        logicalBytes: Int64,
        cloneSavingsBytes: Int64 = 0,
        fileCount: Int = 1,
        lastAccessedAt: TimeInterval? = nil,
        lastModifiedAt: TimeInterval? = nil,
        safetyTier: SafetyTier? = nil,
        ruleId: String? = nil,
        ruleName: String? = nil,
        ruleReason: String? = nil,
        evictOnly: Bool = false,
        children: [FileNode] = []
    ) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.physicalBytes = physicalBytes
        self.logicalBytes = logicalBytes
        self.cloneSavingsBytes = cloneSavingsBytes
        self.fileCount = fileCount
        self.lastAccessedAt = lastAccessedAt
        self.lastModifiedAt = lastModifiedAt
        self.safetyTier = safetyTier
        self.ruleId = ruleId
        self.ruleName = ruleName
        self.ruleReason = ruleReason
        self.evictOnly = evictOnly
        self.children = children
    }

    public func pruned(maxDepth: Int, currentDepth: Int = 0) -> FileNode {
        let prunedChildren: [FileNode] = currentDepth < maxDepth
            ? children.map { $0.pruned(maxDepth: maxDepth, currentDepth: currentDepth + 1) }
            : []
        return FileNode(
            name: name,
            path: path,
            isDirectory: isDirectory,
            physicalBytes: physicalBytes,
            logicalBytes: logicalBytes,
            cloneSavingsBytes: cloneSavingsBytes,
            fileCount: fileCount,
            lastAccessedAt: lastAccessedAt,
            lastModifiedAt: lastModifiedAt,
            safetyTier: safetyTier,
            ruleId: ruleId,
            ruleName: ruleName,
            ruleReason: ruleReason,
            evictOnly: evictOnly,
            children: prunedChildren
        )
    }
}

public struct LocalSnapshot: Codable, Sendable, Identifiable {
    public var id: String { name }
    public let dateString: String
    public let name: String

    public init(dateString: String, name: String) {
        self.dateString = dateString
        self.name = name
    }
}

public struct HiddenSpaceInfo: Codable, Sendable {
    public let volumeTotalBytes: Int64
    public let volumeAvailableBytes: Int64
    public let volumeUsedBytes: Int64
    public let purgeableBytes: Int64
    public let localSnapshots: [LocalSnapshot]
    public let restrictedPathsCount: Int

    public init(
        volumeTotalBytes: Int64,
        volumeAvailableBytes: Int64,
        volumeUsedBytes: Int64,
        purgeableBytes: Int64,
        localSnapshots: [LocalSnapshot],
        restrictedPathsCount: Int
    ) {
        self.volumeTotalBytes = volumeTotalBytes
        self.volumeAvailableBytes = volumeAvailableBytes
        self.volumeUsedBytes = volumeUsedBytes
        self.purgeableBytes = purgeableBytes
        self.localSnapshots = localSnapshots
        self.restrictedPathsCount = restrictedPathsCount
    }
}

public struct ScanSummary: Codable, Sendable {
    public let rootPath: String
    public let totalPhysicalBytes: Int64
    public let totalLogicalBytes: Int64
    public let cloneSavingsBytes: Int64
    public let hardLinkDedupeBytes: Int64
    public let fileCount: Int
    public let directoryCount: Int
    public let durationMs: Int
    public let scannedAt: TimeInterval

    public init(
        rootPath: String,
        totalPhysicalBytes: Int64,
        totalLogicalBytes: Int64,
        cloneSavingsBytes: Int64,
        hardLinkDedupeBytes: Int64,
        fileCount: Int,
        directoryCount: Int,
        durationMs: Int,
        scannedAt: TimeInterval
    ) {
        self.rootPath = rootPath
        self.totalPhysicalBytes = totalPhysicalBytes
        self.totalLogicalBytes = totalLogicalBytes
        self.cloneSavingsBytes = cloneSavingsBytes
        self.hardLinkDedupeBytes = hardLinkDedupeBytes
        self.fileCount = fileCount
        self.directoryCount = directoryCount
        self.durationMs = durationMs
        self.scannedAt = scannedAt
    }
}

public struct ScanResult: Codable, Sendable {
    public let summary: ScanSummary
    public let rootNode: FileNode
    public let categoryMatches: [RuleMatch]
    public let hiddenSpace: HiddenSpaceInfo

    public init(
        summary: ScanSummary,
        rootNode: FileNode,
        categoryMatches: [RuleMatch],
        hiddenSpace: HiddenSpaceInfo
    ) {
        self.summary = summary
        self.rootNode = rootNode
        self.categoryMatches = categoryMatches
        self.hiddenSpace = hiddenSpace
    }
}

public struct GrowthDiffEntry: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let previousBytes: Int64
    public let currentBytes: Int64
    public let deltaBytes: Int64
    public let percentChange: Double
    public let safetyTier: SafetyTier?
    public let ruleName: String?

    public init(
        path: String,
        name: String,
        previousBytes: Int64,
        currentBytes: Int64,
        deltaBytes: Int64,
        percentChange: Double,
        safetyTier: SafetyTier? = nil,
        ruleName: String? = nil
    ) {
        self.path = path
        self.name = name
        self.previousBytes = previousBytes
        self.currentBytes = currentBytes
        self.deltaBytes = deltaBytes
        self.percentChange = percentChange
        self.safetyTier = safetyTier
        self.ruleName = ruleName
    }
}

public struct GrowthDiffReport: Codable, Sendable {
    public let window: String
    public let rootPath: String
    public let fromTimestamp: TimeInterval?
    public let toTimestamp: TimeInterval?
    public let totalDeltaBytes: Int64
    public let entries: [GrowthDiffEntry]
    public let snapshotCount: Int
    public let dbSizeBytes: Int64

    public init(
        window: String,
        rootPath: String,
        fromTimestamp: TimeInterval?,
        toTimestamp: TimeInterval?,
        totalDeltaBytes: Int64,
        entries: [GrowthDiffEntry],
        snapshotCount: Int,
        dbSizeBytes: Int64
    ) {
        self.window = window
        self.rootPath = rootPath
        self.fromTimestamp = fromTimestamp
        self.toTimestamp = toTimestamp
        self.totalDeltaBytes = totalDeltaBytes
        self.entries = entries
        self.snapshotCount = snapshotCount
        self.dbSizeBytes = dbSizeBytes
    }
}

public struct AssociatedArtifact: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let kind: String
    public let path: String
    public let physicalBytes: Int64

    public init(kind: String, path: String, physicalBytes: Int64) {
        self.kind = kind
        self.path = path
        self.physicalBytes = physicalBytes
    }
}

public struct AppBundleInfo: Codable, Sendable, Identifiable {
    public var id: String { appPath }
    public let name: String
    public let bundleId: String
    public let version: String?
    public let appPath: String
    public let appBytes: Int64
    public let associatedPaths: [AssociatedArtifact]
    public let totalBytes: Int64

    public init(
        name: String,
        bundleId: String,
        version: String?,
        appPath: String,
        appBytes: Int64,
        associatedPaths: [AssociatedArtifact],
        totalBytes: Int64
    ) {
        self.name = name
        self.bundleId = bundleId
        self.version = version
        self.appPath = appPath
        self.appBytes = appBytes
        self.associatedPaths = associatedPaths
        self.totalBytes = totalBytes
    }
}

public struct OrphanItem: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let name: String
    public let bundleId: String
    public let path: String
    public let category: String
    public let physicalBytes: Int64
    public let lastModifiedAt: TimeInterval?

    public init(
        name: String,
        bundleId: String,
        path: String,
        category: String,
        physicalBytes: Int64,
        lastModifiedAt: TimeInterval?
    ) {
        self.name = name
        self.bundleId = bundleId
        self.path = path
        self.category = category
        self.physicalBytes = physicalBytes
        self.lastModifiedAt = lastModifiedAt
    }
}

public struct AppsAndOrphansReport: Codable, Sendable {
    public let apps: [AppBundleInfo]
    public let orphans: [OrphanItem]

    public init(apps: [AppBundleInfo], orphans: [OrphanItem]) {
        self.apps = apps
        self.orphans = orphans
    }
}

public enum CollectorActionKind: String, Codable, Sendable {
    case trash
    case delete
    case evict
    case purgeSnapshot = "purge_snapshot"
}

public struct CollectorAction: Codable, Sendable, Identifiable {
    public var id: String { "\(kind.rawValue)::\(path)" }
    public let kind: CollectorActionKind
    public let path: String
    public let label: String
    public let estimatedBytes: Int64
    public let safetyTier: SafetyTier?

    public init(
        kind: CollectorActionKind,
        path: String,
        label: String,
        estimatedBytes: Int64,
        safetyTier: SafetyTier? = nil
    ) {
        self.kind = kind
        self.path = path
        self.label = label
        self.estimatedBytes = estimatedBytes
        self.safetyTier = safetyTier
    }
}

public struct BlockedAction: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let reason: String

    public init(path: String, reason: String) {
        self.path = path
        self.reason = reason
    }
}

public struct DryRunReport: Codable, Sendable {
    public let approvedActions: [CollectorAction]
    public let blockedActions: [BlockedAction]
    public let totalEstimatedBytes: Int64
    public let cliCommands: [String]

    public init(
        approvedActions: [CollectorAction],
        blockedActions: [BlockedAction],
        totalEstimatedBytes: Int64,
        cliCommands: [String]
    ) {
        self.approvedActions = approvedActions
        self.blockedActions = blockedActions
        self.totalEstimatedBytes = totalEstimatedBytes
        self.cliCommands = cliCommands
    }
}

public struct ActionExecutionItem: Codable, Sendable {
    public let path: String
    public let kind: CollectorActionKind
    public let succeeded: Bool
    public let reclaimedBytes: Int64
    public let message: String

    public init(path: String, kind: CollectorActionKind, succeeded: Bool, reclaimedBytes: Int64, message: String) {
        self.path = path
        self.kind = kind
        self.succeeded = succeeded
        self.reclaimedBytes = reclaimedBytes
        self.message = message
    }
}

public struct CleanupExecutionResult: Codable, Sendable {
    public let results: [ActionExecutionItem]
    public let totalReclaimedBytes: Int64
    public let succeededCount: Int
    public let failedCount: Int

    public init(results: [ActionExecutionItem], totalReclaimedBytes: Int64, succeededCount: Int, failedCount: Int) {
        self.results = results
        self.totalReclaimedBytes = totalReclaimedBytes
        self.succeededCount = succeededCount
        self.failedCount = failedCount
    }
}

public struct DuplicateFileItem: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let directory: String
    public let logicalBytes: Int64
    public let physicalBytes: Int64
    public let lastModifiedAt: TimeInterval?
    public let isAPFSClone: Bool
    public let isSuggestedKeep: Bool

    public init(
        path: String,
        name: String,
        directory: String,
        logicalBytes: Int64,
        physicalBytes: Int64,
        lastModifiedAt: TimeInterval?,
        isAPFSClone: Bool,
        isSuggestedKeep: Bool
    ) {
        self.path = path
        self.name = name
        self.directory = directory
        self.logicalBytes = logicalBytes
        self.physicalBytes = physicalBytes
        self.lastModifiedAt = lastModifiedAt
        self.isAPFSClone = isAPFSClone
        self.isSuggestedKeep = isSuggestedKeep
    }
}

public struct DuplicateGroup: Codable, Sendable, Identifiable {
    public var id: String { sha256 }
    public let sha256: String
    public let fileSizeBytes: Int64
    public let physicalBytesPerCopy: Int64
    public let reclaimableBytes: Int64
    public let apfsCloneCount: Int
    public let files: [DuplicateFileItem]

    public init(
        sha256: String,
        fileSizeBytes: Int64,
        physicalBytesPerCopy: Int64,
        reclaimableBytes: Int64,
        apfsCloneCount: Int,
        files: [DuplicateFileItem]
    ) {
        self.sha256 = sha256
        self.fileSizeBytes = fileSizeBytes
        self.physicalBytesPerCopy = physicalBytesPerCopy
        self.reclaimableBytes = reclaimableBytes
        self.apfsCloneCount = apfsCloneCount
        self.files = files
    }
}

public struct DuplicateScanReport: Codable, Sendable {
    public let rootPath: String
    public let minSizeBytes: Int64
    public let scannedFilesCount: Int
    public let candidateFilesCount: Int
    public let hashedFilesCount: Int
    public let groupCount: Int
    public let totalDuplicateFiles: Int
    public let totalReclaimableBytes: Int64
    public let apfsCloneCount: Int
    public let durationMs: Int
    public let groups: [DuplicateGroup]

    public init(
        rootPath: String,
        minSizeBytes: Int64,
        scannedFilesCount: Int,
        candidateFilesCount: Int,
        hashedFilesCount: Int,
        groupCount: Int,
        totalDuplicateFiles: Int,
        totalReclaimableBytes: Int64,
        apfsCloneCount: Int,
        durationMs: Int,
        groups: [DuplicateGroup]
    ) {
        self.rootPath = rootPath
        self.minSizeBytes = minSizeBytes
        self.scannedFilesCount = scannedFilesCount
        self.candidateFilesCount = candidateFilesCount
        self.hashedFilesCount = hashedFilesCount
        self.groupCount = groupCount
        self.totalDuplicateFiles = totalDuplicateFiles
        self.totalReclaimableBytes = totalReclaimableBytes
        self.apfsCloneCount = apfsCloneCount
        self.durationMs = durationMs
        self.groups = groups
    }
}

public struct QuickFindResultItem: Codable, Sendable, Identifiable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let directory: String
    public let contentType: String?
    public let logicalBytes: Int64
    public let physicalBytes: Int64
    public let lastModifiedAt: TimeInterval?
    public let lastUsedAt: TimeInterval?
    public let isDirectory: Bool
    public let isApplication: Bool
    public let matchScore: Double
    public let matchReason: String
    public let snippet: String?

    public init(
        path: String,
        name: String,
        directory: String,
        contentType: String?,
        logicalBytes: Int64,
        physicalBytes: Int64,
        lastModifiedAt: TimeInterval?,
        lastUsedAt: TimeInterval?,
        isDirectory: Bool,
        isApplication: Bool,
        matchScore: Double,
        matchReason: String,
        snippet: String? = nil
    ) {
        self.path = path
        self.name = name
        self.directory = directory
        self.contentType = contentType
        self.logicalBytes = logicalBytes
        self.physicalBytes = physicalBytes
        self.lastModifiedAt = lastModifiedAt
        self.lastUsedAt = lastUsedAt
        self.isDirectory = isDirectory
        self.isApplication = isApplication
        self.matchScore = matchScore
        self.matchReason = matchReason
        self.snippet = snippet
    }
}

public struct QuickFindReport: Codable, Sendable {
    public let query: String
    public let scopePath: String?
    public let durationMs: Int
    public let totalCount: Int
    public let results: [QuickFindResultItem]

    public init(
        query: String,
        scopePath: String?,
        durationMs: Int,
        totalCount: Int,
        results: [QuickFindResultItem]
    ) {
        self.query = query
        self.scopePath = scopePath
        self.durationMs = durationMs
        self.totalCount = totalCount
        self.results = results
    }
}

public enum DriveHealthStatus: String, Codable, Sendable {
    case healthy
    case warning
    case critical

    public var label: String {
        switch self {
        case .healthy: return "Healthy"
        case .warning: return "Attention"
        case .critical: return "Critical"
        }
    }
}

public struct ConnectedDriveInfo: Codable, Sendable, Identifiable {
    public var id: String { mountPoint }
    public let volumeName: String
    public let mountPoint: String
    public let deviceNode: String
    public let filesystem: String
    public let protocolName: String
    public let deviceModel: String
    public let firmwareRevision: String?
    public let blockSize: Int
    public let isInternal: Bool
    public let isSolidState: Bool
    public let isEjectable: Bool
    public let isFileVaultEnabled: Bool
    public let trimSupported: Bool?
    public let smartStatus: String
    public let totalBytes: Int64
    public let usedBytes: Int64
    public let availableBytes: Int64
    public let purgeableBytes: Int64
    public let healthStatus: DriveHealthStatus
    public let healthScore: Int
    public let healthNotes: [String]

    public init(
        volumeName: String,
        mountPoint: String,
        deviceNode: String,
        filesystem: String,
        protocolName: String,
        deviceModel: String,
        firmwareRevision: String?,
        blockSize: Int,
        isInternal: Bool,
        isSolidState: Bool,
        isEjectable: Bool,
        isFileVaultEnabled: Bool,
        trimSupported: Bool?,
        smartStatus: String,
        totalBytes: Int64,
        usedBytes: Int64,
        availableBytes: Int64,
        purgeableBytes: Int64,
        healthStatus: DriveHealthStatus,
        healthScore: Int,
        healthNotes: [String]
    ) {
        self.volumeName = volumeName
        self.mountPoint = mountPoint
        self.deviceNode = deviceNode
        self.filesystem = filesystem
        self.protocolName = protocolName
        self.deviceModel = deviceModel
        self.firmwareRevision = firmwareRevision
        self.blockSize = blockSize
        self.isInternal = isInternal
        self.isSolidState = isSolidState
        self.isEjectable = isEjectable
        self.isFileVaultEnabled = isFileVaultEnabled
        self.trimSupported = trimSupported
        self.smartStatus = smartStatus
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.availableBytes = availableBytes
        self.purgeableBytes = purgeableBytes
        self.healthStatus = healthStatus
        self.healthScore = healthScore
        self.healthNotes = healthNotes
    }
}

public struct SemanticIndexStats: Codable, Sendable {
    public let dbPath: String
    public let indexedFileCount: Int
    public let ocrFileCount: Int
    public let vectorCount: Int
    public let totalIndexedBytes: Int64
    public let lastIndexedAt: TimeInterval?
    public let indexedRoots: [String]

    public init(
        dbPath: String,
        indexedFileCount: Int,
        ocrFileCount: Int,
        vectorCount: Int,
        totalIndexedBytes: Int64,
        lastIndexedAt: TimeInterval?,
        indexedRoots: [String]
    ) {
        self.dbPath = dbPath
        self.indexedFileCount = indexedFileCount
        self.ocrFileCount = ocrFileCount
        self.vectorCount = vectorCount
        self.totalIndexedBytes = totalIndexedBytes
        self.lastIndexedAt = lastIndexedAt
        self.indexedRoots = indexedRoots
    }
}

public struct SemanticIndexProgress: Codable, Sendable {
    public let rootPath: String
    public let scannedFiles: Int
    public let indexedFiles: Int
    public let skippedUnchanged: Int
    public let ocrFiles: Int
    public let currentFile: String?
    public let isComplete: Bool
    public let durationMs: Int

    public init(
        rootPath: String,
        scannedFiles: Int,
        indexedFiles: Int,
        skippedUnchanged: Int,
        ocrFiles: Int,
        currentFile: String?,
        isComplete: Bool,
        durationMs: Int
    ) {
        self.rootPath = rootPath
        self.scannedFiles = scannedFiles
        self.indexedFiles = indexedFiles
        self.skippedUnchanged = skippedUnchanged
        self.ocrFiles = ocrFiles
        self.currentFile = currentFile
        self.isComplete = isComplete
        self.durationMs = durationMs
    }
}

public struct SemanticSearchHit: Codable, Sendable {
    public let path: String
    public let name: String
    public let directory: String
    public let extractionKind: String
    public let snippet: String?
    public let ftsScore: Double
    public let semanticScore: Double
    public let combinedScore: Double
    public let matchReason: String
    public let mtime: TimeInterval
    public let size: Int64

    public init(
        path: String,
        name: String,
        directory: String,
        extractionKind: String,
        snippet: String?,
        ftsScore: Double,
        semanticScore: Double,
        combinedScore: Double,
        matchReason: String,
        mtime: TimeInterval,
        size: Int64
    ) {
        self.path = path
        self.name = name
        self.directory = directory
        self.extractionKind = extractionKind
        self.snippet = snippet
        self.ftsScore = ftsScore
        self.semanticScore = semanticScore
        self.combinedScore = combinedScore
        self.matchReason = matchReason
        self.mtime = mtime
        self.size = size
    }
}
