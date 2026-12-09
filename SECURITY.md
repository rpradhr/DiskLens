# Security Policy

## Local-Only & Zero-Telemetry Guarantee

DiskLens is designed to run **100% locally** on your Mac:

- **No outbound network telemetry, analytics, or crash uploads.**
- The local HTTP server (`disklens serve`) binds to `127.0.0.1` by default. Avoid `--host 0.0.0.0` on untrusted or public networks.
- Growth snapshots are stored locally in `~/Library/Application Support/DiskLens/history.sqlite`.

## Built-In Filesystem Safeguards

- **SIP & Restricted Path Guard (`SafetyGuard`)**: Blocks destructive actions against `/System`, `/usr` (except `/usr/local`), `/bin`, `/sbin`, `/Library/Apple`, `/private/var/db`, `/Volumes`, and any file/directory with `SF_RESTRICTED`.
- **Cloud-Sync Protection**: Files and folders under iCloud Drive, Google Drive, Dropbox, and OneDrive are blocked from raw deletion or Trashing and steered to `Evict Local Copy` (`brctl` / `evictUbiquitousItem`).
- **Trash-First Collector**: All cleanup actions default to `FileManager.trashItem` (reversible). Permanent deletion requires both `skipTrash: true` and `confirmPermanentDelete: true`.

## Reporting a Vulnerability

If you discover a security issue (such as a `SafetyGuard` bypass, path traversal in `HTTPServer`, or unsafe symlink handling), please **do not** open a public issue with exploit details. Instead, open a private security advisory on GitHub or contact the repository maintainers directly with reproduction steps.
