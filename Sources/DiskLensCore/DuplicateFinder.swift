import Foundation
import CryptoKit
import Darwin

private struct CandidateFile: Sendable {
    let path: String
    let name: String
    let directory: String
    let dev: Int32
    let ino: UInt64
    let logicalBytes: Int64
    let physicalBytes: Int64
    let mtime: TimeInterval?
}

private struct PartialHashResult: Sendable {
    let file: CandidateFile
    let partialDigest: String
    let fullDigestIfSmall: String?
}

private struct FullHashResult: Sendable {
    let file: CandidateFile
    let sha256: String
}

private struct DevExtentKey: Hashable {
    let dev: Int32
    let offset: Int64
}

private struct DevInodeKey: Hashable {
    let dev: Int32
    let ino: UInt64
}

private final class CandidateCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var seenInodes = Set<DevInodeKey>()
    private var files: [CandidateFile] = []
    private var scannedCount = 0

    func addScannedFile(_ file: CandidateFile?, isHardLinkCandidate: Bool) {
        lock.lock()
        scannedCount += 1
        if let file {
            if isHardLinkCandidate {
                let key = DevInodeKey(dev: file.dev, ino: file.ino)
                if seenInodes.contains(key) {
                    lock.unlock()
                    return
                }
                seenInodes.insert(key)
            }
            files.append(file)
        }
        lock.unlock()
    }

    func incrementScannedOnly() {
        lock.lock()
        scannedCount += 1
        lock.unlock()
    }

    func snapshot() -> (scanned: Int, candidates: [CandidateFile]) {
        lock.lock()
        defer { lock.unlock() }
        return (scannedCount, files)
    }
}

public final class DuplicateFinder: Sendable {
    public struct Options: Sendable {
        public let minSizeBytes: Int64
        public let maxGroups: Int
        public let skipHiddenFiles: Bool
        public let skipAppBundles: Bool

        public init(
            minSizeBytes: Int64 = 4096,
            maxGroups: Int = 500,
            skipHiddenFiles: Bool = false,
            skipAppBundles: Bool = true
        ) {
            self.minSizeBytes = max(1, minSizeBytes)
            self.maxGroups = max(1, maxGroups)
            self.skipHiddenFiles = skipHiddenFiles
            self.skipAppBundles = skipAppBundles
        }
    }

    private static let partialWindowBytes = 8192
    private static let streamBufferBytes = 65_536

    public init() {}

    public func findDuplicates(rootPath: String, options: Options = Options()) async throws -> DuplicateScanReport {
        let start = DispatchTime.now()
        let standardizedRoot = URL(fileURLWithPath: rootPath).standardizedFileURL.path

        var st = stat()
        guard lstat(standardizedRoot, &st) == 0 else {
            throw NSError(
                domain: "DiskLens.Duplicates",
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "Cannot access path '\(standardizedRoot)': \(String(cString: strerror(errno)))"]
            )
        }

        let collector = CandidateCollector()
        let rootDev = st.st_dev
        if (st.st_mode & S_IFMT) == S_IFDIR {
            await walkDirectory(path: standardizedRoot, rootDev: rootDev, options: options, collector: collector, depth: 0)
        }

        let (scannedCount, candidates) = collector.snapshot()

        // Stage 1: Group by exact logical size
        var bySize: [Int64: [CandidateFile]] = [:]
        for c in candidates {
            bySize[c.logicalBytes, default: []].append(c)
        }

        var sizeCandidates: [CandidateFile] = []
        for (_, group) in bySize where group.count >= 2 {
            sizeCandidates.append(contentsOf: group)
        }

        // Stage 2: Parallel partial hash (first 8 KB + last 8 KB)
        let partialResults = await runBounded(items: sizeCandidates) { file -> PartialHashResult? in
            Self.computePartialHash(file: file)
        }

        struct SizePartialKey: Hashable {
            let size: Int64
            let partial: String
        }

        var byPartial: [SizePartialKey: [PartialHashResult]] = [:]
        for item in partialResults {
            let key = SizePartialKey(size: item.file.logicalBytes, partial: item.partialDigest)
            byPartial[key, default: []].append(item)
        }

