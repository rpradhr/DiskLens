import Foundation
import Darwin

public struct BulkDirEntry: Sendable {
    public let name: String
    public let objType: fsobj_type_t
    public let flags: UInt32
    public let fileID: UInt64
    public let mtime: TimeInterval
    public let atime: TimeInterval
    public let linkCount: UInt32
    public let allocSize: Int64
    public let totalSize: Int64

    public var isDirectory: Bool { objType == VDIR.rawValue }
    public var isRegularFile: Bool { objType == VREG.rawValue }
    public var isSymlink: Bool { objType == VLNK.rawValue }
    public var isDataless: Bool { (flags & 0x4000_0000) != 0 } // SF_DATALESS
    public var isRestricted: Bool { (flags & 0x0008_0000) != 0 } // SF_RESTRICTED
}

public enum FastFileSystem {
    private static let bulkBufferSize = 65_536

    public static func readDirectoryBulk(at path: String) -> [BulkDirEntry]? {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var attrList = attrlist()
        attrList.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        attrList.commonattr =
            attrgroup_t(ATTR_CMN_RETURNED_ATTRS) |
            attrgroup_t(ATTR_CMN_NAME) |
            attrgroup_t(ATTR_CMN_OBJTYPE) |
            attrgroup_t(ATTR_CMN_MODTIME) |
            attrgroup_t(ATTR_CMN_ACCTIME) |
            attrgroup_t(ATTR_CMN_FLAGS) |
            attrgroup_t(ATTR_CMN_FILEID)
        attrList.fileattr =
            attrgroup_t(ATTR_FILE_LINKCOUNT) |
            attrgroup_t(ATTR_FILE_TOTALSIZE) |
            attrgroup_t(ATTR_FILE_ALLOCSIZE)

        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: bulkBufferSize, alignment: 8)
        defer { buffer.deallocate() }
        guard let base = buffer.baseAddress else { return nil }

        var entries: [BulkDirEntry] = []
        entries.reserveCapacity(64)

        while true {
            let count = getattrlistbulk(fd, &attrList, base, bulkBufferSize, 0)
            if count < 0 {
                if errno == ENOTSUP || errno == EINVAL {
                    return nil
                }
                return entries.isEmpty ? nil : entries
            }
            if count == 0 {
                break
            }

            var entryOffset = 0
            for _ in 0..<count {
                guard entryOffset + 4 <= bulkBufferSize else { break }
                let entryLength = Int(buffer.loadUnaligned(fromByteOffset: entryOffset, as: UInt32.self))
                if entryLength <= 0 || entryOffset + entryLength > bulkBufferSize { break }

                var cursor = entryOffset + 4
                let returned = buffer.loadUnaligned(fromByteOffset: cursor, as: attribute_set_t.self)
                cursor += MemoryLayout<attribute_set_t>.size

                var name = ""
                if (returned.commonattr & attrgroup_t(ATTR_CMN_NAME)) != 0 {
                    let nameRefOffset = cursor
                    let nameRef = buffer.loadUnaligned(fromByteOffset: nameRefOffset, as: attrreference_t.self)
                    cursor += MemoryLayout<attrreference_t>.size
                    let strOffset = nameRefOffset + Int(nameRef.attr_dataoffset)
                    if strOffset >= entryOffset && strOffset < entryOffset + entryLength {
                        let ptr = base.advanced(by: strOffset).assumingMemoryBound(to: CChar.self)
                        name = String(cString: ptr)
                    }
                }

                var objType: fsobj_type_t = VNON.rawValue
                if (returned.commonattr & attrgroup_t(ATTR_CMN_OBJTYPE)) != 0 {
                    objType = buffer.loadUnaligned(fromByteOffset: cursor, as: fsobj_type_t.self)
                    cursor += MemoryLayout<fsobj_type_t>.size
                }

                var mtime: TimeInterval = 0
                if (returned.commonattr & attrgroup_t(ATTR_CMN_MODTIME)) != 0 {
                    let ts = buffer.loadUnaligned(fromByteOffset: cursor, as: timespec.self)
                    mtime = TimeInterval(ts.tv_sec)
                    cursor += MemoryLayout<timespec>.size
                }

                var atime: TimeInterval = 0
                if (returned.commonattr & attrgroup_t(ATTR_CMN_ACCTIME)) != 0 {
                    let ts = buffer.loadUnaligned(fromByteOffset: cursor, as: timespec.self)
                    atime = TimeInterval(ts.tv_sec)
                    cursor += MemoryLayout<timespec>.size
                }

                var flags: UInt32 = 0
                if (returned.commonattr & attrgroup_t(ATTR_CMN_FLAGS)) != 0 {
                    flags = buffer.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
                    cursor += MemoryLayout<UInt32>.size
                }

                var fileID: UInt64 = 0
                if (returned.commonattr & attrgroup_t(ATTR_CMN_FILEID)) != 0 {
                    fileID = buffer.loadUnaligned(fromByteOffset: cursor, as: UInt64.self)
                    cursor += MemoryLayout<UInt64>.size
                }

                var linkCount: UInt32 = 1
                if (returned.fileattr & attrgroup_t(ATTR_FILE_LINKCOUNT)) != 0 {
                    linkCount = buffer.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
                    cursor += MemoryLayout<UInt32>.size
                }

                var totalSize: Int64 = 0
                if (returned.fileattr & attrgroup_t(ATTR_FILE_TOTALSIZE)) != 0 {
                    totalSize = buffer.loadUnaligned(fromByteOffset: cursor, as: Int64.self)
                    cursor += MemoryLayout<Int64>.size
                }

                var allocSize: Int64 = 0
                if (returned.fileattr & attrgroup_t(ATTR_FILE_ALLOCSIZE)) != 0 {
                    allocSize = buffer.loadUnaligned(fromByteOffset: cursor, as: Int64.self)
                    cursor += MemoryLayout<Int64>.size
                }

                entryOffset += entryLength

                if name.isEmpty || name == "." || name == ".." {
                    continue
                }

                entries.append(BulkDirEntry(
                    name: name,
                    objType: objType,
                    flags: flags,
                    fileID: fileID,
                    mtime: mtime,
                    atime: atime,
                    linkCount: linkCount,
                    allocSize: allocSize,
                    totalSize: totalSize
                ))
            }
        }

