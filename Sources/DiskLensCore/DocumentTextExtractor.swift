import Foundation
import PDFKit
import Vision
import CoreGraphics
import ImageIO
#if canImport(AppKit)
import AppKit
#endif

public struct ExtractedDocument: Sendable {
    public let text: String
    public let kind: String
    public let usedOCR: Bool

    public init(text: String, kind: String, usedOCR: Bool) {
        self.text = text
        self.kind = kind
        self.usedOCR = usedOCR
    }
}

public enum DocumentTextExtractor {
    public static let supportedTextExtensions: Set<String> = [
        "txt", "md", "markdown", "rst", "csv", "tsv", "log", "json", "yaml", "yml", "toml",
        "xml", "html", "htm", "css", "sql", "sh", "zsh", "bash", "swift", "ts", "tsx", "js",
        "jsx", "py", "rb", "go", "rs", "c", "h", "cpp", "hpp", "java", "kt", "m", "mm", "rtf"
    ]

    public static let supportedCodeExtensions: Set<String> = [
        "swift", "ts", "tsx", "js", "jsx", "py", "rb", "go", "rs", "c", "h", "cpp", "hpp",
        "java", "kt", "m", "mm", "json", "yaml", "yml", "toml", "xml", "html", "htm", "css",
        "sql", "sh", "zsh", "bash"
    ]

    public static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "webp", "tif", "tiff", "bmp"
    ]

    private static let maxTextCharacters = 64_000

    public static func isSupportedFile(path: String, enableOCR: Bool) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        if ext == "pdf" || supportedTextExtensions.contains(ext) {
            return true
        }
        if enableOCR && supportedImageExtensions.contains(ext) {
            return true
        }
        return false
    }

    public static func extract(
        fromPath path: String,
        enableOCR: Bool = true,
        maxBytes: Int = 262_144
    ) -> ExtractedDocument? {
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension.lowercased()

        if ext == "pdf" {
            return extractPDF(url: url, enableOCR: enableOCR)
        }

        if supportedImageExtensions.contains(ext) {
            guard enableOCR else { return nil }
            return extractImageOCR(url: url)
        }

        if supportedTextExtensions.contains(ext) {
            return extractPlainTextOrCode(url: url, ext: ext, maxBytes: maxBytes)
        }

        return nil
    }

    // MARK: - PDF Extraction (with Scanned-PDF OCR Fallback)

    private static func extractPDF(url: URL, enableOCR: Bool) -> ExtractedDocument? {
        guard let doc = PDFDocument(url: url) else { return nil }
        let pageCount = min(doc.pageCount, 40)
        guard pageCount > 0 else { return nil }

        var parts: [String] = []
        parts.reserveCapacity(pageCount)

        for idx in 0..<pageCount {
            if let pageText = doc.page(at: idx)?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !pageText.isEmpty {
                parts.append(pageText)
            }
        }

        let joined = normalizeWhitespace(parts.joined(separator: "\n"))
        let nonWhitespaceCount = joined.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count

        if nonWhitespaceCount >= 40 {
            return ExtractedDocument(
                text: String(joined.prefix(maxTextCharacters)),
                kind: "pdf",
                usedOCR: false
            )
        }

        guard enableOCR else {
            guard !joined.isEmpty else { return nil }
            return ExtractedDocument(text: String(joined.prefix(maxTextCharacters)), kind: "pdf", usedOCR: false)
        }

        var ocrParts: [String] = []
        let ocrPageLimit = min(doc.pageCount, 4)
        for idx in 0..<ocrPageLimit {
            guard let page = doc.page(at: idx),
                  let cgImage = renderPDFPage(page, maxDimension: 1600),
                  let text = recognizeText(in: cgImage),
                  !text.isEmpty else {
                continue
            }
            ocrParts.append(text)
        }

        let combined = normalizeWhitespace(([joined] + ocrParts).filter { !$0.isEmpty }.joined(separator: "\n"))
        guard !combined.isEmpty else { return nil }
        return ExtractedDocument(
            text: String(combined.prefix(maxTextCharacters)),
            kind: "pdf",
            usedOCR: !ocrParts.isEmpty
        )
    }

    private static func renderPDFPage(_ page: PDFPage, maxDimension: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let scale = min(maxDimension / bounds.width, maxDimension / bounds.height, 2.0)
        let width = max(1, Int(bounds.width * scale))
        let height = max(1, Int(bounds.height * scale))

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
            return nil
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    // MARK: - Image Vision OCR

    private static func extractImageOCR(url: URL) -> ExtractedDocument? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048
        ]
        let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
        guard let image = cgImage else { return nil }

        guard let text = recognizeText(in: image), !text.isEmpty else { return nil }
        return ExtractedDocument(
            text: String(text.prefix(maxTextCharacters)),
            kind: "ocr",
            usedOCR: true
        )
    }

    private static func recognizeText(in image: CGImage) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        let observations = request.results ?? []
        let lines = observations.compactMap { $0.topCandidates(1).first?.string }
        let joined = normalizeWhitespace(lines.joined(separator: "\n"))
        return joined.isEmpty ? nil : joined
    }

    // MARK: - Plain Text / Code / RTF

    private static func extractPlainTextOrCode(url: URL, ext: String, maxBytes: Int) -> ExtractedDocument? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        let data: Data
        do {
            data = try handle.read(upToCount: maxBytes) ?? Data()
        } catch {
            return nil
        }
        guard !data.isEmpty else { return nil }

        let rawString: String?
        if ext == "rtf" {
            #if canImport(AppKit)
            rawString = (try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ))?.string
            #else
            rawString = String(data: data, encoding: .utf8)
            #endif
        } else {
            rawString = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
        }

        guard let text = rawString else { return nil }
        let normalized = normalizeWhitespace(text)
        guard !normalized.isEmpty else { return nil }

        let kind = supportedCodeExtensions.contains(ext) ? "code" : "text"
        return ExtractedDocument(
            text: String(normalized.prefix(maxTextCharacters)),
            kind: kind,
            usedOCR: false
        )
    }

    private static func normalizeWhitespace(_ input: String) -> String {
        input
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