        var alreadyFullHashed: [FullHashResult] = []
        var needFullHash: [CandidateFile] = []
        for (_, group) in byPartial where group.count >= 2 {
            for item in group {
                if let full = item.fullDigestIfSmall {
                    alreadyFullHashed.append(FullHashResult(file: item.file, sha256: full))
                } else {
                    needFullHash.append(item.file)
                }
            }
        }

        // Stage 3: Parallel full streaming SHA256
        let fullResults = await runBounded(items: needFullHash) { file -> FullHashResult? in
            guard let digest = Self.computeFullSHA256(path: file.path) else { return nil }
            return FullHashResult(file: file, sha256: digest)
        }

        let allFull = alreadyFullHashed + fullResults
        let hashedFilesCount = sizeCandidates.count

        var byFullHash: [String: [CandidateFile]] = [:]
        for item in allFull {
            byFullHash[item.sha256, default: []].append(item.file)
        }

        var groups: [DuplicateGroup] = []
        for (sha256, rawFiles) in byFullHash where rawFiles.count >= 2 {
            // Deterministic keep ordering:
            // 1. Prefer files NOT in /Downloads/ or /Desktop/
            // 2. Oldest mtime (original copy)
            // 3. Shortest path, then lexicographical
            let sorted = rawFiles.sorted { a, b in
                let aTemp = Self.isTransientFolder(a.path)
                let bTemp = Self.isTransientFolder(b.path)
                if aTemp != bTemp { return !aTemp }
                let am = a.mtime ?? Double.greatestFiniteMagnitude
                let bm = b.mtime ?? Double.greatestFiniteMagnitude
                if am != bm { return am < bm }
                if a.path.count != b.path.count { return a.path.count < b.path.count }
                return a.path < b.path
            }

            var seenExtents = Set<DevExtentKey>()
            var fileItems: [DuplicateFileItem] = []
            var reclaimable: Int64 = 0
            var cloneCount = 0

            for (idx, f) in sorted.enumerated() {
                let keep = (idx == 0)
                var isClone = false
                if let extent = FastFileSystem.queryFirstPhysicalExtentOffset(path: f.path), extent > 0 {
                    let extKey = DevExtentKey(dev: f.dev, offset: extent)
                    if seenExtents.contains(extKey) {
                        isClone = true
                    } else {
                        seenExtents.insert(extKey)
                    }
                }

                if !keep {
                    if isClone {
                        cloneCount += 1
                    } else {
                        reclaimable += f.physicalBytes
                    }
                }

                fileItems.append(DuplicateFileItem(
                    path: f.path,
                    name: f.name,
                    directory: f.directory,
                    logicalBytes: f.logicalBytes,
                    physicalBytes: f.physicalBytes,
                    lastModifiedAt: f.mtime,
                    isAPFSClone: isClone,
                    isSuggestedKeep: keep
                ))
            }

            let fileSize = sorted[0].logicalBytes
            let physPerCopy = sorted[0].physicalBytes
            groups.append(DuplicateGroup(
                sha256: sha256,
                fileSizeBytes: fileSize,
                physicalBytesPerCopy: physPerCopy,
                reclaimableBytes: reclaimable,
                apfsCloneCount: cloneCount,
                files: fileItems
            ))
        }

        groups.sort {
            if $0.reclaimableBytes != $1.reclaimableBytes {
                return $0.reclaimableBytes > $1.reclaimableBytes
            }
            return ($0.fileSizeBytes * Int64($0.files.count)) > ($1.fileSizeBytes * Int64($1.files.count))
        }

        let limitedGroups = Array(groups.prefix(options.maxGroups))
        let totalDupFiles = limitedGroups.reduce(0) { $0 + max(0, $1.files.count - 1) }
        let totalReclaimable = limitedGroups.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
        let totalClones = limitedGroups.reduce(0) { $0 + $1.apfsCloneCount }

