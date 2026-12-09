import Foundation
import Darwin

private struct DevInodeKey: Hashable {
    let dev: Int32
    let ino: UInt64
}

private struct DevSizeKey: Hashable {
    let dev: Int32
    let physicalBytes: Int64
}

private struct DevExtentKey: Hashable {
    let dev: Int32
    let offset: Int64
}

private final class ScanDedupeState: @unchecked Sendable {
    private static let largeFileImmediateExtentThreshold: Int64 = 16 * 1024 * 1024

    private let hardLinkLock = NSLock()
    private var seenHardLinks = Set<DevInodeKey>()
    private var _hardLinkDedupeBytes: Int64 = 0

    private let cloneLock = NSLock()
    private var firstPathByDevSize: [DevSizeKey: String] = [:]
    private var queriedFirstKeys = Set<DevSizeKey>()
    private var seenExtents = Set<DevExtentKey>()

    private let restrictedLock = NSLock()
    private var _restrictedPathsCount: Int = 0

    var hardLinkDedupeBytes: Int64 {
        hardLinkLock.lock()
        defer { hardLinkLock.unlock() }
        return _hardLinkDedupeBytes
    }

    var restrictedPathsCount: Int {
        restrictedLock.lock()
        defer { restrictedLock.unlock() }
        return _restrictedPathsCount
    }

    func checkHardLink(dev: Int32, ino: UInt64, physicalBytes: Int64) -> Bool {
        let key = DevInodeKey(dev: dev, ino: ino)
        hardLinkLock.lock()
        defer { hardLinkLock.unlock() }
        if seenHardLinks.contains(key) {
            _hardLinkDedupeBytes += physicalBytes
            return true
        }
        seenHardLinks.insert(key)
        return false
    }

    func checkClone(dev: Int32, physicalBytes: Int64, path: String) -> Bool {
        let sizeKey = DevSizeKey(dev: dev, physicalBytes: physicalBytes)

        // Fast path under lock: check if we've seen this (dev, size) before
        cloneLock.lock()
        let existingFirstPath = firstPathByDevSize[sizeKey]
        let alreadyQueriedFirst = queriedFirstKeys.contains(sizeKey)
        if existingFirstPath == nil {
            firstPathByDevSize[sizeKey] = path
            if physicalBytes < Self.largeFileImmediateExtentThreshold {
                cloneLock.unlock()
                return false
            }
            queriedFirstKeys.insert(sizeKey)
            cloneLock.unlock()

            if let extent = FastFileSystem.queryFirstPhysicalExtentOffset(path: path), extent > 0 {
                cloneLock.lock()
                let isDup = !seenExtents.insert(DevExtentKey(dev: dev, offset: extent)).inserted
                cloneLock.unlock()
                return isDup
            }
            return false
        }
        if !alreadyQueriedFirst {
            queriedFirstKeys.insert(sizeKey)
        }
        cloneLock.unlock()

        // A second file with identical (dev, physicalBytes) was found — lazily query the first file if needed
        if !alreadyQueriedFirst, let firstPath = existingFirstPath {
            if let firstExtent = FastFileSystem.queryFirstPhysicalExtentOffset(path: firstPath), firstExtent > 0 {
                cloneLock.lock()
                seenExtents.insert(DevExtentKey(dev: dev, offset: firstExtent))
                cloneLock.unlock()
            }
        }

        guard let extent = FastFileSystem.queryFirstPhysicalExtentOffset(path: path), extent > 0 else {
            return false
        }
        cloneLock.lock()
        let isClone = !seenExtents.insert(DevExtentKey(dev: dev, offset: extent)).inserted
        cloneLock.unlock()
        return isClone
    }

    func incrementRestricted() {
        restrictedLock.lock()
        _restrictedPathsCount += 1
        restrictedLock.unlock()
    }
}

private final class CategoryMatchAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var matches: [RuleMatch] = []

    func add(_ match: RuleMatch) {
        lock.lock()
        matches.append(match)
        lock.unlock()
    }

    func sortedMatches() -> [RuleMatch] {
        lock.lock()
        let copy = matches
        lock.unlock()
        return copy.sorted { $0.physicalBytes > $1.physicalBytes }
    }
}