        return entries
    }

    public static func queryFirstPhysicalExtentOffset(path: String) -> Int64? {
        let fd = open(path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var l2p = log2phys()
        l2p.l2p_flags = 0
        l2p.l2p_contigbytes = 0
        l2p.l2p_devoffset = 0

        if fcntl(fd, F_LOG2PHYS_EXT, &l2p) == 0 {
            return Int64(l2p.l2p_devoffset)
        }
        return nil
    }

    public static func measurePhysicalBytes(at path: String) -> Int64 {
        var st = stat()
        guard lstat(path, &st) == 0 else { return 0 }
        let mode = st.st_mode & S_IFMT
        if mode != S_IFDIR {
            if (st.st_flags & 0x4000_0000) != 0 { return 0 } // SF_DATALESS
            return Int64(st.st_blocks) * 512
        }
        return measureDirectoryPhysicalBytes(at: path, rootDev: st.st_dev)
    }

    private static func measureDirectoryPhysicalBytes(at path: String, rootDev: Int32) -> Int64 {
        if let entries = readDirectoryBulk(at: path) {
            var total: Int64 = 0
            for entry in entries {
                if entry.isSymlink || entry.isDataless { continue }
                let childPath = path == "/" ? "/\(entry.name)" : "\(path)/\(entry.name)"
                if entry.isDirectory {
                    var cst = stat()
                    if lstat(childPath, &cst) == 0 && cst.st_dev == rootDev {
                        total += measureDirectoryPhysicalBytes(at: childPath, rootDev: rootDev)
                    }
                } else {
                    total += entry.allocSize
                }
            }
            return total
        }

        // Fallback to opendir/readdir + lstat
        guard let dir = opendir(path) else { return 0 }
        defer { closedir(dir) }
        var total: Int64 = 0
        while let entry = readdir(dir) {
            let childName = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { cStr in
                    String(cString: cStr)
                }
            }
            if childName == "." || childName == ".." { continue }
            let childPath = path == "/" ? "/\(childName)" : "\(path)/\(childName)"
            var cst = stat()
            guard lstat(childPath, &cst) == 0 else { continue }
            if (cst.st_flags & 0x4000_0000) != 0 { continue }
            let cmode = cst.st_mode & S_IFMT
            if cmode == S_IFLNK { continue }
            if cmode == S_IFDIR {
                if cst.st_dev == rootDev {
                    total += measureDirectoryPhysicalBytes(at: childPath, rootDev: rootDev)
                }
            } else {
                total += Int64(cst.st_blocks) * 512
            }
        }
        return total
    }
}
