import Foundation
import Darwin

private struct IndexedLibraryEntry: Sendable {
    let name: String
    let lowerName: String
    let fullPath: String
}

private final class ConcurrentResults<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []

    func reserve(_ count: Int) {
        lock.lock()
        items.reserveCapacity(count)
        lock.unlock()
    }

    func append(_ item: T) {
        lock.lock()
        items.append(item)
        lock.unlock()
    }

    func value() -> [T] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

public final class AppUninstaller: Sendable {
    private let appDirectories: [String]
    private let libraryDirectory: String

    public init(
        appDirectories: [String]? = nil,
        libraryDirectory: String? = nil
    ) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.appDirectories = appDirectories ?? ["/Applications", "\(home)/Applications"]
        self.libraryDirectory = libraryDirectory ?? "\(home)/Library"
    }

    public func scanAppsAndOrphans() -> AppsAndOrphansReport {
        struct DiscoveredApp: Sendable {
            let name: String
            let bundleId: String
            let version: String?
            let appPath: String
        }

        var discoveredApps: [DiscoveredApp] = []
        var installedBundleIds = Set<String>()
        var installedAppNames = Set<String>()

        let fm = FileManager.default
        for dir in appDirectories {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let appPath = "\(dir)/\(item)"
                let infoPlistPath = "\(appPath)/Contents/Info.plist"
                guard let plistData = try? Data(contentsOf: URL(fileURLWithPath: infoPlistPath)),
                      let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
                    continue
                }

                let bundleId = (plist["CFBundleIdentifier"] as? String) ?? item
                let name = (plist["CFBundleDisplayName"] as? String)
                    ?? (plist["CFBundleName"] as? String)
                    ?? item.replacingOccurrences(of: ".app", with: "")
                let version = plist["CFBundleShortVersionString"] as? String

                installedBundleIds.insert(bundleId.lowercased())
                installedAppNames.insert(name.lowercased())

                discoveredApps.append(DiscoveredApp(
                    name: name,
                    bundleId: bundleId,
                    version: version,
                    appPath: appPath
                ))
            }
        }

        // Read each Library subdirectory ONCE into memory
        let subdirs: [(kind: String, rel: String)] = [
            ("Caches", "Caches"),
            ("Application Support", "Application Support"),
            ("Containers", "Containers"),
            ("Preferences", "Preferences"),
            ("Saved State", "Saved Application State"),
            ("LaunchAgents", "LaunchAgents")
        ]

        var indexedByKind: [(kind: String, entries: [IndexedLibraryEntry])] = []
        indexedByKind.reserveCapacity(subdirs.count)
        for (kind, rel) in subdirs {
            let base = "\(libraryDirectory)/\(rel)"
            let items = (try? fm.contentsOfDirectory(atPath: base)) ?? []
            let entries = items.map { item in
                IndexedLibraryEntry(
                    name: item,
                    lowerName: item.lowercased(),
                    fullPath: "\(base)/\(item)"
                )
            }
            indexedByKind.append((kind, entries))
        }

        let appsSnapshot = discoveredApps
        let indexedSnapshot = indexedByKind

        // Measure app bundles & associated artifacts in parallel
        let appsCollector = ConcurrentResults<AppBundleInfo>()
        appsCollector.reserve(appsSnapshot.count)

        DispatchQueue.concurrentPerform(iterations: appsSnapshot.count) { idx in
            let app = appsSnapshot[idx]
            let appBytes = FastFileSystem.measurePhysicalBytes(at: app.appPath)
            let lowerId = app.bundleId.lowercased()
            let lowerName = app.name.lowercased()

            var artifacts: [AssociatedArtifact] = []
            for (kind, entries) in indexedSnapshot {
                for entry in entries {
                    let lowerItem = entry.lowerName
                    if lowerItem == lowerId || lowerItem.hasPrefix(lowerId + ".") || lowerItem == lowerName || lowerItem == "\(lowerName).plist" {
                        let bytes = FastFileSystem.measurePhysicalBytes(at: entry.fullPath)
                        artifacts.append(AssociatedArtifact(kind: kind, path: entry.fullPath, physicalBytes: bytes))
                    }
                }
            }

            let totalBytes = appBytes + artifacts.reduce(0) { $0 + $1.physicalBytes }
            appsCollector.append(AppBundleInfo(
                name: app.name,
                bundleId: app.bundleId,
                version: app.version,
                appPath: app.appPath,
                appBytes: appBytes,
                associatedPaths: artifacts,
                totalBytes: totalBytes
            ))
        }

        var apps = appsCollector.value()
        apps.sort { $0.totalBytes > $1.totalBytes }

        let orphans = findOrphans(
            indexedByKind: indexedByKind,
            installedBundleIds: installedBundleIds,
            installedAppNames: installedAppNames
        )

        return AppsAndOrphansReport(apps: apps, orphans: orphans)
    }

    private func findOrphans(
        indexedByKind: [(kind: String, entries: [IndexedLibraryEntry])],
        installedBundleIds: Set<String>,
        installedAppNames: Set<String>
    ) -> [OrphanItem] {
        let orphanCategories: Set<String> = [
            "Caches",
            "Application Support",
            "Containers",
            "Saved State",
            "Preferences"
        ]
        let ignoredPrefixes = [
            "com.apple.",
            "apple.",
            "org.swift.",
            "disklens"
        ]

        var candidates: [(category: String, item: String, bundleId: String, fullPath: String)] = []

        for (category, entries) in indexedByKind where orphanCategories.contains(category) {
            for entry in entries {
                let lowerItem = entry.lowerName
                let looksLikeBundleId = lowerItem.contains(".") && (
                    lowerItem.hasPrefix("com.") ||
                    lowerItem.hasPrefix("io.") ||
                    lowerItem.hasPrefix("org.") ||
                    lowerItem.hasPrefix("net.") ||
                    lowerItem.hasPrefix("app.") ||
                    lowerItem.hasPrefix("dev.") ||
                    lowerItem.hasSuffix(".savedstate")
                )
                guard looksLikeBundleId else { continue }
                if ignoredPrefixes.contains(where: { lowerItem.hasPrefix($0) }) { continue }

                let normalizedKey = lowerItem
                    .replacingOccurrences(of: ".savedstate", with: "")
                    .replacingOccurrences(of: ".plist", with: "")

                let isInstalled = installedBundleIds.contains(normalizedKey)
                    || installedBundleIds.contains(where: { normalizedKey.hasPrefix($0 + ".") })
                    || installedAppNames.contains(normalizedKey)

                if !isInstalled {
                    candidates.append((category, entry.name, normalizedKey, entry.fullPath))
                }
            }
        }

        let candidatesSnapshot = candidates
        let orphanCollector = ConcurrentResults<OrphanItem>()
        orphanCollector.reserve(candidatesSnapshot.count)

        DispatchQueue.concurrentPerform(iterations: candidatesSnapshot.count) { idx in
            let cand = candidatesSnapshot[idx]
            let bytes = FastFileSystem.measurePhysicalBytes(at: cand.fullPath)
            var st = stat()
            let mtime: TimeInterval? = lstat(cand.fullPath, &st) == 0 ? TimeInterval(st.st_mtimespec.tv_sec) : nil
            orphanCollector.append(OrphanItem(
                name: cand.item,
                bundleId: cand.bundleId,
                path: cand.fullPath,
                category: cand.category,
                physicalBytes: bytes,
                lastModifiedAt: mtime
            ))
        }

        var orphans = orphanCollector.value()
        orphans.sort { $0.physicalBytes > $1.physicalBytes }
        return orphans
    }
}
