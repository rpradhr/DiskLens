# Native macOS App Guide (`DiskLens.app`)

`DiskLensApp` is a native SwiftUI + AppKit macOS desktop application (macOS 14 Sonoma and later) that calls `DiskLensCore` directly in-process—no background HTTP server or browser tab required.

---

## 1. Building & Launching

```bash
bash scripts/build-app.sh
open dist/DiskLens.app
```

`scripts/build-app.sh` performs four steps:
1. Compiles `DiskLensApp` in release mode (`swift build -c release --product DiskLensApp`).
2. Generates a multi-resolution `AppIcon.icns` using CoreGraphics/AppKit + `iconutil`.
3. Assembles `dist/DiskLens.app` with `Info.plist` (`com.disklens.app`, `LSMinimumSystemVersion: 14.0`, `NSHighResolutionCapable: true`) and bundles `rules/v1-registry.json`.
4. Ad-hoc signs the bundle with `codesign --force --deep --sign -` and runs `codesign --verify`.

To install into your Applications folder:

```bash
cp -R dist/DiskLens.app /Applications/
```

---

## 2. Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌥Space` | Toggle floating **Quick Find** launcher globally from any app |
| `⌘⇧F` | Toggle floating **Quick Find** launcher (`NSPanel`) |
| `↑` / `↓` / `↵` | Navigate Quick Find results and open selected item |
| `Esc` | Dismiss floating Quick Find launcher |
| `⌘O` | Open folder picker (`NSOpenPanel`) |
| `⌘R` | Rescan current folder |
| `⌘⇧F` | Toggle floating **Quick Find** launcher (`NSPanel`) |
| `⌘D` | Switch to **Duplicates** and run duplicate scan |
| `⌘K` | Open **Collector Basket** sheet |

---

## 3. Views & Features

- **Space Map**: Switch between native SwiftUI `Canvas` **Sunburst** (with 5 selectable color themes: Strata, Graphite, Indigo Studio, Amber Signal, Emerald APFS), **Age-Coded Treemap** (`<7d`, `7–30d`, `30–90d`, `>90d`), and **Folder Browser** with native `NSWorkspace` file icons.
- **Quick Find (`⌥Space` / `⌘⇧F`)**: System-wide floating `NSPanel` and Menu Bar companion that fuses Spotlight `MDQuery`, APFS fast scan, `PDFKit` text extraction, `Vision` OCR on images/scanned PDFs, SQLite FTS5 full-text search, and on-device `NLEmbedding` semantic search — complete with live snippet & thumbnail previews and **Send to Open Dialog**.
- **Duplicates**: Choose minimum file size (`4 KB` to `100 MB`), inspect SHA-256 duplicate groups, see `Suggested Keep` and `APFS Clone (0 B)` badges, and click **Stage All Redundant** to queue safe copies into Trash.
- **Smart Categories**: Filter detected developer, AI, container, macOS, and cloud footprints with plain-English explanations.
- **Growth Diff**: Compare directory growth over `24h`, `7d`, `30d`, or `90d` using local SQLite snapshots.
- **Apps & Orphans**: Inspect installed `.app` bundles alongside their `~/Library` artifacts and stage orphaned leftovers.
- **Collector Basket**: Review dry-run validation, SIP/cloud blocks, and execute Trash-first cleanup.

---

## 4. Permissions & Troubleshooting

- **Protected Folders (`~/Library/Mail`, `~/Library/Messages`, etc.)**: macOS TCC restricts access by default. DiskLens safely counts inaccessible paths in `restrictedPathsCount` without crashing. If you want DiskLens to measure those folders, grant **Full Disk Access** to `DiskLens.app` in **System Settings → Privacy & Security → Full Disk Access**.
- **Gatekeeper Prompt on First Launch**: Because `dist/DiskLens.app` is ad-hoc signed for local builds, if macOS shows an unidentified developer prompt after moving it, right-click `DiskLens.app` → **Open** once.
