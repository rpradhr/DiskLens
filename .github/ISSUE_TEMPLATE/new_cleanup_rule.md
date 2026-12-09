---
name: New Cleanup Rule
about: Propose a new developer, AI, container, or macOS cache rule for rules/v1-registry.json
title: '[Rule] '
labels: rule-registry
---

## Rule Details
- **Rule ID**: (e.g. `deno-cache`)
- **Display Name**: (e.g. `Deno Module Cache`)
- **Category**: `developer` | `ai` | `containers` | `macos` | `cloud`
- **Safety Tier**: `regenerable_cache` | `safe_to_purge` | `evict_local_only` | `user_data_caution`
- **Path Pattern(s)**: (e.g. `~/Library/Caches/deno`)
- **Rebuilds Automatically**: `true` | `false`
- **CLI Hint**: (optional, e.g. `rm -rf ~/Library/Caches/deno`)

## Plain-English Reason
Explain clearly what lives in this directory and why it is safe (or requires caution) to remove.
