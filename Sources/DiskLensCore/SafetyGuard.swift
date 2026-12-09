import Foundation
import Darwin

public struct SafetyValidationResult: Sendable {
    public let allowed: Bool
    public let reason: String?
}

public final class SafetyGuard: Sendable {
    private let ruleRegistry: RuleRegistry

    public init(ruleRegistry: RuleRegistry) {
        self.ruleRegistry = ruleRegistry
    }

    private static let sipProtectedExactPaths: Set<String> = [
        "/",
        "/System",
        "/usr",
        "/bin",
        "/sbin",
        "/Library/Apple",
        "/private/var/db",
        "/Volumes"
    ]

    private static let sipProtectedPrefixes: [String] = [
        "/System/",
        "/bin/",
        "/sbin/",
        "/Library/Apple/",
        "/private/var/db/"
    ]

    public func isSIPProtected(_ path: String) -> Bool {
        let canonical = URL(fileURLWithPath: path).standardizedFileURL.path
        if Self.sipProtectedExactPaths.contains(canonical) {
            return true
        }
        for prefix in Self.sipProtectedPrefixes {
            if canonical.hasPrefix(prefix) {
                return true
            }
        }
        if canonical.hasPrefix("/usr/") && !canonical.hasPrefix("/usr/local/") && canonical != "/usr/local" {
            return true
        }

        var st = stat()
        if lstat(canonical, &st) == 0 {
            let sfRestricted = UInt32(0x00080000)
            if (st.st_flags & sfRestricted) != 0 {
                return true
            }
        }
        return false
    }

    public func isCloudManagedPath(_ path: String) -> Bool {
        let canonical = URL(fileURLWithPath: path).standardizedFileURL.path
        if let rule = ruleRegistry.match(path: canonical), rule.evictOnly {
            return true
        }
        // Check ancestor directories in case a file inside iCloud/GoogleDrive/Dropbox/OneDrive is targeted
        var current = URL(fileURLWithPath: canonical)
        for _ in 0..<8 {
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path || parent.path == "/" { break }
            if let rule = ruleRegistry.match(path: parent.path), rule.evictOnly {
                return true
            }
            current = parent
        }
        return false
    }

    public func validate(action: CollectorAction) -> SafetyValidationResult {
        if action.kind == .purgeSnapshot {
            if action.path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return SafetyValidationResult(allowed: false, reason: "Snapshot date identifier is empty.")
            }
            return SafetyValidationResult(allowed: true, reason: nil)
        }

        if isSIPProtected(action.path) {
            return SafetyValidationResult(
                allowed: false,
                reason: "Blocked by System Integrity Protection (SIP) guard: \(action.path) is a protected macOS system path."
            )
        }

        if (action.kind == .trash || action.kind == .delete) && isCloudManagedPath(action.path) {
            return SafetyValidationResult(
                allowed: false,
                reason: "Blocked raw deletion on cloud-synced directory (\(action.path)). Use 'Evict Local Copy' to free SSD space without deleting remote cloud files."
            )
        }

        return SafetyValidationResult(allowed: true, reason: nil)
    }
}