public final class APFSScanner: Sendable {
    private let ruleRegistry: RuleRegistry
    private let hiddenSpaceInspector: HiddenSpaceInspector

    public init(ruleRegistry: RuleRegistry, hiddenSpaceInspector: HiddenSpaceInspector = HiddenSpaceInspector()) {
        self.ruleRegistry = ruleRegistry
        self.hiddenSpaceInspector = hiddenSpaceInspector
    }

    public func scan(rootPath: String, maxDepth: Int? = nil) async throws -> ScanResult {
        let start = DispatchTime.now()
        let standardizedRoot = URL(fileURLWithPath: rootPath).standardizedFileURL.path

        var st = stat()
        guard lstat(standardizedRoot, &st) == 0 else {
            throw NSError(
                domain: "DiskLens.Scanner",
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "Cannot access path '\(standardizedRoot)': \(String(cString: strerror(errno)))"]
            )
        }

        let state = ScanDedupeState()
        let categoryAccumulator = CategoryMatchAccumulator()
        let rootDevice = st.st_dev
        let rootName = URL(fileURLWithPath: standardizedRoot).lastPathComponent
        let displayRootName = rootName.isEmpty ? "/" : rootName

        let (fullTree, dirCount) = await scanRootEntry(
            path: standardizedRoot,
            name: displayRootName,
            st: st,
            rootDevice: rootDevice,
            state: state,
            categoryAccumulator: categoryAccumulator,
            depth: 0,
            maxDepth: maxDepth
        )

        let end = DispatchTime.now()
        let durationMs = max(1, Int((end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))

        let hiddenSpace = hiddenSpaceInspector.inspect(
            volumePath: "/",
            restrictedPathsCount: state.restrictedPathsCount
        )

        let summary = ScanSummary(
            rootPath: standardizedRoot,
            totalPhysicalBytes: fullTree.physicalBytes,
            totalLogicalBytes: fullTree.logicalBytes,
            cloneSavingsBytes: fullTree.cloneSavingsBytes,
            hardLinkDedupeBytes: state.hardLinkDedupeBytes,
            fileCount: fullTree.fileCount,
            directoryCount: dirCount,
            durationMs: durationMs,
            scannedAt: Date().timeIntervalSince1970
        )

        return ScanResult(
            summary: summary,
            rootNode: fullTree,
            categoryMatches: categoryAccumulator.sortedMatches(),
            hiddenSpace: hiddenSpace
        )
    }

    private func scanRootEntry(
        path: String,
        name: String,
        st: stat,
        rootDevice: Int32,
        state: ScanDedupeState,
        categoryAccumulator: CategoryMatchAccumulator,
        depth: Int,
        maxDepth: Int?
    ) async -> (FileNode, Int) {
        let mode = st.st_mode & S_IFMT
        if mode == S_IFLNK {
            let node = FileNode(
                name: name,
                path: path,
                isDirectory: false,
                physicalBytes: Int64(st.st_blocks) * 512,
                logicalBytes: Int64(st.st_size),
                fileCount: 1,
                lastAccessedAt: TimeInterval(st.st_atimespec.tv_sec),
                lastModifiedAt: TimeInterval(st.st_mtimespec.tv_sec)
            )
            return (node, 0)
        }

        if mode != S_IFDIR {
            let isDataless = (st.st_flags & 0x4000_0000) != 0
            let node = buildFileNode(
                path: path,
                name: name,
                dev: st.st_dev,
                ino: st.st_ino,
                linkCount: UInt32(st.st_nlink),
                rawPhysical: Int64(st.st_blocks) * 512,
                logical: Int64(st.st_size),
                atime: TimeInterval(st.st_atimespec.tv_sec),
                mtime: TimeInterval(st.st_mtimespec.tv_sec),
                isRegular: mode == S_IFREG,
                isDataless: isDataless,
                state: state
            )
            return (node, 0)
        }

        return await scanDirectory(
            path: path,
            name: name,
            dirAtime: TimeInterval(st.st_atimespec.tv_sec),
            dirMtime: TimeInterval(st.st_mtimespec.tv_sec),
            rootDevice: rootDevice,
            state: state,
            categoryAccumulator: categoryAccumulator,
            depth: depth,
            maxDepth: maxDepth
        )
    }

