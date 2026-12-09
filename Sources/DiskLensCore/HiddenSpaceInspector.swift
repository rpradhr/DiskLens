import Foundation

public struct SnapshotPurgeResult: Codable, Sendable {
    public let dateString: String
    public let succeeded: Bool
    public let dryRun: Bool
    public let message: String

    public init(dateString: String, succeeded: Bool, dryRun: Bool, message: String) {
        self.dateString = dateString
        self.succeeded = succeeded
        self.dryRun = dryRun
        self.message = message
    }
}

public final class HiddenSpaceInspector: Sendable {
    public init() {}

    public func inspect(volumePath: String = "/", restrictedPathsCount: Int = 0) -> HiddenSpaceInfo {
        let url = URL(fileURLWithPath: volumePath)
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey
        ]
        let values = try? url.resourceValues(forKeys: keys)

        let total = Int64(values?.volumeTotalCapacity ?? 0)
        let strictAvailable = Int64(values?.volumeAvailableCapacity ?? 0)
        let importantAvailable = values?.volumeAvailableCapacityForImportantUsage ?? strictAvailable
        let purgeable = max(0, importantAvailable - strictAvailable)
        let used = max(0, total - strictAvailable)

        let snapshots = listLocalSnapshots(mountPoint: volumePath)

        return HiddenSpaceInfo(
            volumeTotalBytes: total,
            volumeAvailableBytes: strictAvailable,
            volumeUsedBytes: used,
            purgeableBytes: purgeable,
            localSnapshots: snapshots,
            restrictedPathsCount: restrictedPathsCount
        )
    }

    public func listLocalSnapshots(mountPoint: String = "/") -> [LocalSnapshot] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = ["listlocalsnapshots", mountPoint]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return []
        }

        let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return [] }
        return Self.parseSnapshots(output)
    }

    public static func parseSnapshots(_ output: String) -> [LocalSnapshot] {
        var result: [LocalSnapshot] = []
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            // Typical format: com.apple.TimeMachine.2026-12-08-102030.local
            guard line.hasPrefix("com.apple.TimeMachine.") else { continue }
            let trimmed = line
                .replacingOccurrences(of: "com.apple.TimeMachine.", with: "")
                .replacingOccurrences(of: ".local", with: "")
            result.append(LocalSnapshot(dateString: trimmed, name: line))
        }
        return result
    }

    public func purgeSnapshot(dateString: String, dryRun: Bool = false) -> SnapshotPurgeResult {
        if dryRun {
            return SnapshotPurgeResult(
                dateString: dateString,
                succeeded: true,
                dryRun: true,
                message: "Dry run: would execute `/usr/bin/tmutil deletelocalsnapshots \(dateString)`."
            )
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        process.arguments = ["deletelocalsnapshots", dateString]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return SnapshotPurgeResult(
                dateString: dateString,
                succeeded: false,
                dryRun: false,
                message: "Failed to run tmutil: \(error.localizedDescription)"
            )
        }

        let out = String(data: stdoutPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: stderrPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        if process.terminationStatus == 0 {
            return SnapshotPurgeResult(
                dateString: dateString,
                succeeded: true,
                dryRun: false,
                message: out.isEmpty ? "Purged local snapshot \(dateString)." : out.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } else {
            let combined = (err + " " + out).trimmingCharacters(in: .whitespacesAndNewlines)
            return SnapshotPurgeResult(
                dateString: dateString,
                succeeded: false,
                dryRun: false,
                message: combined.isEmpty ? "tmutil exited with status \(process.terminationStatus) (may require administrator privileges)." : combined
            )
        }
    }
}
