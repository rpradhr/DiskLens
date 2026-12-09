import type { SafetyTier } from '../types';

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes === 0) return '0 B';
  const sign = bytes < 0 ? '-' : '';
  const abs = Math.abs(bytes);
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  let value = abs;
  let idx = 0;
  while (value >= 1000 && idx < units.length - 1) {
    value /= 1000;
    idx += 1;
  }
  const formatted = idx === 0 ? `${Math.round(value)}` : value >= 100 ? value.toFixed(0) : value.toFixed(1);
  return `${sign}${formatted} ${units[idx]}`;
}

export function formatPercent(part: number, total: number): string {
  if (total <= 0) return '0%';
  const pct = (part / total) * 100;
  if (pct > 0 && pct < 0.1) return '<0.1%';
  return `${pct.toFixed(1)}%`;
}

export function formatRelativeAge(epochSeconds?: number | null, nowSeconds: number = Date.now() / 1000): string {
  if (!epochSeconds || epochSeconds <= 0) return 'Unknown';
  const diff = Math.max(0, nowSeconds - epochSeconds);
  const days = Math.floor(diff / 86400);
  if (days === 0) {
    const hours = Math.floor(diff / 3600);
    if (hours === 0) return 'Just now';
    return `${hours}h ago`;
  }
  if (days < 30) return `${days}d ago`;
  const months = Math.floor(days / 30);
  if (months < 12) return `${months}mo ago`;
  const years = Math.floor(days / 365);
  return `${years}y ago`;
}

export type AgeBucket = 'recent' | 'month' | 'quarter' | 'stale';

export function getAgeBucket(epochSeconds?: number | null, nowSeconds: number = Date.now() / 1000): AgeBucket {
  if (!epochSeconds || epochSeconds <= 0) return 'month';
  const days = (nowSeconds - epochSeconds) / 86400;
  if (days < 7) return 'recent';
  if (days < 30) return 'month';
  if (days < 90) return 'quarter';
  return 'stale';
}

export function safetyTierLabel(tier?: SafetyTier | null): string {
  switch (tier) {
    case 'regenerable_cache':
      return 'Regenerable cache';
    case 'safe_to_purge':
      return 'Safe to purge';
    case 'evict_local_only':
      return 'Evict local copy only';
    case 'user_data_caution':
      return 'User data, review first';
    default:
      return 'Standard folder';
  }
}
