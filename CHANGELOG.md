# Changelog

All notable changes to **DiskLens** are documented in this file.

## [1.6.0] — 2026-12-12

### Added
- **Calm 2-Column + Visual Filmstrip UX (`SpaceMapView`, `ContentView`)**: Replaced the cramped 3-column layout with a `244pt` Connected Drives + Workspace sidebar, a spacious Hero Centerpiece (Sunburst + Calm Inspector), and a bottom horizontal Visual Filmstrip with 1-click staging.
- **7 Curated Light & Dark Themes (`Theme.swift`)**: Added `Kyoto Moss & Warm Stone`, `Google Editorial`, `Swiss True-Black & Signal Vermilion`, `Cosmic Orange`, `Ocean Cobalt`, `Doomsday`, and `Slate` with full surface, border, and contrast tokens.

### Fixed
- **Consistent Dark & Light Theme Rendering Across macOS**: Bridged `NSWindow` titlebar color and `NSApp.appearance` to the active theme (`WindowThemeBridge`), eliminated stock gray `List` backgrounds (`.scrollContentBackground(.hidden)` + theme surfaces) across Space Map, Quick Find, Duplicates, Smart Categories, Growth Diff, Apps & Orphans, Pulse cards, Collector Sheet, and the floating Quick Find panel, and unified the `disklens.web.app` dark palette.

## [1.2.0] — 2026-12-09

### Added
- **On-Device Semantic & OCR File Search (`DocumentTextExtractor`, `SemanticIndexStore`)**: Indexes PDFs (`PDFKit` + scanned PDF fallback), images/screenshots (`Vision` `VNRecognizeTextRequest` OCR), and text/code into SQLite FTS5 (`porter unicode61`) with 512-dim `NLEmbedding` sentence vectors and `Accelerate`/`vDSP` cosine similarity.
- **Hybrid `QuickFindEngine` Fusion**: Combines Spotlight `MDQuery`, `FastFileSystem` fallback, FTS5 BM25, and semantic vector scoring (`mode:semantic` / `~query`), returning matched context snippets.
- **Global `⌥Space` Hotkey & Menu Bar Companion**: System-wide Carbon `RegisterEventHotKey` launcher, `MenuBarExtra` status item, keyboard navigation (`↑`/`↓`/`↵`/`Esc`), live PDF/image thumbnail previews, and 5 macOS color themes (`Strata`, `Graphite`, `Indigo Studio`, `Amber Signal`, `Emerald APFS`).
- **CLI & API Indexing**: Added `disklens index [path] [--no-ocr] [--max-files N] [--index-db P] [--json]`, `GET /api/index/status`, and `POST /api/index`.

## [1.1.0] — 2026-12-09

### Added
- **Native macOS SwiftUI App (`DiskLens.app`)**: Full desktop UI (`Sources/DiskLensApp/`) with `NavigationSplitView`, native `Canvas` Sunburst and Age-Coded Treemap, Folder Browser, Inspector sidebar, Duplicate Finder, Smart Categories, Growth Diff, Apps & Orphans, and Trash-first Collector sheet.
- **App Bundle Builder (`scripts/build-app.sh`)**: Builds release binary, generates `AppIcon.icns`, packages `dist/DiskLens.app`, and ad-hoc signs with `codesign`.
- **3-Stage APFS-Aware Duplicate Finder (`DuplicateFinder.swift`)**: Size grouping → parallel 16 KB partial `CryptoKit.SHA256` → streaming 64 KB `SHA256` + `F_LOG2PHYS_EXT` clone detection, wired into CLI (`disklens dupes`), HTTP API (`POST /api/duplicates`), Web UI (`DuplicatesView.tsx`), and native app.
- **Extensive Documentation & CI**: Added `docs/` suite, `CONTRIBUTING.md`, `SECURITY.md`, `LICENSE`, `.github/workflows/ci.yml`, issue/PR templates, and SVG brand assets.

### Changed (Performance)
- **Fast APFS Directory Enumeration (`FastFileSystem.swift`)**: Replaced per-entry `readdir` + `lstat` with 64 KB `getattrlistbulk` kernel batches (`loadUnaligned`-safe), skipping `SF_DATALESS` cloud placeholders.
- **Lazy Size-Gated Clone Dedupe (`APFSScanner.swift`)**: Only invokes `F_LOG2PHYS_EXT` when a second file shares `(dev, physicalBytes)` or size `>= 16 MB`, cutting syscalls dramatically (~2.5× faster scans).
- **Precompiled `RuleRegistry`**: Replaced per-file `URL` normalization and linear rule loops with O(1) `exactPaths` and `suffixesByLastComponent` lookups.
- **Parallel `AppUninstaller`**: Single-pass `~/Library` indexing + `DispatchQueue.concurrentPerform` physical byte measurement (**~11.8× faster** `orphans` scan).

## [1.0.0] — 2026-12-08

### Added
- Initial release of `DiskLensCore`, `disklens` CLI, `HTTPServer`, `rules/v1-registry.json` (30 rules), SQLite3 `HistoryStore`, and React/Vite Web UI.