    private func scanDirectory(
        path: String,
        name: String,
        dirAtime: TimeInterval,
        dirMtime: TimeInterval,
        rootDevice: Int32,
        state: ScanDedupeState,
        categoryAccumulator: CategoryMatchAccumulator,
        depth: Int,
        maxDepth: Int?
    ) async -> (FileNode, Int) {
        let keepChildren = maxDepth.map { depth < $0 } ?? true

        var fileNodes: [FileNode] = []
        var subdirs: [(path: String, name: String, atime: TimeInterval, mtime: TimeInterval)] = []

        var sumPhysical: Int64 = 0
        var sumLogical: Int64 = 0
        var sumCloneSavings: Int64 = 0
        var sumFileCount = 0
        var totalDirCount = 1
        var maxAtime: TimeInterval? = dirAtime
        var maxMtime: TimeInterval? = dirMtime

        if let bulkEntries = FastFileSystem.readDirectoryBulk(at: path) {
            if keepChildren {
                fileNodes.reserveCapacity(bulkEntries.count)
            }
            for entry in bulkEntries {
                let childPath = path == "/" ? "/\(entry.name)" : "\(path)/\(entry.name)"
                if entry.isDirectory {
                    // Check mount-point boundary on subdirectories
                    var cst = stat()
                    if lstat(childPath, &cst) == 0 && cst.st_dev != rootDevice {
                        totalDirCount += 1
                        if keepChildren {
                            fileNodes.append(FileNode(name: entry.name, path: childPath, isDirectory: true, physicalBytes: 0, logicalBytes: 0, fileCount: 0))
                        }
                        continue
                    }
                    subdirs.append((childPath, entry.name, entry.atime, entry.mtime))
                } else if entry.isSymlink {
                    sumPhysical += entry.allocSize
                    sumLogical += entry.totalSize
                    sumFileCount += 1
                    maxAtime = max(maxAtime ?? entry.atime, entry.atime)
                    maxMtime = max(maxMtime ?? entry.mtime, entry.mtime)
                    if keepChildren {
                        fileNodes.append(FileNode(
                            name: entry.name,
                            path: childPath,
                            isDirectory: false,
                            physicalBytes: entry.allocSize,
                            logicalBytes: entry.totalSize,
                            fileCount: 1,
                            lastAccessedAt: entry.atime,
                            lastModifiedAt: entry.mtime
                        ))
                    }
                } else {
                    let node = buildFileNode(
                        path: childPath,
                        name: entry.name,
                        dev: rootDevice,
                        ino: entry.fileID,
                        linkCount: entry.linkCount,
                        rawPhysical: entry.allocSize,
                        logical: entry.totalSize,
                        atime: entry.atime,
                        mtime: entry.mtime,
                        isRegular: entry.isRegularFile,
                        isDataless: entry.isDataless,
                        state: state
                    )
                    sumPhysical += node.physicalBytes
                    sumLogical += node.logicalBytes
                    sumCloneSavings += node.cloneSavingsBytes
                    sumFileCount += node.fileCount
                    if let ca = node.lastAccessedAt { maxAtime = max(maxAtime ?? ca, ca) }
                    if let cm = node.lastModifiedAt { maxMtime = max(maxMtime ?? cm, cm) }
                    if keepChildren {
                        fileNodes.append(node)
                    }
                }
            }
        } else {
            // Fallback for filesystems where getattrlistbulk is unsupported
            guard let dir = opendir(path) else {
                state.incrementRestricted()
                return (
                    FileNode(name: name, path: path, isDirectory: true, physicalBytes: 0, logicalBytes: 0, fileCount: 0),
                    1
                )
            }
            var childNames: [String] = []
            while let entry = readdir(dir) {
                let childName = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { cStr in
                        String(cString: cStr)
                    }
                }
                if childName == "." || childName == ".." { continue }
                childNames.append(childName)
            }
            closedir(dir)

            for childName in childNames {
                let childPath = path == "/" ? "/\(childName)" : "\(path)/\(childName)"
                var cst = stat()
                guard lstat(childPath, &cst) == 0 else {
                    state.incrementRestricted()
                    continue
                }
                let cmode = cst.st_mode & S_IFMT
                if cmode == S_IFDIR {
                    if cst.st_dev != rootDevice {
                        totalDirCount += 1
                        if keepChildren {
                            fileNodes.append(FileNode(name: childName, path: childPath, isDirectory: true, physicalBytes: 0, logicalBytes: 0, fileCount: 0))
                        }
                        continue
                    }
                    subdirs.append((childPath, childName, TimeInterval(cst.st_atimespec.tv_sec), TimeInterval(cst.st_mtimespec.tv_sec)))
                } else if cmode == S_IFLNK {
                    let phys = Int64(cst.st_blocks) * 512
                    let log = Int64(cst.st_size)
                    let at = TimeInterval(cst.st_atimespec.tv_sec)
                    let mt = TimeInterval(cst.st_mtimespec.tv_sec)
                    sumPhysical += phys
                    sumLogical += log
                    sumFileCount += 1
                    maxAtime = max(maxAtime ?? at, at)
                    maxMtime = max(maxMtime ?? mt, mt)
                    if keepChildren {
                        fileNodes.append(FileNode(name: childName, path: childPath, isDirectory: false, physicalBytes: phys, logicalBytes: log, fileCount: 1, lastAccessedAt: at, lastModifiedAt: mt))
                    }
                } else {
                    let node = buildFileNode(
                        path: childPath,
                        name: childName,
                        dev: cst.st_dev,
                        ino: cst.st_ino,
                        linkCount: UInt32(cst.st_nlink),
                        rawPhysical: Int64(cst.st_blocks) * 512,
                        logical: Int64(cst.st_size),
                        atime: TimeInterval(cst.st_atimespec.tv_sec),
                        mtime: TimeInterval(cst.st_mtimespec.tv_sec),
                        isRegular: cmode == S_IFREG,
                        isDataless: (cst.st_flags & 0x4000_0000) != 0,
                        state: state
                    )
                    sumPhysical += node.physicalBytes
                    sumLogical += node.logicalBytes
                    sumCloneSavings += node.cloneSavingsBytes
                    sumFileCount += node.fileCount
                    if let ca = node.lastAccessedAt { maxAtime = max(maxAtime ?? ca, ca) }
                    if let cm = node.lastModifiedAt { maxMtime = max(maxMtime ?? cm, cm) }
                    if keepChildren {
                        fileNodes.append(node)
                    }
                }
            }
        }

