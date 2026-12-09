# PRD: DiskLens — Explainable macOS Storage Intelligence

## 1. Summary

**Bottom line:** DiskLens is an APFS-native macOS disk analyzer and safe cleanup utility that pairs instant visual space mapping with plain-English safety guidance, modern developer and cloud-cache cleanup, and historical disk-growth diffs. It closes the gap between visualizers that leave users guessing what is safe to delete and opaque subscription cleaners that power users distrust.

---

## 2. Contacts

| Role | Owner | Scope & Responsibilities |
| :--- | :--- | :--- |
| Product Owner | `@rpradhr` | Product vision, scope, distribution, community GTM |
| Engineering Lead (Core / APFS) | TBD (Staff macOS / Swift Systems Eng) | High-speed scanner, APFS clone & snapshot accounting, privileged helper, CLI |
| Engineering Lead (App / UI) | TBD (Senior SwiftUI Eng) | Native macOS app, Sunburst/Treemap/Column views, staging basket, cloud OAuth |
| Product Designer | TBD (macOS Systems Designer) | Visual hierarchy, safety badge system, onboarding & Full Disk Access flow |
| Security & Privacy Reviewer | TBD (AppSec) | Code signing, notarization, privileged helper hardening, rule-registry safety |

---

## 3. Background

Mac users routinely run out of internal storage even on 512 GB and 1 TB laptops, then hit a wall when diagnosing where the space went. Existing solutions force an uncomfortable tradeoff:

* **Built-in macOS Storage Settings** hides gigabytes of caches, containers, simulators, and snapshots inside an opaque "System Data" bucket with no folder-level drilldown.
* **Pure visualizers** (DaisyDisk, GrandPerspective, SquirrelDisk, OmniDiskSweeper) locate large directories quickly, yet stop at raw paths inside `~/Library`, leaving the user to research whether deleting a folder will break an app or regenerate overnight.
* **All-in-one suites** (CleanMyMac 5, Sensei) bundle automated cleanup with antivirus, RAM boosters, and recurring annual subscriptions that technical and prosumer buyers actively resist.
* **Open-source utilities** (`dua-cli`, Mole, Pearcleaner, OnyX) solve individual pain points well, yet require juggling four disconnected tools with inconsistent safety models.

### Why Now
Four recent shifts make this product timely and defensible:

1. **Explosive local AI and dev bloat:** Local LLM weights (Ollama, LM Studio, Hugging Face), AI coding IDE indices (Cursor, Claude Code), Docker/OrbStack VM images, and Xcode simulators routinely consume 50 to 200 GB on modern Macs and grow unpredictably.
2. **APFS complexity has outgrown legacy tools:** Apple File System (APFS) Copy-on-Write clones, sparse files, and hourly local Time Machine snapshots cause naive POSIX scanners to double-count usage or show zero recovered space after deleting large files.
3. **Cloud-sync storage confusion:** Users frequently delete locally cached iCloud Drive, Google Drive, or Dropbox files to free SSD space, unintentionally deleting their cloud copies instead of evicting local caches.
4. **Subscription fatigue on macOS:** Growing backlash against high-priced subscription cleaners has created strong organic demand for a craft-grade, transparent, free utility distributed directly outside Apple's restrictive Mac App Store sandbox.

---

## 4. Objective

Build the default storage intelligence utility for Apple Silicon Macs: one fast, trustworthy tool that explains *what* is using space, *when* it grew, and *how* to reclaim it without breaking apps or losing cloud data.

### Strategic Alignment
* Maximize organic adoption and community trust by shipping the full capability set free with zero paywall, zero nagging upsells, and zero telemetry.
* Validate retention and workflow pull across developers and prosumers before evaluating any future monetization model.

### Key Results (First 6 Months Post-v1.0)

| Metric | Target | Measurement Method |
| :--- | :--- | :--- |
| Monthly Active Scans | 25,000 MAU | Opt-in anonymous update/ping telemetry (strictly zero file paths or user data) |
| First-Session Value | >= 75% of new users complete a full scan and reclaim >= 5 GB within first 10 minutes | Local opt-in funnel event or in-app survey cohort |
| Community Adoption | >= 3,000 GitHub stars and >= 25 external rule-registry PRs | GitHub repository & Homebrew Cask install stats |
| Safety Reliability | 0 confirmed P0 user data-loss incidents caused by automated rules | GitHub issue tracker, support inbox, and crash/audit logs |
| Scan Speed (1 TB NVMe) | <= 15 seconds median for warm/standard local SSD scan | Automated benchmark suite on M1/M2/M3/M4 test rigs |
| User Retention | >= 60% 90-day repeat-scan retention among active users | Opt-in update check & repeat scan cadence |

