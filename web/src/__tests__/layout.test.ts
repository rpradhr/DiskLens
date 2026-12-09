import { describe, expect, it } from 'vitest';
import type { FileNode } from '../types';
import { computeSunburstArcs, computeTreemapRects, resolvePathTrail } from '../lib/layout';

const mockTree: FileNode = {
  name: 'root',
  path: '/root',
  isDirectory: true,
  physicalBytes: 1000,
  logicalBytes: 1500,
  cloneSavingsBytes: 500,
  fileCount: 3,
  evictOnly: false,
  children: [
    {
      name: 'alpha',
      path: '/root/alpha',
      isDirectory: true,
      physicalBytes: 700,
      logicalBytes: 1200,
      cloneSavingsBytes: 500,
      fileCount: 2,
      evictOnly: false,
      children: [
        {
          name: 'sub.bin',
          path: '/root/alpha/sub.bin',
          isDirectory: false,
          physicalBytes: 700,
          logicalBytes: 1200,
          cloneSavingsBytes: 500,
          fileCount: 1,
          evictOnly: false,
          children: []
        }
      ]
    },
    {
      name: 'beta',
      path: '/root/beta',
      isDirectory: false,
      physicalBytes: 300,
      logicalBytes: 300,
      cloneSavingsBytes: 0,
      fileCount: 1,
      evictOnly: false,
      children: []
    }
  ]
};

describe('visualization layout algorithms', () => {
  it('computes Sunburst arcs spanning full 2*PI at depth 1', () => {
    const arcs = computeSunburstArcs(mockTree, 'physical');
    const depth1 = arcs.filter((a) => a.depth === 1);
    expect(depth1).toHaveLength(2);
    const totalSpan = depth1.reduce((sum, a) => sum + (a.endAngle - a.startAngle), 0);
    expect(totalSpan).toBeCloseTo(Math.PI * 2, 4);
  });

  it('computes Treemap rects conserving total area without NaN', () => {
    const rects = computeTreemapRects(mockTree, 'physical', 800, 400);
    expect(rects).toHaveLength(2);
    const areaSum = rects.reduce((sum, r) => sum + r.width * r.height, 0);
    expect(areaSum).toBeCloseTo(800 * 400, 1);
    for (const r of rects) {
      expect(r.width).toBeGreaterThan(0);
      expect(r.height).toBeGreaterThan(0);
    }
  });

  it('resolves Miller column path trail accurately', () => {
    const trail = resolvePathTrail(mockTree, '/root/alpha/sub.bin');
    expect(trail.map((n) => n.name)).toEqual(['root', 'alpha', 'sub.bin']);
  });
});
