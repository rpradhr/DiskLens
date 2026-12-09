import XCTest
import Foundation
@testable import DiskLensCore

final class APFSScannerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskLensScannerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testPhysicalAndLogicalAccountingWithHardLinkAndAPFSClone() async throws {
        let payloadSize = 256 * 1024 // 256 KB
        let data = Data(repeating: 0xAB, count: payloadSize)

        let originalURL = tempDir.appendingPathComponent("original.bin")
        try data.write(to: originalURL)

        // Create hard link
        let hardLinkURL = tempDir.appendingPathComponent("hardlink.bin")
        try FileManager.default.linkItem(at: originalURL, to: hardLinkURL)

        // Create APFS CoW clone via /bin/cp -c
        let cloneURL = tempDir.appendingPathComponent("clone.bin")
        let cp = Process()
        cp.executableURL = URL(fileURLWithPath: "/bin/cp")
        cp.arguments = ["-c", originalURL.path, cloneURL.path]
        try cp.run()
        cp.waitUntilExit()
        XCTAssertEqual(cp.terminationStatus, 0, "cp -c should succeed on APFS")

        let registry = try RuleRegistry.load()
        let scanner = APFSScanner(ruleRegistry: registry)
        let result = try await scanner.scan(rootPath: tempDir.path)

        XCTAssertEqual(result.summary.fileCount, 3)
        XCTAssertEqual(result.summary.totalLogicalBytes, Int64(payloadSize * 3))
        XCTAssertGreaterThan(result.summary.hardLinkDedupeBytes, 0, "Hard link should be deduplicated")
        XCTAssertGreaterThan(result.summary.cloneSavingsBytes, 0, "APFS CoW clone should be deduplicated")
        XCTAssertLessThan(result.summary.totalPhysicalBytes, Int64(payloadSize * 2), "Physical bytes should reflect single physical extent")
    }

    func testDirectorySortingAndPruning() async throws {
        let smallDir = tempDir.appendingPathComponent("small", isDirectory: true)
        let largeDir = tempDir.appendingPathComponent("large/nested", isDirectory: true)
        try FileManager.default.createDirectory(at: smallDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: largeDir, withIntermediateDirectories: true)

        try Data(repeating: 0x01, count: 4096).write(to: smallDir.appendingPathComponent("a.txt"))
        try Data(repeating: 0x02, count: 65536).write(to: largeDir.appendingPathComponent("b.bin"))

        let scanner = APFSScanner(ruleRegistry: RuleRegistry(rules: []))
        let result = try await scanner.scan(rootPath: tempDir.path, maxDepth: 1)

        XCTAssertEqual(result.rootNode.children.count, 2)
        XCTAssertEqual(result.rootNode.children.first?.name, "large")
        XCTAssertTrue(result.rootNode.children.first?.children.isEmpty ?? false, "maxDepth 1 should prune nested children")
    }
}