---

## 5. Market Segments

Markets here are defined by storage jobs and pain points rather than demographics.

| Segment | Core Job to Be Done | Primary Pain Points | Key Constraints |
| :--- | :--- | :--- | :--- |
| **Developers & AI Builders** *(Primary Wedge)* | Keep 512 GB to 2 TB Apple Silicon MacBooks clear of silent build, container, and model bloat without breaking local environments. | Xcode DerivedData, Docker raw images, Homebrew/npm/uv caches, Ollama/Hugging Face weights, and AI IDE caches eat 100+ GB overnight; terminal tools lack visual triage and safety context. | Zero tolerance for opaque cleaners, background bloat, telemetry, or annual subscriptions; expects a Homebrew install and scriptable CLI. |
| **Prosumer & Creative Mac Users** *(Broad Adoption)* | Understand opaque "System Data," reclaim purgeable space, and clear cloud-synced media safely before deadlines. | macOS Storage Settings shows 120 GB of unexplainable System Data; fear of deleting cloud files instead of evicting local copies; Mac App Store sandbox cripples tools they paid for. | Needs plain-English safety labels, Trash-first reversibility, and visual simplicity comparable to DaisyDisk. |
| **Multi-Device / Cloud-Heavy Knowledge Workers** *(Expansion)* | Reclaim both local Mac SSD space and bloated Google Drive, Dropbox, or OneDrive quotas from one interface. | Cloud web UIs hide folder sizes; syncing full drives locally to inspect them defeats the purpose. | Requires secure OAuth read/delete flows and explicit distinction between local cache eviction and permanent cloud deletion. |

---

## 6. Value Propositions

### Customer Gains & Pain Relievers
* **Instant clarity on "what changed":** Lightweight daily directory-size diffs pinpoint sudden overnight storage spikes in seconds, removing the need to hunt through hundreds of gigabytes of static files.
* **Zero-anxiety cleanup:** Plain-English safety badges, dry-run previews, and a Trash-first staging basket eliminate the guesswork of deleting unfamiliar paths in `~/Library`.
* **True APFS accounting:** Clone deduplication and direct local snapshot purging reconcile the gap between reported folder sizes and actual free SSD space.
* **Safe cloud eviction:** One-click local cache eviction frees SSD space while preserving files safely in iCloud Drive, Google Drive, Dropbox, or OneDrive.

### Competitive Value Curve

Scale: 1 (Weak / Absent) to 5 (Best-in-Class)

| Value Dimension | DiskLens (Target) | DaisyDisk (Standalone) | CleanMyMac 5 | SquirrelDisk / GrandPerspective | `dua-cli` + Mole | macOS Storage Settings |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| Spatial Visual Polish | **5** | 5 | 4 | 3 | 1 | 2 |
| APFS Clone & Snapshot Accuracy | **5** | 4 | 3 | 2 | 4 | 2 |
| Plain-English "Safe to Clean" Guidance | **5** | 2 | 4 | 1 | 4 | 2 |
| Dev & Local AI Bloat Coverage | **5** | 1 | 2 | 1 | 5 | 1 |
| Cloud Quota Audit + Local Eviction | **5** | 4 | 2 | 3 | 1 | 2 |
| Disk Growth Diff ("What Changed") | **5** | 1 | 1 | 1 | 1 | 1 |
| Pricing Fairness & Low Bloat | **5** | 5 | 1 | 5 | 5 | 5 |

---

## 7. Solution

### 7.1 UX & Core User Journeys

```mermaid
flowchart LR
    A["Launch App / CLI"] --> B{"Choose Mode"}
    B --> C["Full Disk Scan (Sunburst / Treemap / Columns)"]
    B --> D["Growth Diff (Last 24h / 7d / 30d)"]
    B --> E["Cloud Quota Audit (OAuth)"]

    C --> F["Inspect Path + Safety Badge"]
    D --> F
    E --> F

    F --> G{"Recommended Action"}
    G --> H["Move to Collector (Trash-First)"]
    G --> I["Evict Local Copy (Keep Cloud)"]
    G --> J["Purge APFS Snapshot / Dev Cache"]

    H --> K["Review Total Savings + Dry-Run"]
    I --> K
    J --> K
    K --> L["Commit & Verify Reclaimed Space"]
```

