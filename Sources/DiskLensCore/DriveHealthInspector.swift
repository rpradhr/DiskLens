import Foundation

public final class DriveHealthInspector: Sendable {
    public init() {}

    private struct NVMeHardwareDetails {
        let model: String
        let firmwareRevision: String?
        let trimSupported: Bool?
        let smartStatus: String?
    }

    public func inspectConnectedDrives() -> [ConnectedDriveInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey
        ]

        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? [URL(fileURLWithPath: "/")]

        let nvme = readNVMeHardware()
        var seenMounts = Set<String>()
        var drives: [ConnectedDriveInfo] = []

        for url in urls {
            let mountPoint = url.standardizedFileURL.path
            if mountPoint.hasPrefix("/System/Volumes/") { continue }
            guard seenMounts.insert(mountPoint).inserted else { continue }

            if let info = inspectVolume(url: url, mountPoint: mountPoint, nvme: nvme) {
                drives.append(info)
            }
        }

        if drives.isEmpty, let root = inspectVolume(url: URL(fileURLWithPath: "/"), mountPoint: "/", nvme: nvme) {
            drives.append(root)
        }

        drives.sort {
            if $0.isInternal != $1.isInternal { return $0.isInternal && !$1.isInternal }
            if $0.mountPoint == "/" { return true }
            if $1.mountPoint == "/" { return false }
            return $0.totalBytes > $1.totalBytes
        }

