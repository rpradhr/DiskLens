import XCTest
import Foundation
@testable import DiskLensCore

final class DuplicateFinderTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskLensDupeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testTrueDuplicatesHardLinksClonesAndPartialCollision() async throws {
        // 1. True duplicate pair (48 KB)
        var payload = Data(repeating: 0x42, count: 48 * 1024)
        payload[24 * 1024] = 0x99

        let originalURL = tempDir.appendingPathComponent("original.bin")
        let copyURL = tempDir.appendingPathComponent("Downloads/copy.bin")
        try FileManager.default.createDirectory(at: copyURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try payload.write(to: originalURL)
        try payload.write(to: copyURL)

        // Make original older so it is deterministic Suggested Keep
        let oldDate = Date(timeIntervalSinceNow: -86400)
        try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: originalURL.path)

        // 2. Hard link to original (should NOT be counted as duplicate)
        let hardLinkURL = tempDir.appendingPathComponent("hardlink.bin")
        try FileManager.default.linkItem(at: originalURL, to: hardLinkURL)

        // 3. APFS CoW clone of original (same content, same physical extent -> 0 B reclaimable)
        let cloneURL = tempDir.appendingPathComponent("clone.bin")
        let cp = Process()
        cp.executableURL = URL(fileURLWithPath: "/bin/cp")
        cp.arguments = ["-c", originalURL.path, cloneURL.path]
        try cp.run()
        cp.waitUntilExit()
        XCTAssertEqual(cp.terminationStatus, 0)
        // Give clone a newer modification date (since cp -c preserves mtime)
        try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: cloneURL.path)

        // 4. Partial-hash collision (same size, same head 8KB and tail 8KB, different middle byte -> NOT duplicate)
        var modifiedPayload = payload
        modifiedPayload[24 * 1024] = 0x77
        let nearDupURL = tempDir.appendingPathComponent("near-dup.bin")
        try modifiedPayload.write(to: nearDupURL)

        // 5. Small file below minSizeBytes
        let smallA = tempDir.appendingPathComponent("smallA.txt")
        let smallB = tempDir.appendingPathComponent("smallB.txt")
        try Data(repeating: 0x11, count: 512).write(to: smallA)
        try Data(repeating: 0x11, count: 512).write(to: smallB)

        let finder = DuplicateFinder()
        let report = try await finder.findDuplicates(
            rootPath: tempDir.path,
            options: DuplicateFinder.Options(minSizeBytes: 4096)
        )

        XCTAssertEqual(report.groupCount, 1, "Only the true/clone group should match")
        let group = try XCTUnwrap(report.groups.first)
        XCTAssertEqual(group.files.count, 3, "Original + copy + clone (hardlink excluded)")
        XCTAssertEqual(group.apfsCloneCount, 1, "APFS CoW clone should be detected")
        XCTAssertGreaterThan(group.reclaimableBytes, 0, "Non-clone copy should be reclaimable")

        let kept = group.files.first(where: { $0.isSuggestedKeep })
        XCTAssertEqual(kept?.path, originalURL.path)
        let cloneItem = group.files.first(where: { $0.path == cloneURL.path })
        XCTAssertEqual(cloneItem?.isAPFSClone, true)
    }
}
