import XCTest
import Foundation
@testable import DiskLensCore

final class RuleRegistryTests: XCTestCase {
    func testLoadsV1RegistryAndMatchesDevAIAndCloudPaths() throws {
        let registryPath = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("rules/v1-registry.json")
            .path

        let registry = try RuleRegistry.load(from: registryPath)
        XCTAssertGreaterThanOrEqual(registry.rules.count, 25)

        let derived = registry.match(path: "/tmp/sandbox/Library/Developer/Xcode/DerivedData")
        XCTAssertEqual(derived?.id, "xcode-derived-data")
        XCTAssertEqual(derived?.safetyTier, .regenerableCache)
        XCTAssertEqual(derived?.evictOnly, false)

        let ollama = registry.match(path: "/Users/test/.ollama/models")
        XCTAssertEqual(ollama?.id, "ollama-models")
        XCTAssertEqual(ollama?.category, .ai)

        let npm = registry.match(path: "/Users/test/.npm")
        XCTAssertEqual(npm?.id, "npm-cache")

        let icloud = registry.match(path: "/Users/test/Library/Mobile Documents")
        XCTAssertEqual(icloud?.id, "icloud-drive-local")
        XCTAssertEqual(icloud?.evictOnly, true)
        XCTAssertEqual(icloud?.safetyTier, .evictLocalOnly)
    }
}