#### CUJ 1: Diagnose a Sudden 30 GB Overnight Drop ("Why Is My Disk Full?")
* **Friction Today:** macOS pops up "Your disk is almost full," yet full-disk scanners show every large static folder (Photos, Movies, Applications) mixed together with whatever grew yesterday.
* **User Journey:**
  1. User opens DiskLens and selects the **Growth Diff** tab (`Last 7 Days`).
  2. DiskLens highlights the top 5 directories by net byte growth (e.g., `+22 GB` in local Time Machine snapshots, `+11 GB` in Xcode CoreSimulator, `+6 GB` in Cursor workspace storage).
  3. User clicks each item to inspect its safety badge, adds approved items to the Collector, and executes cleanup.
* **Outcome:** Root cause identified in under 30 seconds and space reclaimed without combing through unchanged user data.

#### CUJ 2: Reclaim Developer & Local AI Bloat Without Breaking Toolchains
* **Friction Today:** Developers know Docker, Xcode, Homebrew, and Ollama eat gigabytes, yet hesitate to run raw `rm -rf` commands that might destroy active containers, databases, or downloaded models they still need.
* **User Journey:**
  1. User switches to **Smart Categories** (or runs a dry-run cleanup from the CLI).
  2. DiskLens lists detected dev/AI footprints with explicit impact notes (e.g., *"Unused Xcode 16.1 Simulator Runtime - Safe to Purge"*, *"Ollama `llama3:70b` - Last accessed 64 days ago"*).
  3. User reviews the exact command/paths in dry-run preview and confirms batch cleanup.
* **Outcome:** 30 to 100+ GB reclaimed safely while active projects and databases stay intact.

#### CUJ 3: Free Local SSD Space Without Deleting Cloud Files
* **Friction Today:** Users spot a 40 GB Google Drive or iCloud Drive cache folder in a disk map and hit delete, accidentally trashing synced files across all devices.
* **User Journey:**
  1. DiskLens detects cloud-managed local directories and suppresses raw deletion by default.
  2. User clicks **"Evict Local Copy"** (for local space recovery) or opens the **Cloud Quota Audit** tab to inspect and delete remote cloud hogs directly.
* **Outcome:** Local SSD space is freed immediately with zero accidental cloud data loss.

---

### 7.2 Key Features

#### Scope Summary

| In Scope (v1.0) | Non-Goals (Explicitly Excluded) |
| :--- | :--- |
| Native Apple Silicon + Universal macOS app and companion CLI | Windows or Linux desktop GUI builds |
| APFS physical-block scanning, clone dedupe, local snapshot purge | Antivirus, malware scanning, or firewall suites |
| Switchable Sunburst, Treemap (with age heatmap), and Column views | Fake "RAM boosters," CPU optimizers, or fan controllers |
| Collector staging basket with Trash-first default + Skip-Trash option | Always-on nagging menu-bar upsell widgets |
| Open semantic rule registry for macOS, dev, and AI caches | Mac App Store sandboxed distribution as primary channel |
| Lightweight local directory-size history for 24h / 7d / 30d growth diffs | Cloud-hosted telemetry or uploading user directory trees |
| Orphaned app uninstaller and leftover file sweeper | Automated silent deletion without explicit user review |
| Local cloud-cache eviction (iCloud / File Provider) | Universal binary Lipo stripping (deferred to future release) |

#### P0: Key Features (Mandatory for v1.0)

* **P0.1 High-Speed APFS Scanning & Accounting**
  * The system shall scan a 1 TB Apple Silicon APFS volume in <= 15 seconds (median) without blocking UI responsiveness.
  * The system shall calculate true physical disk consumption by deduplicating APFS Copy-on-Write clones and hard links by default, while allowing users to toggle logical size view.
  * The system shall detect, itemize, and expose macOS "Hidden Space" (restricted directories, local Time Machine snapshots, sleep/swap images, and purgeable space) when granted Full Disk Access and optional administrator elevation.
  * Users shall be able to purge reclaimable local Time Machine snapshots directly from the app and CLI without dropping into `tmutil` manually.

