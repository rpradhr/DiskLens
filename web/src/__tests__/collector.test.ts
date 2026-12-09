import { describe, expect, it } from 'vitest';
import type { FileNode } from '../types';
import { actionFromNode, stageAction, totalStagedBytes, unstageAction } from '../lib/collector';

describe('collector staging logic', () => {
  it('deduplicates staged actions and sums bytes', () => {
    const a1 = { kind: 'trash' as const, path: '/tmp/a', label: 'A', estimatedBytes: 1000 };
    const a2 = { kind: 'trash' as const, path: '/tmp/b', label: 'B', estimatedBytes: 2500 };

    let list = stageAction([], a1);
    list = stageAction(list, a1); // duplicate
    list = stageAction(list, a2);
    expect(list).toHaveLength(2);
    expect(totalStagedBytes(list)).toBe(3500);

    list = unstageAction(list, '/tmp/a', 'trash');
    expect(list).toHaveLength(1);
    expect(totalStagedBytes(list)).toBe(2500);
  });

  it('steers cloud evictOnly nodes to evict action instead of trash', () => {
    const cloudNode: FileNode = {
      name: 'Mobile Documents',
      path: '/Users/demo/Library/Mobile Documents',
      isDirectory: true,
      physicalBytes: 5_000_000,
      logicalBytes: 5_000_000,
      cloneSavingsBytes: 0,
      fileCount: 12,
      evictOnly: true,
      safetyTier: 'evict_local_only',
      ruleName: 'iCloud Drive Local Cache',
      children: []
    };
    const act = actionFromNode(cloudNode);
    expect(act.kind).toBe('evict');
  });
});
