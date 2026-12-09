import XCTest
import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers
@testable import DiskLensCore

final class SemanticIndexTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("disklens-semantic-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func createPDF(at url: URL, text: String) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            XCTFail("Could not create PDF CGContext")
            return
        }
        ctx.beginPDFPage(nil)
        let attr = NSAttributedString(
            string: text,
            attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 18, nil)]
        )
        let line = CTLineCreateWithAttributedString(attr)
        ctx.textPosition = CGPoint(x: 48, y: 700)
        CTLineDraw(line, ctx)
        ctx.endPDFPage()
        ctx.closePDF()
    }

    private func createTextImagePNG(at url: URL, text: String) throws {
        let width = 900
        let height = 240
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            XCTFail("Could not create image CGContext")
            return
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 44, nil)
        let attr = NSAttributedString(
            string: text,
            attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(red: 0, green: 0, blue: 0, alpha: 1)
            ]
        )
        let line = CTLineCreateWithAttributedString(attr)
        ctx.textPosition = CGPoint(x: 40, y: 100)
        CTLineDraw(line, ctx)

        guard let cgImage = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            XCTFail("Could not write PNG")
            return
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    func testIndexesTextPDFAndImageOCRAndFusesWithQuickFind() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let noteURL = dir.appendingPathComponent("budget-notes.md")
        try "Quarterly tax return and invoice statement for ACME hardware lease.".write(to: noteURL, atomically: true, encoding: .utf8)

        let pdfURL = dir.appendingPathComponent("architecture-brief.pdf")
        try createPDF(at: pdfURL, text: "DiskLens APFS clone deduplication and local Time Machine snapshot architecture specification.")

        let imgURL = dir.appendingPathComponent("receipt-scan.png")
        try createTextImagePNG(at: imgURL, text: "BOARDING PASS SFO TO NRT")

        let dbURL = dir.appendingPathComponent("semantic.sqlite")
        let store = SemanticIndexStore(dbPath: dbURL.path)

        let progress = store.indexDirectory(rootPath: dir.path, enableOCR: true, maxFiles: 100)
        XCTAssertTrue(progress.isComplete)
        XCTAssertEqual(progress.indexedFiles, 3)
        XCTAssertEqual(progress.ocrFiles, 1)

        let stats = store.stats()
        XCTAssertEqual(stats.indexedFileCount, 3)
        XCTAssertEqual(stats.ocrFileCount, 1)
        XCTAssertGreaterThanOrEqual(stats.vectorCount, 1)

        // Incremental re-index should skip all 3 unchanged files
        let secondRun = store.indexDirectory(rootPath: dir.path, enableOCR: true, maxFiles: 100)
        XCTAssertEqual(secondRun.indexedFiles, 0)
        XCTAssertEqual(secondRun.skippedUnchanged, 3)

        // FTS5 + QuickFindEngine hybrid checks
        let engine = QuickFindEngine(semanticStore: store)

        let pdfReport = await engine.search(query: "deduplication", options: QuickFindEngine.Options(scopePath: dir.path, limit: 10))
        XCTAssertTrue(pdfReport.results.contains(where: { $0.path == pdfURL.path && $0.matchReason == "PDF Text" && ($0.snippet?.isEmpty == false) }))

        let ocrReport = await engine.search(query: "BOARDING", options: QuickFindEngine.Options(scopePath: dir.path, limit: 10))
        XCTAssertTrue(ocrReport.results.contains(where: { $0.path == imgURL.path && $0.matchReason == "OCR Text" }))

        // Semantic-only query (mode:semantic) with related financial terms
        let semReport = await engine.search(query: "mode:semantic invoice", options: QuickFindEngine.Options(scopePath: dir.path, limit: 10))
        XCTAssertTrue(semReport.results.contains(where: { $0.path == noteURL.path }))
    }
}
