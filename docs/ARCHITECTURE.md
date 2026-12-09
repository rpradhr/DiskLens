# DiskLens Architecture

DiskLens is organized around a single Swift 6 core library (`DiskLensCore`) consumed by three user-facing surfaces: the native macOS desktop app (`DiskLensApp`), the CLI (`disklens`), and the local HTTP/1.1 API server (`LocalHTTPServer`) paired with a React + TypeScript + Vite web UI (`web/`).

---

## 1. Module Overview

| Target / Folder | Role | Key Files |
|---|---|---|
| `DiskLensCore` | APFS scanning, duplicate detection, rule matching, safety guard, SQLite history, app/orphan detection | `FastFileSystem.swift`, `APFSScanner.swift`, `DuplicateFinder.swift`, `RuleRegistry.swift`, `SafetyGuard.swift`, `CollectorEngine.swift`, `HistoryStore.swift`, `AppUninstaller.swift`, `HiddenSpaceInspector.swift` |
| `DiskLensApp` | Native macOS 14+ SwiftUI + AppKit desktop app | `DiskLensApp.swift`, `AppState.swift`, `ContentView.swift`, `SpaceMapView.swift`, `DuplicatesView.swift`, `SecondaryViews.swift` |
| `disklens` | CLI entry point and lightweight POSIX socket HTTP/1.1 server | `main.swift`, `HTTPServer.swift` |
| `web/` | Browser-based explorer (Sunburst, Treemap, Miller Columns, Duplicates, Growth Diff, Collector) | `src/App.tsx`, `src/components/*`, `src/lib/*` |
| `rules/` | Auditable semantic cleanup registry | `v1-registry.json` (30 rules) |

---

## 2. Fast APFS Enumeration (`FastFileSystem.swift`)

Standard `FileManager.enumerator` or `readdir` + `lstat` issues at least two syscalls per file and allocates Objective-C/Foundation objects for every entry. `FastFileSystem.readDirectoryBulk(at:)` instead uses macOS `getattrlistbulk` with a 64 KB aligned buffer (`UnsafeMutableRawBufferPointer`), fetching in a single kernel round-trip:

- `ATTR_CMN_RETURNED_ATTRS`, `ATTR_CMN_NAME`, `ATTR_CMN_OBJTYPE`, `ATTR_CMN_MODTIME`, `ATTR_CMN_ACCTIME`, `ATTR_CMN_FLAGS`, `ATTR_CMN_FILEID`
- `ATTR_FILE_LINKCOUNT`, `ATTR_FILE_TOTALSIZE`, `ATTR_FILE_ALLOCSIZE`

### Safety & Correctness Details
- **Unaligned Loads**: Every field is parsed in Apple's documented bit order using `loadUnaligned(fromByteOffset:as:)` and advancing by the entry's leading `UInt32` `entryLength`.
- **Dataless Cloud Files**: Entries with `SF_DATALESS` (`0x40000000`) are never opened for `fcntl` or hashing, preventing accidental iCloud/CloudStorage hydration.
- **Filesystem Fallback**: If `getattrlistbulk` returns `ENOTSUP` or `EINVAL` (e.g., non-APFS network mounts), callers fall back to `opendir`/`readdir` + `lstat`.

---

## 3. APFS-Aware Scanning (`APFSScanner.swift`)

`APFSScanner` computes both **Physical Bytes** (`allocSize` / `st_blocks * 512`) and **Logical Bytes** (`totalSize` / `st_size`):

1. **Mount-Point Boundary Guard**: Subdirectories with `st_dev != rootDevice` are not traversed (preventing `/Volumes`, `/dev`, or APFS firmlink loops when scanning `/`).
2. **Hard-Link Deduplication**: Files with `linkCount > 1` are tracked in `seenHardLinks` by `(st_dev, st_ino)`. Additional links report `0` physical bytes and add to `hardLinkDedupeBytes`.
3. **Lazy Size-Gated Clone Deduplication**: Opening every file on disk for `fcntl(F_LOG2PHYS_EXT)` is expensive. `ScanDedupeState` records the first path seen for each `(dev, physicalBytes)` pair and only queries `F_LOG2PHYS_EXT` if:
   - a **second** file with identical `(dev, physicalBytes)` is encountered (lazily querying the first path and current path), **or**
   - the file is `>= 16 MB` (`largeFileImmediateExtentThreshold`).
   When two files share the same non-zero physical extent offset, the clone contributes `0` physical bytes and adds to `cloneSavingsBytes`.
4. **Bounded Parallelism & Depth Pruning**: Subdirectories up to `depth < 3` are dispatched through a bounded `TaskGroup` (`max(4, activeProcessorCount)`). When `maxDepth` is reached, totals and `RuleRegistry` matches continue aggregating, while `children` arrays are not retained in memory.

---

## 4. Precompiled Pattern Matching (`RuleRegistry.swift`)

At initialization, `RuleRegistry` expands `~/` patterns once and compiles all rules into:
- `exactPaths: [String: RuleDefinition]`
- `suffixesByLastComponent: [String: [(suffix: String, rule: RuleDefinition)]]`
- `prefixRules` and `wildcardSuffixRules`

During traversal, `match(normalizedPath:name:)` performs O(1) dictionary lookups with zero `URL` allocations.

---

## 5. 3-Stage Duplicate Finder (`DuplicateFinder.swift`)

1. **Stage 1 — Size Grouping & Hard-Link Exclusion**: Walks `rootPath` via `readDirectoryBulk`, skipping symlinks, `SF_DATALESS` files, and `.app`/`.framework`/`.kext`/`.xpc` bundle interiors by default (`skipAppBundles: true`). Hard links (`(dev, ino)`) are deduplicated upfront because deleting a hard link reclaims `0` bytes. Only size buckets with `count >= 2` advance.
2. **Stage 2 — Parallel 16 KB Partial `CryptoKit.SHA256`**: Reads the first 8 KB + last 8 KB via `pread` (`O_RDONLY | O_NONBLOCK | O_NOFOLLOW`). Files `<= 16 KB` are full-hashed in this single pass.
3. **Stage 3 — Parallel Streaming `SHA256` & APFS Extent Check**: Remaining candidates are streamed in 64 KB chunks. Groups are sorted for **Suggested Keep** (preferring non-`Downloads`/`Desktop` paths, then oldest `mtime`, then shortest path). Physical extents are checked via `F_LOG2PHYS_EXT` so APFS CoW clones are marked `isAPFSClone = true` and excluded from `reclaimableBytes`.

---

## 6. Growth History (`HistoryStore.swift`)

Snapshots are persisted in SQLite3 (`WAL` mode, `foreign_keys = ON`, `synchronous = NORMAL`) at `~/Library/Application Support/DiskLens/history.sqlite`:

- `snapshots (id, root_path, created_at, total_physical_bytes, total_logical_bytes)`
- `dir_entries (snapshot_id, path, name, physical_bytes, depth, safety_tier, rule_name)`

`computeDiff(rootPath:window:)` compares the latest snapshot against the snapshot closest to `now - window` (`24h`, `7d`, `30d`, `90d`).

---

## 7. Native macOS App (`Sources/DiskLensApp/`)

`DiskLensApp` uses SwiftUI (`NavigationSplitView`, `Canvas`, `.sheet`) and `@Observable` (`AppState` on `@MainActor`). All filesystem scans, duplicate hashing, SQLite queries, and cleanup executions run inside `Task.detached(priority: .userInitiated)` so the 60/120 Hz UI remains responsive.
