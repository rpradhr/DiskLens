# HTTP API Reference

When started with `disklens serve --port 7420 --static web/dist`, `LocalHTTPServer` exposes a local JSON REST API (default bind: `127.0.0.1:7420`).

---

## Health & Configuration

### `GET /api/health`
Returns `{"status":"ok"}`.

### `GET /api/config`
Returns `{ "defaultRoot": string, "dbPath": string, "version": string }`.

### `GET /api/volume`
Returns `HiddenSpaceInfo` for `/` (total, available, used, purgeable bytes, and local Time Machine snapshots).

### `GET /api/rules`
Returns `RuleDefinition[]` from the active `RuleRegistry`.

---

## Scanning & Duplicates

### `POST /api/scan`
Runs `APFSScanner.scan`, optionally records a snapshot in `HistoryStore`, caches the result, and returns `ScanResult`.

**Request Body (optional JSON):**
```json
{
  "path": "/Users/alex",
  "maxDepth": 6,
  "recordHistory": true
}
```

### `GET /api/scan/latest`
Returns the cached `ScanResult`, or triggers an initial scan of `defaultRoot` if none is cached.

### `POST /api/find`
Runs `QuickFindEngine.search` across Spotlight (`MDQuery`) with fast APFS fallback and returns `QuickFindReport`.

```json
{
  "query": "kind:pdf invoice >1MB",
  "scopePath": "/Users/alex/Downloads",
  "limit": 50
}
```

### `POST /api/duplicates`
Runs `DuplicateFinder.findDuplicates` and returns `DuplicateScanReport`.

**Request Body (optional JSON):**
```json
{
  "path": "/Users/alex/Downloads",
  "minSizeBytes": 1048576,
  "maxGroups": 300,
  "skipAppBundles": true
}
```

**Example:**
```bash
curl -s -X POST http://127.0.0.1:7420/api/duplicates \
  -H 'Content-Type: application/json' \
  -d '{"path":"/Users/alex/Library/Caches","minSizeBytes":1048576}' | jq '.totalReclaimableBytes'
```

---

## Growth Diff, Categories & Apps

### `GET /api/diff?window=7d&root=/Users/alex`
Returns `GrowthDiffReport` (`window`: `24h` | `7d` | `30d` | `90d`).

### `GET /api/categories`
Returns `RuleMatch[]` from the latest scan (or runs a scan if none is cached).

### `GET /api/apps`
Returns `AppsAndOrphansReport` (`apps` and `orphans` arrays).

---

## Collector & System Actions

### `POST /api/collector/dry-run`
Validates staged actions through `SafetyGuard` and returns `DryRunReport` (`approvedActions`, `blockedActions`, `totalEstimatedBytes`, `cliCommands`).

```json
{
  "actions": [
    {
      "kind": "trash",
      "path": "/Users/alex/.npm",
      "label": "npm Package Cache",
      "estimatedBytes": 1200000000,
      "safetyTier": "regenerable_cache"
    }
  ],
  "skipTrash": false
}
```

### `POST /api/collector/execute`
Executes approved actions and returns `CleanupExecutionResult`.
- If `skipTrash` is `true`, `confirmPermanentDelete` **must** also be `true` or execution is refused.

### `POST /api/snapshots/purge`
Purges a Time Machine local snapshot (`{ "dateString": "2026-12-08-102030", "dryRun": true }`).

### `POST /api/system/reveal` & `POST /api/system/quicklook`
Reveals a path in Finder (`open -R`) or opens macOS Quick Look (`qlmanage -p`) for `{ "path": "..." }`.

---

## Semantic & OCR Index

### `GET /api/index/status`
Returns `SemanticIndexStats` (`dbPath`, `indexedFileCount`, `ocrFileCount`, `vectorCount`, `totalIndexedBytes`, `lastIndexedAt`, `indexedRoots`).

### `POST /api/index`
Incrementally indexes a folder (`PDFKit` + `Vision` OCR + SQLite FTS5 + `NLEmbedding` vectors) and returns `SemanticIndexProgress`.

```json
{
  "path": "/Users/alex/Documents",
  "enableOCR": true,
  "maxFiles": 4000
}
```