* **P0.2 Multi-Mode Visual Exploration & Collector Basket**
  * Users shall be able to switch instantaneously between Sunburst, Treemap (with file-age color coding), and Sorted Miller Column views over the same scan result without rescanning.
  * Users shall be able to preview any selected file via macOS Quick Look (`Spacebar`) and reveal its location in Finder.
  * Users shall be able to stage files, folders, and cleanup actions into a persistent Collector basket showing cumulative reclaimable space before execution.
  * The system shall route file deletions to the macOS Trash by default and require explicit confirmation before enabling immediate permanent deletion ("Skip Trash").
  * The system shall not permit deletion of System Integrity Protection (SIP) protected OS files or active macOS system volumes.

* **P0.3 Semantic Safety Labels & Modern Bloat Cleanup**
  * The system shall classify known macOS, developer, and AI directories with plain-English safety tiers (*Regenerable Cache*, *Safe to Purge*, *Evict Local Copy Only*, *User Data - Caution*).
  * Users shall be able to inspect and clean specific developer and AI footprints - including Xcode DerivedData/Simulators, Docker/OrbStack images, Homebrew/npm/pip/uv/Cargo caches, local LLM model caches (Ollama, Hugging Face, LM Studio), and AI IDE caches - with last-accessed timestamps displayed per item.
  * The system shall display a dry-run summary listing exact paths and bytes affected before executing any automated cleanup rule.
  * The system shall not delete unsynced local files inside detected cloud-sync folders (iCloud Drive, Google Drive, Dropbox, OneDrive) via generic cleanup rules; it shall instead offer non-destructive local cache eviction where supported by macOS File Provider APIs.

* **P0.4 Disk Growth Diff Timeline**
  * The system shall store lightweight, local-only directory-size metadata snapshots (<= 5 MB total storage footprint across 90 days) after each scan or on an opt-in daily schedule.
  * Users shall be able to view a ranked "What Changed" diff across 24-hour, 7-day, and 30-day windows (up to 90 days of local history) showing net byte growth by directory.

* **P0.5 App Uninstaller & Orphaned File Sweeper**
  * Users shall be able to uninstall applications together with associated `~/Library` caches, preferences, containers, and LaunchAgents.
  * Users shall be able to scan for and remove orphaned support files left behind by previously deleted apps.

* **P0.6 Shared Native CLI**
  * Users shall be able to invoke the same scanning, growth-diff, and dry-run cleanup engine from Terminal with JSON output support for scripting.

#### P1: Fast-Follow Features (v1.5)
* **Direct Cloud Quota Audits:** OAuth-based remote scanning and deletion for Google Drive, Dropbox, OneDrive, and Box without local syncing.
* **Opt-In Growth Anomaly Alerts:** Silent macOS notification only when free space drops below a user-defined threshold or a single directory grows by >= 10 GB in 24 hours.
* **Trash-Watcher Sentinel:** Optional ultra-lightweight daemon that prompts to clean leftover `~/Library` files whenever a user drags an `.app` to Trash.
* **Remote SSH / External Server Scanning:** Scan mounted NAS or remote Linux/macOS hosts over SSH using the same visual UI.
* **Universal Binary Stripping (Lipo - Opt-In Labs, Future Release):** Optional removal of unused Intel (`x86_64`) slices strictly gated to verified unsigned or signature-safe apps to avoid breaking Hardened Runtime seals, Keychain/TCC permissions, or delta auto-updaters.

---

### 7.3 Technical Architecture & Distribution Constraints

* **Unified Native Swift Stack:** High-concurrency scanning (using `getattrlistbulk`), APFS block accounting, rule evaluation, `SMAppService` privileged helper, File Provider eviction, CLI binary, and SwiftUI interface all share a single native Swift codebase.
* **Direct Distribution First:** Distribute via notarized DMG (auto-updated via Sparkle) and Homebrew Cask. Bypassing the Mac App Store avoids sandbox blocks on Admin scanning, APFS snapshot purging, and developer cache inspection.
* **Privileged Helper Minimalism:** Use macOS's `SMAppService` helper strictly for read-only admin directory traversal and sanctioned snapshot purging; run all UI and user-space file operations unprivileged.
* **Open Cleanup Rule Registry:** Publish the semantic cleanup definitions (paths, safety badges, app signatures) in a versioned, public GitHub repository so developers can audit every rule, trust the app, and contribute signatures for new tools.
* **Privacy Invariant:** Zero directory names, file paths, or disk inventories ever leave the user's machine.

