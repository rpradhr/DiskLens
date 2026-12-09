import XCTest
@testable import DiskLensCore

final class DriveHealthInspectorTests: XCTestCase {
    func testInspectsRootVolumeAndReportsValidHealthScore() {
        let inspector = DriveHealthInspector()
        let drives = inspector.inspectConnectedDrives()

        XCTAssertFalse(drives.isEmpty, "Should discover at least the root boot volume")
        guard let root = drives.first(where: { $0.mountPoint == "/" }) ?? drives.first else {
            XCTFail("Missing root volume")
            return
        }

        XCTAssertFalse(root.volumeName.isEmpty)
        XCTAssertFalse(root.filesystem.isEmpty)
        XCTAssertGreaterThan(root.totalBytes, 0)
        XCTAssertGreaterThanOrEqual(root.healthScore, 10)
        XCTAssertLessThanOrEqual(root.healthScore, 100)
        XCTAssertFalse(root.healthNotes.isEmpty)
    }
}
