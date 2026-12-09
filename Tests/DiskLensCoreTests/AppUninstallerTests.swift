import XCTest
import Foundation
@testable import DiskLensCore

final class AppUninstallerTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskLensAppTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testFindsInstalledAppsAndOrphansExcludingApple() throws {
        let appsDir = tempDir.appendingPathComponent("Applications", isDirectory: true)
        let libDir = tempDir.appendingPathComponent("Library", isDirectory: true)
        let cachesDir = libDir.appendingPathComponent("Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: appsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        // Mock installed app: DemoApp.app
        let demoContents = appsDir.appendingPathComponent("DemoApp.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: demoContents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "com.example.demoapp",
            "CFBundleName": "DemoApp",
            "CFBundleShortVersionString": "1.2.3"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: demoContents.appendingPathComponent("Info.plist"))

        // Associated cache for DemoApp
        let demoCache = cachesDir.appendingPathComponent("com.example.demoapp", isDirectory: true)
        try FileManager.default.createDirectory(at: demoCache, withIntermediateDirectories: true)
        try Data(repeating: 0xAA, count: 8192).write(to: demoCache.appendingPathComponent("cache.db"))

        // Orphaned cache
        let orphanCache = cachesDir.appendingPathComponent("com.removed.oldapp", isDirectory: true)
        try FileManager.default.createDirectory(at: orphanCache, withIntermediateDirectories: true)
        try Data(repeating: 0xBB, count: 16384).write(to: orphanCache.appendingPathComponent("leftover.bin"))

        // Apple cache (must be excluded from orphans)
        let appleCache = cachesDir.appendingPathComponent("com.apple.Safari", isDirectory: true)
        try FileManager.default.createDirectory(at: appleCache, withIntermediateDirectories: true)

        let uninstaller = AppUninstaller(appDirectories: [appsDir.path], libraryDirectory: libDir.path)
        let report = uninstaller.scanAppsAndOrphans()

        XCTAssertEqual(report.apps.count, 1)
        XCTAssertEqual(report.apps.first?.bundleId, "com.example.demoapp")
        XCTAssertEqual(report.apps.first?.associatedPaths.count, 1)

        XCTAssertEqual(report.orphans.count, 1)
        XCTAssertEqual(report.orphans.first?.bundleId, "com.removed.oldapp")
    }
}
