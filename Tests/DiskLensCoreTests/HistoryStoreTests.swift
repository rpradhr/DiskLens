import XCTest
import Foundation
@testable import DiskLensCore

final class HistoryStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskLensHistoryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testMultiDayGrowthDiffAndPruning() throws {
        let dbPath = tempDir.appendingPathComponent("history.sqlite").path
        let store = HistoryStore(dbPath: dbPath)
        let rootPath = "/tmp/mock-root"
        let now = Date()

        func makeScan(simBytes: Int64, cursorBytes: Int64, at date: Date) -> ScanResult {
            let simNode = FileNode(name: "CoreSimulator", path: "\(rootPath)/CoreSimulator", isDirectory: true, physicalBytes: simBytes, logicalBytes: simBytes, safetyTier: .safeToPurge, ruleName: "Xcode CoreSimulator")
            let cursorNode = FileNode(name: "Cursor", path: "\(rootPath)/Cursor", isDirectory: true, physicalBytes: cursorBytes, logicalBytes: cursorBytes, safetyTier: .regenerableCache, ruleName: "Cursor Cache")
            let total = simBytes + cursorBytes
            let root = FileNode(name: "mock-root", path: rootPath, isDirectory: true, physicalBytes: total, logicalBytes: total, children: [simNode, cursorNode])
            return ScanResult(
                summary: ScanSummary(rootPath: rootPath, totalPhysicalBytes: total, totalLogicalBytes: total, cloneSavingsBytes: 0, hardLinkDedupeBytes: 0, fileCount: 10, directoryCount: 3, durationMs: 5, scannedAt: date.timeIntervalSince1970),
                rootNode: root,
                categoryMatches: [],
                hiddenSpace: HiddenSpaceInfo(volumeTotalBytes: 1000, volumeAvailableBytes: 500, volumeUsedBytes: 500, purgeableBytes: 0, localSnapshots: [], restrictedPathsCount: 0)
            )
        }

        // 100 days ago (should be pruned)
        store.recordSnapshot(from: makeScan(simBytes: 1_000, cursorBytes: 1_000, at: now.addingTimeInterval(-100 * 86400)), at: now.addingTimeInterval(-100 * 86400))
        // 8 days ago
        store.recordSnapshot(from: makeScan(simBytes: 1_000_000, cursorBytes: 500_000, at: now.addingTimeInterval(-8 * 86400)), at: now.addingTimeInterval(-8 * 86400))
        // 25 hours ago
        store.recordSnapshot(from: makeScan(simBytes: 2_000_000, cursorBytes: 600_000, at: now.addingTimeInterval(-25 * 3600)), at: now.addingTimeInterval(-25 * 3600))
        // Now
        store.recordSnapshot(from: makeScan(simBytes: 12_000_000, cursorBytes: 1_600_000, at: now), at: now)

        store.pruneOlderThan(days: 90, referenceDate: now)

        let diff24h = store.computeDiff(rootPath: rootPath, window: "24h", referenceDate: now)
        XCTAssertEqual(diff24h.snapshotCount, 3)
        XCTAssertEqual(diff24h.entries.first?.name, "CoreSimulator")
        XCTAssertEqual(diff24h.entries.first?.deltaBytes, 10_000_000)

        let diff7d = store.computeDiff(rootPath: rootPath, window: "7d", referenceDate: now)
        XCTAssertEqual(diff7d.totalDeltaBytes, 12_100_000)
        XCTAssertLessThan(diff7d.dbSizeBytes, 5 * 1024 * 1024)
    }
}