        // Recurse into subdirectories (bounded parallelism up to depth < 3)
        if !subdirs.isEmpty {
            if depth < 3 && subdirs.count >= 2 {
                let maxConcurrent = max(4, ProcessInfo.processInfo.activeProcessorCount)
                let results: [(FileNode, Int)] = await withTaskGroup(of: (FileNode, Int).self) { group in
                    var nextIndex = 0
                    let initialBatch = min(maxConcurrent, subdirs.count)
                    while nextIndex < initialBatch {
                        let sub = subdirs[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            await self.scanDirectory(
                                path: sub.path,
                                name: sub.name,
                                dirAtime: sub.atime,
                                dirMtime: sub.mtime,
                                rootDevice: rootDevice,
                                state: state,
                                categoryAccumulator: categoryAccumulator,
                                depth: depth + 1,
                                maxDepth: maxDepth
                            )
                        }
                    }

                    var collected: [(FileNode, Int)] = []
                    collected.reserveCapacity(subdirs.count)
                    for await item in group {
                        collected.append(item)
                        if nextIndex < subdirs.count {
                            let sub = subdirs[nextIndex]
                            nextIndex += 1
                            group.addTask {
                                await self.scanDirectory(
                                    path: sub.path,
                                    name: sub.name,
                                    dirAtime: sub.atime,
                                    dirMtime: sub.mtime,
                                    rootDevice: rootDevice,
                                    state: state,
                                    categoryAccumulator: categoryAccumulator,
                                    depth: depth + 1,
                                    maxDepth: maxDepth
                                )
                            }
                        }
                    }
                    return collected
                }

                for (node, subDirs) in results {
                    sumPhysical += node.physicalBytes
                    sumLogical += node.logicalBytes
                    sumCloneSavings += node.cloneSavingsBytes
                    sumFileCount += node.fileCount
                    totalDirCount += subDirs
                    if let ca = node.lastAccessedAt { maxAtime = max(maxAtime ?? ca, ca) }
                    if let cm = node.lastModifiedAt { maxMtime = max(maxMtime ?? cm, cm) }
                    if keepChildren {
                        fileNodes.append(node)
                    }
                }
            } else {
                for sub in subdirs {
                    let (node, subDirs) = await scanDirectory(
                        path: sub.path,
                        name: sub.name,
                        dirAtime: sub.atime,
                        dirMtime: sub.mtime,
                        rootDevice: rootDevice,
                        state: state,
                        categoryAccumulator: categoryAccumulator,
                        depth: depth + 1,
                        maxDepth: maxDepth
                    )
                    sumPhysical += node.physicalBytes
                    sumLogical += node.logicalBytes
                    sumCloneSavings += node.cloneSavingsBytes
                    sumFileCount += node.fileCount
                    totalDirCount += subDirs
                    if let ca = node.lastAccessedAt { maxAtime = max(maxAtime ?? ca, ca) }
                    if let cm = node.lastModifiedAt { maxMtime = max(maxMtime ?? cm, cm) }
                    if keepChildren {
                        fileNodes.append(node)
                    }
                }
            }
        }

