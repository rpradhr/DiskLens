// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DiskLens",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "DiskLensCore", targets: ["DiskLensCore"]),
        .executable(name: "disklens", targets: ["disklens"]),
        .executable(name: "DiskLensApp", targets: ["DiskLensApp"])
    ],
    targets: [
        .target(
            name: "DiskLensCore",
            path: "Sources/DiskLensCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "disklens",
            dependencies: ["DiskLensCore"],
            path: "Sources/disklens"
        ),
        .executableTarget(
            name: "DiskLensApp",
            dependencies: ["DiskLensCore"],
            path: "Sources/DiskLensApp"
        ),
        .testTarget(
            name: "DiskLensCoreTests",
            dependencies: ["DiskLensCore"],
            path: "Tests/DiskLensCoreTests"
        )
    ]
)
