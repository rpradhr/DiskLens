import { describe, expect, it } from 'vitest';
import { formatBytes, formatPercent, formatRelativeAge, getAgeBucket, safetyTierLabel } from '../lib/format';

describe('format utilities', () => {
  it('formats decimal bytes cleanly', () => {
    expect(formatBytes(0)).toBe('0 B');
    expect(formatBytes(512)).toBe('512 B');
    expect(formatBytes(1500)).toBe('1.5 KB');
    expect(formatBytes(2_500_000_000)).toBe('2.5 GB');
  });

  it('formats percentages safely', () => {
    expect(formatPercent(25, 100)).toBe('25.0%');
    expect(formatPercent(1, 5000)).toBe('<0.1%');
    expect(formatPercent(10, 0)).toBe('0%');
  });

  it('computes age buckets and relative ages', () => {
    const now = 1_700_000_000;
    expect(getAgeBucket(now - 2 * 86400, now)).toBe('recent');
    expect(getAgeBucket(now - 15 * 86400, now)).toBe('month');
    expect(getAgeBucket(now - 45 * 86400, now)).toBe('quarter');
    expect(getAgeBucket(now - 120 * 86400, now)).toBe('stale');
    expect(formatRelativeAge(now - 5 * 86400, now)).toBe('5d ago');
  });

  it('maps safety tiers to plain English labels', () => {
    expect(safetyTierLabel('regenerable_cache')).toBe('Regenerable cache');
    expect(safetyTierLabel('evict_local_only')).toBe('Evict local copy only');
  });
});