        let end = DispatchTime.now()
        let durationMs = max(1, Int((end.uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000))

        return DuplicateScanReport(
            rootPath: standardizedRoot,
            minSizeBytes: options.minSizeBytes,
            scannedFilesCount: scannedCount,
            candidateFilesCount: sizeCandidates.count,
            hashedFilesCount: hashedFilesCount,
            groupCount: limitedGroups.count,
            totalDuplicateFiles: totalDupFiles,
            totalReclaimableBytes: totalReclaimable,
            apfsCloneCount: totalClones,
            durationMs: durationMs,
            groups: limitedGroups
        )
    }

    private func walkDirectory(
        path: String,
        rootDev: Int32,
        options: Options,
        collector: CandidateCollector,
        depth: Int
    ) async {
        var subdirs: [String] = []

        if let bulkEntries = FastFileSystem.readDirectoryBulk(at: path) {
            for entry in bulkEntries {
                if options.skipHiddenFiles && entry.name.hasPrefix(".") { continue }
                let childPath = path == "/" ? "/\(entry.name)" : "\(path)/\(entry.name)"
                if entry.isDirectory {
                    if options.skipAppBundles && Self.isBundleDirectory(entry.name) { continue }
                    var cst = stat()
                    if lstat(childPath, &cst) == 0 && cst.st_dev == rootDev {
                        subdirs.append(childPath)
                    }
                } else if entry.isRegularFile && !entry.isDataless {
                    if entry.totalSize >= options.minSizeBytes && entry.allocSize > 0 {
                        let cand = CandidateFile(
                            path: childPath,
                            name: entry.name,
                            directory: path,
                            dev: rootDev,
                            ino: entry.fileID,
                            logicalBytes: entry.totalSize,
                            physicalBytes: entry.allocSize,
                            mtime: entry.mtime
                        )
                        collector.addScannedFile(cand, isHardLinkCandidate: entry.linkCount > 1)
                    } else {
                        collector.incrementScannedOnly()
                    }
                }
            }
        } else {
            guard let dir = opendir(path) else { return }
            var names: [String] = []
            while let ent = readdir(dir) {
                let name = withUnsafePointer(to: &ent.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { cStr in
                        String(cString: cStr)
                    }
                }
                if name == "." || name == ".." { continue }
                if options.skipHiddenFiles && name.hasPrefix(".") { continue }
                names.append(name)
            }
            closedir(dir)

            for name in names {
                let childPath = path == "/" ? "/\(name)" : "\(path)/\(name)"
                var cst = stat()
                guard lstat(childPath, &cst) == 0 else { continue }
                let mode = cst.st_mode & S_IFMT
                if mode == S_IFDIR {
                    if options.skipAppBundles && Self.isBundleDirectory(name) { continue }
                    if cst.st_dev == rootDev {
                        subdirs.append(childPath)
                    }
                } else if mode == S_IFREG && (cst.st_flags & 0x4000_0000) == 0 {
                    let logical = Int64(cst.st_size)
                    let physical = Int64(cst.st_blocks) * 512
                    if logical >= options.minSizeBytes && physical > 0 {
                        let cand = CandidateFile(
                            path: childPath,
                            name: name,
                            directory: path,
                            dev: cst.st_dev,
                            ino: cst.st_ino,
                            logicalBytes: logical,
                            physicalBytes: physical,
                            mtime: TimeInterval(cst.st_mtimespec.tv_sec)
                        )
                        collector.addScannedFile(cand, isHardLinkCandidate: cst.st_nlink > 1)
                    } else {
                        collector.incrementScannedOnly()
                    }
                }
            }
        }

        if subdirs.isEmpty { return }

        if depth < 3 && subdirs.count >= 2 {
            let maxConcurrent = max(4, ProcessInfo.processInfo.activeProcessorCount)
            await withTaskGroup(of: Void.self) { group in
                var idx = 0
                let initial = min(maxConcurrent, subdirs.count)
                while idx < initial {
                    let sub = subdirs[idx]
                    idx += 1
                    group.addTask {
                        await self.walkDirectory(path: sub, rootDev: rootDev, options: options, collector: collector, depth: depth + 1)
                    }
                }
                for await _ in group {
                    if idx < subdirs.count {
                        let sub = subdirs[idx]
                        idx += 1
                        group.addTask {
                            await self.walkDirectory(path: sub, rootDev: rootDev, options: options, collector: collector, depth: depth + 1)
                        }
                    }
                }
            }
        } else {
            for sub in subdirs {
                await walkDirectory(path: sub, rootDev: rootDev, options: options, collector: collector, depth: depth + 1)
            }
        }
    }

