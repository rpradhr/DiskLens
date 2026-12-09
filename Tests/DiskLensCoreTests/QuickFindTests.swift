import XCTest
import Foundation
@testable import DiskLensCore

final class QuickFindTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .resolvingSymlinksInPath()
            .appendingPathComponent("DiskLensQuickFindTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testQueryParsingSupportsKindExtAndSize() {
        let parsed = QuickFindEngine.parseQuery("kind:pdf ext:swift >10MB invoice 2026")
        XCTAssertEqual(parsed.kindFilter, "pdf")
        XCTAssertEqual(parsed.extensionFilter, "swift")
        XCTAssertEqual(parsed.minSizeBytes, 10_000_000)
        XCTAssertEqual(parsed.terms, ["invoice", "2026"])
    }

    func testSearchRankingSizeFilterAndIgnoredBuildDirs() async throws {
        let exact = tempDir.appendingPathComponent("report.pdf")
        let prefix = tempDir.appendingPathComponent("report-q4.pdf")
        let substr = tempDir.appendingPathComponent("annual-report-final.pdf")
        let gitIgnored = tempDir.appendingPathComponent(".git/report-internal.pdf")

        try FileManager.default.createDirectory(at: gitIgnored.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x01, count: 40_000).write(to: exact)
        try Data(repeating: 0x02, count: 12_000).write(to: prefix)
        try Data(repeating: 0x03, count: 40_000).write(to: substr)
        try Data(repeating: 0x04, count: 40_000).write(to: gitIgnored)

        let engine = QuickFindEngine()

        // Ranking check: exact > prefix > substring, .git ignored
        let report = await engine.search(query: "report.pdf", options: QuickFindEngine.Options(scopePath: tempDir.path))
        XCTAssertEqual(report.results.first?.name, "report.pdf")
        XCTAssertFalse(report.results.contains(where: { $0.path.contains("/.git/") }))

        // Size filter check (>32KB excludes 12KB prefix file)
        let bigReport = await engine.search(query: "report >32KB", options: QuickFindEngine.Options(scopePath: tempDir.path))
        let bigNames = Set(bigReport.results.map(\.name))
        XCTAssertTrue(bigNames.contains("report.pdf"))
        XCTAssertTrue(bigNames.contains("annual-report-final.pdf"))
        XCTAssertFalse(bigNames.contains("report-q4.pdf"))
    }
}
