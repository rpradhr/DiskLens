<div align="center">

<img src="assets/disklens-logo.svg" alt="DiskLens Logo" width="104" height="104" />

# DiskLens

**Explainable macOS storage intelligence — native SwiftUI app, CLI, and web explorer.**

APFS Copy-on-Write clone & hard-link deduplication · 3-stage SHA-256 duplicate finder · 30 auditable cleanup rules · Trash-first Collector

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?style=flat-square&logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)
![APFS Native](https://img.shields.io/badge/APFS-Native-0D9488?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-1D4ED8?style=flat-square)
![Local Only](https://img.shields.io/badge/Telemetry-Zero-0F766E?style=flat-square)

</div>

---

## Product Thesis & Key Trade-Offs

Most macOS storage tools force an awkward compromise:

- **Visualizers** (DaisyDisk, GrandPerspective) show raw paths inside `~/Library` but leave you researching whether deleting a folder will break Xcode, Docker, or local models.
- **Subscription cleaners** bundle opaque "one-click" sweeps with background agents that technical users distrust.
- **Legacy POSIX tools** (`du`, `find`) double-count APFS Copy-on-Write clones and hard links, and risk hydrating `SF_DATALESS` iCloud placeholders.

**Deliberate Design Decisions in DiskLens:**
- **Open, auditable rules over black-box heuristics**: All 30 cleanup rules live in plain JSON ([`rules/v1-registry.json`](rules/v1-registry.json)) with explicit `safetyTier` classifications and human-readable explanations.
- **Trash-first reversibility**: Every deletion stages through a dry-run Collector and defaults to `FileManager.trashItem`; cloud-synced directories are blocked from raw deletion and steered to `Evict Local Copy Only`.
- **Native APFS speed without background bloat**: Built directly on `getattrlistbulk`, lazy `F_LOG2PHYS_EXT` extent checks, and SQLite3 WAL with zero background daemons and zero telemetry.

---

## Why DiskLens?

Traditional macOS disk analyzers use generic POSIX traversal (`du`, `FileManager.enumerator`) that double-counts **APFS Copy-on-Write clones** and **hard links**, reports "System Data" as an opaque black box, and leaves users guessing whether deleting a folder will break Xcode, Docker, or iCloud.

**DiskLens** is built from the ground up for Apple Silicon & APFS:

- **True APFS Physical Accounting**: Uses `getattrlistbulk` (64 KB kernel batches) and lazy size-gated `F_LOG2PHYS_EXT` extent checks to deduplicate APFS clones and `(dev, ino)` hard links, while skipping `SF_DATALESS` iCloud placeholders so scanning never triggers accidental cloud downloads.
- **3-Stage APFS-Aware Duplicate Finder**: Groups by logical size → parallel 16 KB partial `CryptoKit.SHA256` (head + tail) → parallel streaming 64 KB `SHA256`, then checks APFS extents so CoW clones are flagged `APFS Clone (0 B)` instead of inflating reclaimable space.
- **30 Auditable Cleanup Rules**: Open JSON registry ([`rules/v1-registry.json`](rules/v1-registry.json)) spanning **Developer** (16), **Local AI** (5), **Cloud** (4), **macOS** (3), and **Containers** (2) with plain-English explanations and safety tiers.
- **Trash-First Safety Guard**: Enforces macOS System Integrity Protection (SIP) & `SF_RESTRICTED` blocks, steers cloud-synced paths (`iCloud Drive`, `Google Drive`, `Dropbox`, `OneDrive`) to **Evict Local Copy Only**, and previews every action in a Dry-Run Collector before moving anything to Trash.
- **Three Interfaces, One Core**: Native SwiftUI macOS app (`DiskLens.app`), scriptable `disklens` CLI, and local `127.0.0.1` HTTP API + React/Vite Web UI.

---

## Measured Performance (Apple M5 Pro, macOS 27.2, Release Build)

| Workload | Duration | Notes |
|---|---:|---|
| Scan `~/Library/Caches` (7.51 GB) | **1,396 ms** | `getattrlistbulk` + lazy extent dedupe + bounded parallelism |
| Scan project directory (`480 MB`) | **108 ms** | Zero `URL` allocations in precompiled `RuleRegistry` |
| Apps & Orphans (`/Applications` + `~/Library`) | **1,549 ms** | Single-pass Library indexing + `DispatchQueue.concurrentPerform` |
| Duplicate scan `~/Library/Caches` (`>= 1 MB`) | **213 ms** | Found 4 groups / 572 MB reclaimable via 3-stage `SHA256` |

---

## Quick Start

### 1. Native macOS App (`DiskLens.app`)

```bash
bash scripts/build-app.sh
open dist/DiskLens.app
```

> **Requirements:** macOS 14 (Sonoma) or later, Xcode / Swift 6.0+. See [Native App Guide](docs/NATIVE_APP_GUIDE.md) for `/Applications` installation, keyboard shortcuts (`⌘O`, `⌘R`, `⌘D`, `⌘K`), and optional Full Disk Access setup.

### 2. Native CLI

```bash
swift build -c release --product disklens
./.build/release/disklens scan ~ --depth 5
./.build/release/disklens find "kind:pdf >1MB"
./.build/release/disklens dupes ~ --min-size 1048576
./.build/release/disklens diff ~ --window 7d
./.build/release/disklens clean ~ --dry-run
./.build/release/disklens orphans
./.build/release/disklens snapshots
```

### 3. Web UI & Local API Server

```bash
cd web && npm install && npm run build && cd ..
./.build/release/disklens serve --port 7420 --static web/dist
```

Open `http://127.0.0.1:7420` in your browser. Pass `--host 0.0.0.0` only if you intentionally want LAN access.

---

## Architecture

```mermaid
flowchart LR
    subgraph Clients["User Interfaces"]
        APP["DiskLensApp<br/>(Native SwiftUI + AppKit)"]
        CLI["disklens CLI<br/>(scan · dupes · diff · clean)"]
        WEB["React + Vite Web UI<br/>(Sunburst · Treemap · Dupes)"]
    end

    HTTP["LocalHTTPServer<br/>(127.0.0.1:7420)"]

    subgraph Core["DiskLensCore (Swift 6)"]
        FS["FastFileSystem<br/>(getattrlistbulk · F_LOG2PHYS_EXT)"]
        SCAN["APFSScanner"]
        DUPE["DuplicateFinder<br/>(Size → 16KB → SHA256)"]
        RULES["RuleRegistry<br/>(30 JSON Rules)"]
        SAFE["SafetyGuard &amp; Collector<br/>(SIP · Cloud Evict · Trash)"]
        HIST["HistoryStore<br/>(SQLite3 WAL)"]
        APPS["AppUninstaller<br/>&amp; HiddenSpaceInspector"]
    end

    APP --> Core
    CLI --> Core
    WEB --> HTTP --> Core
    SCAN --> FS
    DUPE --> FS
    APPS --> FS
    SCAN --> RULES
    SAFE --> RULES
```

---

## Safety Architecture

1. **System Integrity Protection (SIP) Guard**: Hard-blocks `/System`, `/usr` (except `/usr/local`), `/bin`, `/sbin`, `/Library/Apple`, `/private/var/db`, `/Volumes`, and any inode flagged `SF_RESTRICTED`.
2. **Cloud-Sync Protection**: Paths inside iCloud Drive, Google Drive, Dropbox, or OneDrive cannot be raw-deleted or trashed; DiskLens steers them exclusively to `Evict Local Copy` (`FileManager.evictUbiquitousItem`).
3. **Trash-First Collector**: All deletions stage into the Collector basket, run through `dryRun` validation, and move to macOS Trash (`FileManager.trashItem`) unless **Skip Trash** is explicitly toggled and confirmed.
4. **Local-Only & Zero Telemetry**: 100% offline. Growth history is stored locally in `~/Library/Application Support/DiskLens/history.sqlite`.

---

## Documentation

| Guide | Contents |
|---|---|
| [Product Requirements (PRD)](docs/PRD.md) | Product thesis, user personas, non-goals, APFS edge cases, and phased roadmap |
| [Architecture](docs/ARCHITECTURE.md) | `DiskLensCore` internals, `getattrlistbulk`, lazy clone dedupe, 3-stage `DuplicateFinder`, SQLite schema |
| [CLI Reference](docs/CLI_REFERENCE.md) | All `disklens` subcommands, flags, defaults, and JSON examples |
| [HTTP API Reference](docs/API_REFERENCE.md) | Local REST endpoints (`/api/scan`, `/api/duplicates`, `/api/collector/*`, etc.) |
| [Safety & Rules Guide](docs/SAFETY_AND_RULES.md) | Safety tiers, SIP/Cloud guards, and adding rules to `rules/v1-registry.json` |
| [Native App Guide](docs/NATIVE_APP_GUIDE.md) | Building `DiskLens.app`, shortcuts, Full Disk Access, and troubleshooting |

---

## Development & Testing

```bash
# Swift unit & APFS integration tests (9 tests)
swift test

# Web UI unit tests & production bundle (9 tests)
cd web && npm test && npm run build && cd ..

# Full-stack E2E sandbox verification (CLI + HTTP API + APFS clones/hardlinks)
node scripts/run-e2e.mjs
```

---

## Brand & Logo Concepts

DiskLens includes 6 geometric SVG logo concepts in [`assets/logos/`](assets/logos):

- `01-aperture-ring.svg` — Concentric iris ring with calibrated storage arcs
- `02-optical-prism.svg` — Glass lens refracting storage into Active / Purgeable / Reclaimable beams
- `03-strata-disc.svg` *(active default)* — Stacked translucent platters representing physical blocks, clones, and snapshots
- `04-vernier-dial.svg` — Horological gauge with fine tick marks and a reclaimable arc
- `05-monogram-d-lens.svg` — Architectural `D` formed by concentric storage arcs
- `06-clone-echo.svg` — Solid physical disc paired with a dashed APFS clone echo

---

## Roadmap

- **Quick Find (`⌥Space` / `⌘⇧F`)**: System-wide floating `NSPanel` and Menu Bar companion fusing Spotlight `MDQuery`, APFS fast scan, `PDFKit`, `Vision` OCR, SQLite FTS5, and on-device `NLEmbedding` semantic search with live snippet & thumbnail previews and `Send to Open Dialog`.
- **5 Native Color Themes**: Strata, Graphite, Indigo Studio, Amber Signal, and Emerald APFS.

---

## Contributing & License

Contributions are welcome! Please read [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).

Released under the [MIT License](LICENSE).
