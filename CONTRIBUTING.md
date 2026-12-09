# Contributing to DiskLens

Thank you for helping improve DiskLens! We welcome bug reports, performance improvements, new cleanup rules, and UI refinements.

## Prerequisites

- **macOS 14 (Sonoma)** or later on Apple Silicon or Intel
- **Xcode 16+ / Swift 6.0+** toolchain (`swift --version`)
- **Node.js 20+** and **npm** (for `web/` UI and `scripts/run-e2e.mjs`)

## Project Layout

- `Sources/DiskLensCore/` — Swift 6 core library (APFS scanner, duplicate finder, rules, safety guard, SQLite history, app/orphan scanner)
- `Sources/DiskLensApp/` — Native SwiftUI + AppKit macOS desktop app
- `Sources/disklens/` — CLI and local HTTP/1.1 API server
- `Tests/DiskLensCoreTests/` — XCTest unit & APFS integration suite
- `web/` — React + TypeScript + Vite web interface
- `rules/v1-registry.json` — Open semantic cleanup ruleset
- `scripts/run-e2e.mjs` — Full-stack CLI + HTTP + APFS sandbox test

## Coding Guidelines

1. **Swift 6 Strict Concurrency**: All `DiskLensCore` types must remain `Sendable` without data races. UI state in `DiskLensApp` belongs on `@MainActor`.
2. **Safety First**: Never weaken `SafetyGuard` (SIP blocks, `SF_RESTRICTED` checks, cloud `evictOnly` enforcement, or explicit confirmation for permanent deletion).
3. **No Accidental Cloud Downloads**: Always check/skip `SF_DATALESS` (`0x40000000`) when reading file contents or extents.

## Adding a Cleanup Rule

1. Edit `rules/v1-registry.json` following the schema documented in [docs/SAFETY_AND_RULES.md](docs/SAFETY_AND_RULES.md).
2. Prefer conservative `safetyTier` classifications (`user_data_caution` whenever personal artifacts or credentials might live inside a path).
3. Verify `swift test` passes (`RuleRegistryTests` validates loading and matching).

## Pull Request Checklist

Before opening a PR, run all three checks locally:

```bash
swift test
cd web && npm test && npm run build && cd ..
node scripts/run-e2e.mjs
```

If you modified `Sources/DiskLensApp/`, also verify the release bundle builds and signs cleanly:

```bash
bash scripts/build-app.sh
```
