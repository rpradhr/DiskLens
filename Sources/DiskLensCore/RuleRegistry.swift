import Foundation

public final class RuleRegistry: Sendable {
    public let version: String
    public let rules: [RuleDefinition]

    private let exactPaths: [String: RuleDefinition]
    private let suffixesByLastComponent: [String: [(suffix: String, rule: RuleDefinition)]]
    private let prefixRules: [(prefix: String, rule: RuleDefinition)]
    private let wildcardSuffixRules: [(cleanSuffix: String, rule: RuleDefinition)]

    public init(version: String = "1.0.0", rules: [RuleDefinition]) {
        self.version = version
        self.rules = rules

        let normalizedHome = Self.normalizePath(FileManager.default.homeDirectoryForCurrentUser.path)
        var exact: [String: RuleDefinition] = [:]
        var suffixes: [String: [(suffix: String, rule: RuleDefinition)]] = [:]
        var prefixes: [(prefix: String, rule: RuleDefinition)] = []
        var wildcardSuffixes: [(cleanSuffix: String, rule: RuleDefinition)] = []

        for rule in rules {
            for pattern in rule.pathPatterns {
                if pattern.hasPrefix("~/") {
                    let suffix = String(pattern.dropFirst(1)) // keeps leading "/"
                    let expanded = normalizedHome + suffix
                    if expanded.hasSuffix("*") {
                        prefixes.append((String(expanded.dropLast()), rule))
                    } else if exact[expanded] == nil {
                        exact[expanded] = rule
                    }

                    // Also support relative suffix matching inside sandboxed test roots
                    if suffix.hasSuffix("*") {
                        wildcardSuffixes.append((String(suffix.dropLast()), rule))
                    } else {
                        let lastComp = Self.lastPathComponent(of: suffix)
                        suffixes[lastComp, default: []].append((suffix, rule))
                    }
                } else {
                    let suffix = pattern.hasPrefix("/") ? pattern : "/" + pattern
                    if suffix.hasSuffix("*") {
                        wildcardSuffixes.append((String(suffix.dropLast()), rule))
                    } else {
                        let lastComp = Self.lastPathComponent(of: suffix)
                        suffixes[lastComp, default: []].append((suffix, rule))
                    }
                }
            }
        }

        self.exactPaths = exact
        self.suffixesByLastComponent = suffixes
        self.prefixRules = prefixes
        self.wildcardSuffixRules = wildcardSuffixes
    }

    public static func load(from path: String? = nil) throws -> RuleRegistry {
        let candidatePaths: [String] = [
            path,
            FileManager.default.currentDirectoryPath + "/rules/v1-registry.json",
            Bundle.main.bundlePath + "/Contents/Resources/rules/v1-registry.json"
        ].compactMap { $0 }

        for candidate in candidatePaths {
            if FileManager.default.fileExists(atPath: candidate) {
                let data = try Data(contentsOf: URL(fileURLWithPath: candidate))
                let decoded = try JSONDecoder().decode(RuleRegistryFile.self, from: data)
                return RuleRegistry(version: decoded.version, rules: decoded.rules)
            }
        }

        return RuleRegistry(version: "1.0.0-embedded", rules: Self.embeddedDefaultRules)
    }

    public func match(path: String) -> RuleDefinition? {
        let normalizedPath = Self.normalizePath(path)
        let name = Self.lastPathComponent(of: normalizedPath)
        return match(normalizedPath: normalizedPath, name: name)
    }

    public func match(normalizedPath: String, name: String) -> RuleDefinition? {
        if let rule = exactPaths[normalizedPath] {
            return rule
        }
        if let candidates = suffixesByLastComponent[name] {
            for entry in candidates where normalizedPath.hasSuffix(entry.suffix) {
                return entry.rule
            }
        }
        for entry in prefixRules where normalizedPath.hasPrefix(entry.prefix) {
            return entry.rule
        }
        for entry in wildcardSuffixRules {
            if let range = normalizedPath.range(of: entry.cleanSuffix) {
                let remainder = normalizedPath[range.upperBound...]
                if !remainder.contains("/") {
                    return entry.rule
                }
            }
        }
        return nil
    }

    private static func normalizePath(_ p: String) -> String {
        URL(fileURLWithPath: p).standardizedFileURL.path
    }

    private static func lastPathComponent(of path: String) -> String {
        if let idx = path.lastIndex(of: "/") {
            let after = path[path.index(after: idx)...]
            return after.isEmpty ? "/" : String(after)
        }
        return path
    }

    public static let embeddedDefaultRules: [RuleDefinition] = [
        RuleDefinition(
            id: "xcode-derived-data",
            name: "Xcode DerivedData",
            category: .developer,
            safetyTier: .regenerableCache,
            pathPatterns: ["~/Library/Developer/Xcode/DerivedData", "Library/Developer/Xcode/DerivedData"],
            plainEnglishReason: "Temporary build products and compiler indices created by Xcode. Safe to remove; Xcode rebuilds them on your next project build.",
            rebuildsAutomatically: true,
            evictOnly: false,
            cliHint: "rm -rf ~/Library/Developer/Xcode/DerivedData/*"
        ),
        RuleDefinition(
            id: "ollama-models",
            name: "Ollama Local LLM Weights",
            category: .ai,
            safetyTier: .safeToPurge,
            pathPatterns: ["~/.ollama/models", ".ollama/models"],
            plainEnglishReason: "Downloaded local LLM weight blobs. Safe to purge unused models; re-pull anytime with ollama pull.",
            rebuildsAutomatically: false,
            evictOnly: false,
            cliHint: "ollama list"
        ),
        RuleDefinition(
            id: "npm-cache",
            name: "npm Package Cache",
            category: .developer,
            safetyTier: .regenerableCache,
            pathPatterns: ["~/.npm", ".npm"],
            plainEnglishReason: "Cached JavaScript tarballs downloaded by npm. Safe to clear; npm re-fetches packages on demand.",
            rebuildsAutomatically: true,
            evictOnly: false,
            cliHint: "npm cache clean --force"
        ),
        RuleDefinition(
            id: "icloud-drive-local",
            name: "iCloud Drive Local Cache",
            category: .cloud,
            safetyTier: .evictLocalOnly,
            pathPatterns: ["~/Library/Mobile Documents", "Library/Mobile Documents"],
            plainEnglishReason: "Cloud-synced files managed by iCloud Drive. Use Evict Local Copy to free SSD space while keeping files in iCloud.",
            rebuildsAutomatically: false,
            evictOnly: true,
            cliHint: "brctl evict <path>"
        )
    ]
}
