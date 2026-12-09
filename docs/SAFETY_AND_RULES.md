# Safety Architecture & Cleanup Rules

DiskLens is built around **explainable, reversible cleanup**. Every detected cache, duplicate, or orphan is paired with a plain-English reason and guarded by `SafetyGuard`.

---

## 1. Safety Tiers

| Tier (`safetyTier`) | Label | Meaning |
|---|---|---|
| `regenerable_cache` | **Regenerable Cache** | Pure build/package/browser caches (e.g., Xcode `DerivedData`, `npm`, `uv`, `pip`, `Homebrew`). Tools rebuild them automatically on demand. |
| `safe_to_purge` | **Safe to Purge** | Downloaded models, old simulator runtimes, or verified duplicate copies that can be re-downloaded if needed. |
| `evict_local_only` | **Evict Local Copy Only** | Cloud-synced folders (`iCloud Drive`, `Google Drive`, `Dropbox`, `OneDrive`). Raw deletion/trashing is **blocked**; DiskLens only allows evicting the local copy so cloud files stay intact. |
| `user_data_caution` | **User Data - Caution** | Artifacts that may contain user work or releases (e.g., `Xcode Archives`, `Downloads`, `Docker` VM disks). Requires explicit user review. |

---

## 2. Hardcoded Safeguards (`SafetyGuard.swift`)

1. **SIP & Restricted Path Guard**:
   - Blocks `/`, `/System`, `/usr` (allows `/usr/local`), `/bin`, `/sbin`, `/Library/Apple`, `/private/var/db`, `/Volumes`.
   - Checks `st_flags & SF_RESTRICTED` (`0x00080000`) via `lstat`.
2. **Cloud-Sync Ancestor Guard**:
   - Walks up to 8 parent directories on any target path; if any ancestor matches an `evictOnly` rule, `.trash` and `.delete` actions are rejected.
3. **Trash-First Collector**:
   - Defaults to `FileManager.trashItem` (reversible via macOS Trash).
   - Permanent deletion (`skipTrash: true`) is rejected unless `confirmPermanentDelete: true` is explicitly passed.

---

## 3. Rule Registry (`rules/v1-registry.json`)

The v1 registry (`1.0.0`) ships **30 rules** across **5 categories**:
- `developer` (16 rules): Xcode DerivedData, CoreSimulator, Archives, DeviceSupport, Homebrew, npm, pnpm, Yarn, pip, uv, Cargo, CocoaPods, Gradle, Maven, SwiftPM, Playwright
- `ai` (5 rules): Ollama models, Hugging Face Hub cache, LM Studio models, Cursor/VS Code caches, Codex/Claude caches
- `cloud` (4 rules): iCloud Drive (`Mobile Documents`), Google Drive (`DriveFS`), Dropbox, OneDrive
- `macos` (3 rules): User Caches, User Logs, Mail/Messages attachments (`user_data_caution`)
- `containers` (2 rules): Docker Desktop VM (`Docker.raw`), OrbStack

### Rule Schema

```json
{
  "id": "uv-cache",
  "name": "uv Python Package Cache",
  "category": "developer",
  "safetyTier": "regenerable_cache",
  "pathPatterns": ["~/.cache/uv", ".cache/uv"],
  "plainEnglishReason": "Cached Python wheels and archives managed by uv. Safe to clear; uv re-downloads packages automatically.",
  "rebuildsAutomatically": true,
  "evictOnly": false,
  "cliHint": "uv cache clean"
}
```

### Pattern Rules
- `~/...` expands against `FileManager.default.homeDirectoryForCurrentUser.path` and also supports relative suffix matching inside sandboxed test roots.
- Trailing `*` matches a single directory prefix/component.
- Always run `swift test` after editing `rules/v1-registry.json` to verify JSON decoding and `RuleRegistryTests`.