    private func runBounded<Input: Sendable, Output: Sendable>(
        items: [Input],
        work: @escaping @Sendable (Input) -> Output?
    ) async -> [Output] {
        guard !items.isEmpty else { return [] }
        let maxConcurrent = max(4, ProcessInfo.processInfo.activeProcessorCount)
        return await withTaskGroup(of: Output?.self) { group in
            var idx = 0
            let initial = min(maxConcurrent, items.count)
            while idx < initial {
                let item = items[idx]
                idx += 1
                group.addTask { work(item) }
            }
            var results: [Output] = []
            results.reserveCapacity(items.count)
            for await res in group {
                if let res { results.append(res) }
                if idx < items.count {
                    let item = items[idx]
                    idx += 1
                    group.addTask { work(item) }
                }
            }
            return results
        }
    }

    private static func computePartialHash(file: CandidateFile) -> PartialHashResult? {
        let fd = open(file.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var hasher = SHA256()
        if file.logicalBytes <= Int64(partialWindowBytes * 2) {
            var buf = [UInt8](repeating: 0, count: Int(file.logicalBytes))
            let totalRead = readFull(fd: fd, buffer: &buf, count: buf.count, offset: 0)
            guard totalRead == buf.count else { return nil }
            hasher.update(data: buf)
            let hex = hexString(hasher.finalize())
            return PartialHashResult(file: file, partialDigest: hex, fullDigestIfSmall: hex)
        } else {
            var head = [UInt8](repeating: 0, count: partialWindowBytes)
            let r1 = readFull(fd: fd, buffer: &head, count: partialWindowBytes, offset: 0)
            guard r1 == partialWindowBytes else { return nil }
            hasher.update(data: head)

            var tail = [UInt8](repeating: 0, count: partialWindowBytes)
            let tailOffset = off_t(file.logicalBytes - Int64(partialWindowBytes))
            let r2 = readFull(fd: fd, buffer: &tail, count: partialWindowBytes, offset: tailOffset)
            guard r2 == partialWindowBytes else { return nil }
            hasher.update(data: tail)

            let hex = hexString(hasher.finalize())
            return PartialHashResult(file: file, partialDigest: hex, fullDigestIfSmall: nil)
        }
    }

    private static func computeFullSHA256(path: String) -> String? {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var hasher = SHA256()
        var buf = [UInt8](repeating: 0, count: streamBufferBytes)
        while true {
            let n = buf.withUnsafeMutableBytes { raw -> Int in
                Darwin.read(fd, raw.baseAddress!, raw.count)
            }
            if n < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if n == 0 { break }
            hasher.update(data: buf[0..<n])
        }
        return hexString(hasher.finalize())
    }

    private static func readFull(fd: Int32, buffer: inout [UInt8], count: Int, offset: off_t) -> Int {
        var total = 0
        while total < count {
            let n = buffer.withUnsafeMutableBytes { raw -> Int in
                pread(fd, raw.baseAddress!.advanced(by: total), count - total, offset + off_t(total))
            }
            if n < 0 {
                if errno == EINTR { continue }
                return -1
            }
            if n == 0 { break }
            total += n
        }
        return total
    }

    private static func hexString(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func isBundleDirectory(_ name: String) -> Bool {
        name.hasSuffix(".app") || name.hasSuffix(".framework") || name.hasSuffix(".kext") || name.hasSuffix(".xpc")
    }

    private static func isTransientFolder(_ path: String) -> Bool {
        path.contains("/Downloads/") || path.contains("/Desktop/") || path.contains("/.Trash/")
    }
}
