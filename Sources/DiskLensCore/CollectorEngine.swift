import Foundation

public final class CollectorEngine: Sendable {
    private let safetyGuard: SafetyGuard
    private let snapshotInspector: HiddenSpaceInspector

    public init(safetyGuard: SafetyGuard, snapshotInspector: HiddenSpaceInspector = HiddenSpaceInspector()) {
        self.safetyGuard = safetyGuard
        self.snapshotInspector = snapshotInspector
    }

    public func dryRun(actions: [CollectorAction], skipTrash: Bool = false) -> DryRunReport {
        var approved: [CollectorAction] = []
        var blocked: [BlockedAction] = []
        var totalBytes: Int64 = 0
        var commands: [String] = []

        for action in actions {
            let validation = safetyGuard.validate(action: action)
            if !validation.allowed {
                blocked.append(BlockedAction(path: action.path, reason: validation.reason ?? "Blocked by safety guard"))
                continue
            }

            if action.kind != .purgeSnapshot && !FileManager.default.fileExists(atPath: action.path) {
                blocked.append(BlockedAction(path: action.path, reason: "Path no longer exists on disk."))
                continue
            }

            approved.append(action)
            totalBytes += max(0, action.estimatedBytes)

            switch action.kind {
            case .trash:
                if skipTrash {
                    commands.append("rm -rf \"\(action.path)\"")
                } else {
                    commands.append("trash \"\(action.path)\"")
                }
            case .delete:
                commands.append("rm -rf \"\(action.path)\"")
            case .evict:
                commands.append("brctl evict \"\(action.path)\"")
            case .purgeSnapshot:
                commands.append("tmutil deletelocalsnapshots \(action.path)")
            }
        }

        return DryRunReport(
            approvedActions: approved,
            blockedActions: blocked,
            totalEstimatedBytes: totalBytes,
            cliCommands: commands
        )
    }

    public func execute(
        actions: [CollectorAction],
        skipTrash: Bool = false,
        confirmPermanentDelete: Bool = false
    ) -> CleanupExecutionResult {
        if skipTrash && !confirmPermanentDelete {
            let failed = actions.map {
                ActionExecutionItem(
                    path: $0.path,
                    kind: $0.kind,
                    succeeded: false,
                    reclaimedBytes: 0,
                    message: "Permanent deletion (Skip Trash) requires explicit confirmation."
                )
            }
            return CleanupExecutionResult(results: failed, totalReclaimedBytes: 0, succeededCount: 0, failedCount: failed.count)
        }

        var items: [ActionExecutionItem] = []
        var totalReclaimed: Int64 = 0
        var okCount = 0
        var failCount = 0

        for action in actions {
            let validation = safetyGuard.validate(action: action)
            if !validation.allowed {
                items.append(ActionExecutionItem(
                    path: action.path,
                    kind: action.kind,
                    succeeded: false,
                    reclaimedBytes: 0,
                    message: validation.reason ?? "Blocked by safety guard"
                ))
                failCount += 1
                continue
            }

            switch action.kind {
            case .purgeSnapshot:
                let purge = snapshotInspector.purgeSnapshot(dateString: action.path, dryRun: false)
                items.append(ActionExecutionItem(
                    path: action.path,
                    kind: .purgeSnapshot,
                    succeeded: purge.succeeded,
                    reclaimedBytes: purge.succeeded ? action.estimatedBytes : 0,
                    message: purge.message
                ))
                if purge.succeeded {
                    okCount += 1
                    totalReclaimed += action.estimatedBytes
                } else {
                    failCount += 1
                }

            case .evict:
                let url = URL(fileURLWithPath: action.path)
                do {
                    try FileManager.default.evictUbiquitousItem(at: url)
                    items.append(ActionExecutionItem(
                        path: action.path,
                        kind: .evict,
                        succeeded: true,
                        reclaimedBytes: action.estimatedBytes,
                        message: "Evicted local copy while preserving cloud file."
                    ))
                    okCount += 1
                    totalReclaimed += action.estimatedBytes
                } catch {
                    items.append(ActionExecutionItem(
                        path: action.path,
                        kind: .evict,
                        succeeded: false,
                        reclaimedBytes: 0,
                        message: "Eviction unavailable for this path: \(error.localizedDescription)"
                    ))
                    failCount += 1
                }

            case .trash, .delete:
                let url = URL(fileURLWithPath: action.path)
                let preSize = FastFileSystem.measurePhysicalBytes(at: action.path)
                let shouldPermanent = skipTrash || action.kind == .delete
                do {
                    if shouldPermanent {
                        try FileManager.default.removeItem(at: url)
                        items.append(ActionExecutionItem(
                            path: action.path,
                            kind: .delete,
                            succeeded: true,
                            reclaimedBytes: max(preSize, action.estimatedBytes),
                            message: "Permanently deleted item."
                        ))
                    } else {
                        var resultingURL: NSURL?
                        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
                        items.append(ActionExecutionItem(
                            path: action.path,
                            kind: .trash,
                            succeeded: true,
                            reclaimedBytes: max(preSize, action.estimatedBytes),
                            message: "Moved to macOS Trash (reversible)."
                        ))
                    }
                    okCount += 1
                    totalReclaimed += max(preSize, action.estimatedBytes)
                } catch {
                    items.append(ActionExecutionItem(
                        path: action.path,
                        kind: action.kind,
                        succeeded: false,
                        reclaimedBytes: 0,
                        message: error.localizedDescription
                    ))
                    failCount += 1
                }
            }
        }

        return CleanupExecutionResult(
            results: items,
            totalReclaimedBytes: totalReclaimed,
            succeededCount: okCount,
            failedCount: failCount
        )
    }
}