        if keepChildren {
            fileNodes.sort { $0.physicalBytes > $1.physicalBytes }
        }

        let matchedRule = ruleRegistry.match(normalizedPath: path, name: name)
        if let matchedRule {
            categoryAccumulator.add(
                RuleMatch(
                    rule: matchedRule,
                    matchedPath: path,
                    physicalBytes: sumPhysical,
                    logicalBytes: sumLogical,
                    lastAccessedAt: maxAtime,
                    itemCount: sumFileCount
                )
            )
        }

        let dirNode = FileNode(
            name: name,
            path: path,
            isDirectory: true,
            physicalBytes: sumPhysical,
            logicalBytes: sumLogical,
            cloneSavingsBytes: sumCloneSavings,
            fileCount: sumFileCount,
            lastAccessedAt: maxAtime,
            lastModifiedAt: maxMtime,
            safetyTier: matchedRule?.safetyTier,
            ruleId: matchedRule?.id,
            ruleName: matchedRule?.name,
            ruleReason: matchedRule?.plainEnglishReason,
            evictOnly: matchedRule?.evictOnly ?? false,
            children: keepChildren ? fileNodes : []
        )
        return (dirNode, totalDirCount)
    }

    private func buildFileNode(
        path: String,
        name: String,
        dev: Int32,
        ino: UInt64,
        linkCount: UInt32,
        rawPhysical: Int64,
        logical: Int64,
        atime: TimeInterval,
        mtime: TimeInterval,
        isRegular: Bool,
        isDataless: Bool,
        state: ScanDedupeState
    ) -> FileNode {
        var physical = rawPhysical
        var cloneSavings: Int64 = 0

        if linkCount > 1 {
            if state.checkHardLink(dev: dev, ino: ino, physicalBytes: rawPhysical) {
                physical = 0
            }
        }

        if physical > 0 && isRegular && !isDataless {
            if state.checkClone(dev: dev, physicalBytes: physical, path: path) {
                cloneSavings = physical
                physical = 0
            }
        }

        let matchedRule = ruleRegistry.match(normalizedPath: path, name: name)

        return FileNode(
            name: name,
            path: path,
            isDirectory: false,
            physicalBytes: physical,
            logicalBytes: logical,
            cloneSavingsBytes: cloneSavings,
            fileCount: 1,
            lastAccessedAt: atime,
            lastModifiedAt: mtime,
            safetyTier: matchedRule?.safetyTier,
            ruleId: matchedRule?.id,
            ruleName: matchedRule?.name,
            ruleReason: matchedRule?.plainEnglishReason,
            evictOnly: matchedRule?.evictOnly ?? false,
            children: []
        )
    }
}