---

### 7.4 Assumptions & Validation Plan

| Assumption | Risk if Wrong | Cheapest Validation Test |
| :--- | :--- | :--- |
| Developers and prosumers will switch from DaisyDisk, Mole, or macOS Storage Settings to DiskLens for unified APFS visibility and Growth Diffs. | Users try once and revert to existing single-purpose tools. | Track repeat scans, GitHub stars, and Homebrew Cask installs across first 1,000 Hacker News and `r/macapps` users during Phase 2 Beta. |
| Directory-size growth diffs require minimal background overhead and deliver frequent repeat engagement. | Scheduled metadata snapshots wake drives or trigger user complaints about battery/CPU. | Benchmark energy impact (< 0.1% battery per daily delta scan using FSEvents) during private alpha; make background schedule strictly opt-in. |
| macOS File Provider eviction APIs work reliably across iCloud Drive, Google Drive, and Dropbox. | Inconsistent third-party File Provider behavior causes failed evictions or user confusion. | Prototype eviction matrix across macOS Sequoia/Tahoe with all 4 providers before committing cross-provider eviction to v1.0. |
| An open-source rule registry meaningfully differentiates DiskLens on trust vs. CleanMyMac. | Users ignore transparency and only compare marketing claims. | Track GitHub stars, community PRs, and conversion lift on technical channels (Hacker News, Reddit `r/macapps`, `r/MacOS`). |

---

## 8. Release Plan & Distribution

### Phased Rollout (Relative Timeframes)

| Phase | Timeframe | Scope & Exit Criteria |
| :--- | :--- | :--- |
| **Phase 1: Alpha / Core Engine** | Weeks 1 to 6 | Swift APFS scanner with clone deduplication, CLI (`scan` + `diff`), Sunburst + Column views, and Trash-first Collector. Exit: <= 15s scan on 1 TB SSD; 0 accounting discrepancies vs. `diskutil` > 2%. |
| **Phase 2: Private Beta (Dev Wedge)** | Weeks 7 to 12 | Add Treemap age view, Growth Diff timeline, open rule registry covering top 25 macOS/dev/AI bloat sources, APFS snapshot purge, and Pearcleaner-style orphan uninstaller. Exit: 500 beta testers; 0 P0 data-loss bugs; >= 70% first-session cleanup rate. |
| **Phase 3: Public v1.0 Launch** | Weeks 13 to 16 | Direct notarized DMG + Homebrew Cask launch and iCloud/File Provider local eviction. Launch across Hacker News, Product Hunt, and Mac power-user communities. |
| **Phase 4: v1.5+ Expansion** | Weeks 17 to 26 | Direct cloud-quota audits (via local File Provider inspection or BYO credentials), opt-in growth-anomaly alerts, Trash-Watcher Sentinel, remote SSH scanning, and optional signature-safe Lipo Labs mode. |

### Distribution & Licensing (Canonical)
* **100% Free, Zero Paywall:** Every capability in v1.0 ships free with no feature gating, license keys, or monetization mechanics. Monetization is explicitly deferred until adoption and repeat usage are proven.
* **Channels:** Direct notarized DMG (Sparkle auto-updates) and Homebrew Cask.

### Decisions Log
* **Locked - Core Language:** **Swift** (single native codebase across scanner core, CLI, `SMAppService`, File Provider APIs, and SwiftUI).
* **Locked - Monetization:** **Unmonetized / 100% Free** (no paywall or Pro tier at this stage).
* **Locked - Apple Silicon Lipo Binary Stripping:** Deferred to a future release (v1.5+ opt-in Labs) to eliminate code-signing, Keychain/TCC, and auto-updater breakage risk in v1.0.
* **Open - v1.0 Scope Cutline:** Confirm whether to keep all three views and Orphan Uninstaller in the 16-week v1.0 target or ship a tighter v1.0 wedge (Sunburst/Columns + Growth Diff + Top 15 Dev/AI cleaners + CLI).
