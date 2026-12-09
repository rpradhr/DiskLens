# CLI Reference

All subcommands are exposed through the `disklens` executable:

```bash
swift build -c release --product disklens
./.build/release/disklens <subcommand> [options]
```

Global flags supported by most subcommands:
- `--json` — Emit machine-readable pretty-printed JSON.
- `--rules <path>` — Override path to rules JSON (defaults to `./rules/v1-registry.json`, bundle resources, or embedded rules).
- `--db-path <path>` — Override SQLite history database path (defaults to `~/Library/Application Support/DiskLens/history.sqlite`).

---

## `scan`

Scan a directory tree with APFS physical/logical accounting and rule matching.

```bash
disklens scan [path] [--depth N] [--no-record] [--json] [--db-path P] [--rules P]
```

- `path`: Directory to scan (default: `~`).
- `--depth N`: Maximum tree depth returned in output (default: `5`). Totals and rule matches still aggregate across the full tree.
- `--no-record`: Skip writing a snapshot to `history.sqlite`.

**Example:**
```bash
./.build/release/disklens scan ~/Library/Caches --no-record
./.build/release/disklens scan ~ --depth 4 --json > scan.json
```

---

## `find`

Instant file search across Spotlight (`MDQuery`) with fast APFS fallback, inline filters (`kind:`, `ext:`, `>10MB`), and deterministic ranking.

```bash
disklens find <query...> [--scope P] [--limit N] [--json]
```

- `query`: Search terms and optional inline filters (`kind:pdf|image|video|audio|doc|code|archive|app`, `ext:swift`, `>10MB`).
- `--scope P`: Limit search to a directory subtree.
- `--limit N`: Maximum results returned (default: `40`).

**Example:**
```bash
./.build/release/disklens find "kind:pdf invoice >1MB"
./.build/release/disklens find "Package.swift" --scope ~/Projects --json
```

---

## `dupes` (alias: `duplicates`)

Find true duplicate files using the 3-stage `SHA256` pipeline and APFS CoW clone detection.

```bash
disklens dupes [path] [--min-size B] [--max-groups N] [--include-bundles] [--json]
```

- `path`: Root directory to inspect (default: `~`).
- `--min-size B`: Minimum logical file size in bytes (default: `4096`).
- `--max-groups N`: Maximum duplicate groups returned, sorted by reclaimable bytes (default: `200`).
- `--include-bundles`: Descend into `.app`, `.framework`, `.kext`, and `.xpc` bundles (skipped by default).

**Example:**
```bash
./.build/release/disklens dupes ~/Downloads --min-size 1048576
./.build/release/disklens dupes ~ --min-size 10485760 --json
```

---

## `diff`

Compare the latest scan snapshot against a historical baseline.

```bash
disklens diff [path] [--window 24h|7d|30d|90d] [--json] [--db-path P]
```

- `--window`: Lookback window (`24h`, `7d`, `30d`, `90d`; default: `7d`).

**Example:**
```bash
./.build/release/disklens diff ~ --window 7d
```

---

## `clean`

Match semantic cleanup rules and either preview a dry run or execute Trash-first cleanup.

```bash
disklens clean [path] [--dry-run | --apply] [--skip-trash --confirm-permanent] [--category C] [--json]
```

- `--dry-run` *(default when `--apply` is omitted)*: Validate actions through `SafetyGuard` and print CLI equivalents.
- `--apply`: Execute approved actions (moves to macOS Trash, or evicts cloud-only paths).
- `--skip-trash --confirm-permanent`: Permanently delete instead of moving to Trash (both flags required).
- `--category C`: Filter by `developer`, `ai`, `containers`, `macos`, or `cloud`.

**Example:**
```bash
./.build/release/disklens clean ~ --dry-run --category developer
```

---

## `snapshots`

List or purge local APFS Time Machine snapshots (`tmutil`).

```bash
disklens snapshots [--purge <date>] [--dry-run | --apply] [--json]
```

**Example:**
```bash
./.build/release/disklens snapshots
./.build/release/disklens snapshots --purge 2026-12-08-102030 --dry-run
```

---

## `orphans`

Scan installed `.app` bundles and detect orphaned leftover support/cache/container folders in `~/Library`.

```bash
disklens orphans [--apps-dir D] [--library-dir D] [--json]
```

---

## `rules`

List all rules loaded from the semantic registry.

```bash
disklens rules [--rules P] [--json]
```

---

## `serve`

Start the local HTTP/1.1 API server and optionally serve the built React Web UI.

```bash
disklens serve [--host 127.0.0.1] [--port 7420] [--root P] [--static web/dist] [--apps-dir D] [--library-dir D]
```

---

## `find`

Hybrid instant search fusing Spotlight `MDQuery`, APFS fast scan fallback, SQLite FTS5, and on-device `NLEmbedding` semantic search.

```bash
disklens find <query> [--scope P] [--limit N] [--index-db P] [--json]
```

Supports inline filters: `kind:pdf|image|video|audio|doc|code|archive|app`, `ext:swift`, `>10MB`, and `mode:semantic` (or `~query`).

---

## `index`

Incrementally extract text from PDFs (`PDFKit`), images/screenshots (`Vision` OCR), and text/code into SQLite FTS5 + 512-dim `NLEmbedding` vectors.

```bash
disklens index [path] [--no-ocr] [--max-files N] [--index-db P] [--json]
```

If `[path]` is omitted, indexes `~/Documents`, `~/Desktop`, and `~/Downloads`.