        return drives
    }

    public static func ejectVolume(mountPoint: String) -> Bool {
        guard mountPoint != "/" else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["eject", mountPoint]
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    // MARK: - Per-Volume Telemetry

    private func inspectVolume(
        url: URL,
        mountPoint: String,
        nvme: NVMeHardwareDetails?
    ) -> ConnectedDriveInfo? {
        let plist = readDiskutilPlist(mountPoint: mountPoint)
        let res = try? url.resourceValues(forKeys: [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsInternalKey,
            .volumeIsEjectableKey
        ])

        let volumeName = (plist["VolumeName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? res?.volumeName
            ?? (mountPoint == "/" ? "Macintosh HD" : url.lastPathComponent)

        let deviceNode = (plist["DeviceNode"] as? String) ?? "unknown"
        let filesystem = (plist["FilesystemName"] as? String)
            ?? (plist["FilesystemType"] as? String)
            ?? "APFS"
        let protocolName = (plist["BusProtocol"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? ((plist["Internal"] as? Bool ?? res?.volumeIsInternal ?? true) ? "Apple Fabric" : "External")

        let isInternal = (plist["Internal"] as? Bool) ?? res?.volumeIsInternal ?? (mountPoint == "/")
        let isSolidState = (plist["SolidState"] as? Bool) ?? true
        let isEjectable = (plist["Ejectable"] as? Bool) ?? res?.volumeIsEjectable ?? (!isInternal)
        let isFileVault = (plist["FileVault"] as? Bool) ?? false
        let blockSize = (plist["DeviceBlockSize"] as? Int) ?? 4096

        let mediaName = (plist["MediaName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let deviceModel: String
        let firmware: String?
        let trimSupported: Bool?

        if isInternal, let nvme {
            deviceModel = (mediaName?.isEmpty == false ? mediaName! : nvme.model)
            firmware = nvme.firmwareRevision
            trimSupported = nvme.trimSupported
        } else {
            deviceModel = (mediaName?.isEmpty == false ? mediaName! : (isSolidState ? "External SSD" : "External Drive"))
            firmware = nil
            trimSupported = nil
        }

        let rawSmart = (plist["SMARTStatus"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (isInternal ? nvme?.smartStatus : nil)
            ?? (isInternal ? "Verified" : "Not Supported")

        let totalBytes = (plist["APFSContainerSize"] as? NSNumber)?.int64Value
            ?? (plist["TotalSize"] as? NSNumber)?.int64Value
            ?? Int64(res?.volumeTotalCapacity ?? 0)
        guard totalBytes > 0 else { return nil }

        let containerFree = (plist["APFSContainerFree"] as? NSNumber)?.int64Value
            ?? Int64(res?.volumeAvailableCapacity ?? 0)
        let importantAvailable = res?.volumeAvailableCapacityForImportantUsage ?? containerFree
        let availableBytes = max(containerFree, importantAvailable)
        let purgeableBytes = max(0, importantAvailable - containerFree)
        let usedBytes = max(0, totalBytes - containerFree)

        let (score, status, notes) = evaluateHealth(
            smartStatus: rawSmart,
            totalBytes: totalBytes,
            availableBytes: availableBytes,
            purgeableBytes: purgeableBytes,
            isInternal: isInternal,
            isSolidState: isSolidState,
            isFileVault: isFileVault,
            trimSupported: trimSupported
        )

        return ConnectedDriveInfo(
            volumeName: volumeName,
            mountPoint: mountPoint,
            deviceNode: deviceNode,
            filesystem: filesystem,
            protocolName: protocolName,
            deviceModel: deviceModel,
            firmwareRevision: firmware,
            blockSize: blockSize,
            isInternal: isInternal,
            isSolidState: isSolidState,
            isEjectable: isEjectable,
            isFileVaultEnabled: isFileVault,
            trimSupported: trimSupported,
            smartStatus: rawSmart,
            totalBytes: totalBytes,
            usedBytes: usedBytes,
            availableBytes: availableBytes,
            purgeableBytes: purgeableBytes,
            healthStatus: status,
            healthScore: score,
            healthNotes: notes
        )
    }

    private func evaluateHealth(
        smartStatus: String,
        totalBytes: Int64,
        availableBytes: Int64,
        purgeableBytes: Int64,
        isInternal: Bool,
        isSolidState: Bool,
        isFileVault: Bool,
        trimSupported: Bool?
    ) -> (score: Int, status: DriveHealthStatus, notes: [String]) {
        var score = 100
        var notes: [String] = []
        let lowerSmart = smartStatus.lowercased()

        if lowerSmart.contains("fail") {
            score -= 60
            notes.append("SMART status reports Failing — back up this drive immediately.")
        } else if lowerSmart == "verified" {
            notes.append("SMART hardware self-check verified.")
        } else if !isInternal {
            notes.append("External USB/Thunderbolt bridges often omit SMART telemetry.")
        }

        let freeRatio = Double(availableBytes) / Double(max(Int64(1), totalBytes))
        if freeRatio < 0.08 || availableBytes < 15_000_000_000 {
            score -= 22
            notes.append("Critically low free space (< 15 GB or < 8%) can slow APFS and increase SSD write amplification.")
        } else if freeRatio < 0.15 || availableBytes < 35_000_000_000 {
            score -= 10
            notes.append("Free-space headroom is below 15%; keeping 15%+ free helps SSD wear leveling.")
        } else {
            let pct = Int(freeRatio * 100)
            notes.append("Healthy \(pct)% free-space headroom for APFS and SSD wear leveling.")
        }

        if isSolidState && trimSupported == true {
            notes.append("NVMe TRIM enabled for sustained SSD write performance.")
        }

        if isInternal {
            if isFileVault {
                notes.append("FileVault hardware encryption is active.")
            } else {
                score -= 5
                notes.append("FileVault encryption is off.")
            }
        }

        if purgeableBytes >= 5_000_000_000 {
            let formatted = ByteCountFormatter.string(fromByteCount: purgeableBytes, countStyle: .file)
            notes.append("\(formatted) of purgeable snapshots/caches can be reclaimed by macOS when needed.")
        }

        score = max(10, min(100, score))
        let status: DriveHealthStatus
        if lowerSmart.contains("fail") || score < 60 {
            status = .critical
        } else if score < 85 {
            status = .warning
        } else {
            status = .healthy
        }

        return (score, status, notes)
    }

    // MARK: - System Utilities

    private func readDiskutilPlist(mountPoint: String) -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["info", "-plist", mountPoint]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let dict = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                return [:]
            }
            return dict
        } catch {
            return [:]
        }
    }

    private func readNVMeHardware() -> NVMeHardwareDetails? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPNVMeDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0,
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let controllers = root["SPNVMeDataType"] as? [[String: Any]],
                  let items = controllers.first?["_items"] as? [[String: Any]],
                  let first = items.first else {
                return nil
            }

            let model = (first["device_model"] as? String)
                ?? (first["_name"] as? String)
                ?? "Apple NVMe SSD"
            let rev = first["device_revision"] as? String
            let trimStr = (first["spnvme_trim_support"] as? String)?.lowercased()
            let trim = trimStr.map { $0 == "yes" || $0 == "true" }
            let smart = first["smart_status"] as? String
            return NVMeHardwareDetails(model: model, firmwareRevision: rev, trimSupported: trim, smartStatus: smart)
        } catch {
            return nil
        }
    }
}
