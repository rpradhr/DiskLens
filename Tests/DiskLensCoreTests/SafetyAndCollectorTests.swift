import XCTest
import Foundation
@testable import DiskLensCore

final class SafetyAndCollectorTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskLensSafetyTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testSIPProtectionBlocksSystemPaths() throws {
        let registry = try RuleRegistry.load()
        let guardEngine = SafetyGuard(ruleRegistry: registry)

        XCTAssertTrue(guardEngine.isSIPProtected("/"))
        XCTAssertTrue(guardEngine.isSIPProtected("/System"))
        XCTAssertTrue(guardEngine.isSIPProtected("/System/Library/CoreServices"))
        XCTAssertTrue(guardEngine.isSIPProtected("/usr/bin/swift"))
        XCTAssertFalse(guardEngine.isSIPProtected("/usr/local/bin"))
        XCTAssertFalse(guardEngine.isSIPProtected(tempDir.path))
    }

    func testCloudGuardBlocksRawDeletionAndDryRunWorks() throws {
        let registry = try RuleRegistry.load()
        let guardEngine = SafetyGuard(ruleRegistry: registry)
        let collector = CollectorEngine(safetyGuard: guardEngine)

        let cloudDir = tempDir.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        try FileManager.default.createDirectory(at: cloudDir, withIntermediateDirectories: true)
        let cloudFile = cloudDir.appendingPathComponent("report.pdf")
        try Data(repeating: 0xCC, count: 8192).write(to: cloudFile)

        let trashCloudAction = CollectorAction(kind: .trash, path: cloudFile.path, label: "Report", estimatedBytes: 8192)
        let sipAction = CollectorAction(kind: .delete, path: "/System/Library", label: "System", estimatedBytes: 100)

        let safeFile = tempDir.appendingPathComponent("cache.bin")
        try Data(repeating: 0xDD, count: 16384).write(to: safeFile)
        let safeAction = CollectorAction(kind: .trash, path: safeFile.path, label: "Cache", estimatedBytes: 16384)

        let dry = collector.dryRun(actions: [trashCloudAction, sipAction, safeAction])
        XCTAssertEqual(dry.approvedActions.count, 1)
        XCTAssertEqual(dry.blockedActions.count, 2)
        XCTAssertEqual(dry.totalEstimatedBytes, 16384)
    }

    func testSkipTrashRequiresConfirmationAndDeletesPermanently() throws {
        let registry = try RuleRegistry.load()
        let collector = CollectorEngine(safetyGuard: SafetyGuard(ruleRegistry: registry))

        let file = tempDir.appendingPathComponent("delete_me.bin")
        try Data(repeating: 0xEE, count: 32768).write(to: file)

        let action = CollectorAction(kind: .trash, path: file.path, label: "Delete Me", estimatedBytes: 32768)

        let rejected = collector.execute(actions: [action], skipTrash: true, confirmPermanentDelete: false)
        XCTAssertEqual(rejected.succeededCount, 0)
        XCTAssertEqual(rejected.failedCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        let confirmed = collector.execute(actions: [action], skipTrash: true, confirmPermanentDelete: true)
        XCTAssertEqual(confirmed.succeededCount, 1)
        XCTAssertGreaterThanOrEqual(confirmed.totalReclaimedBytes, 32768)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
}
