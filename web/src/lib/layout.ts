import type { FileNode, SizeMode } from '../types';
import { getAgeBucket, type AgeBucket } from './format';

export function nodeSize(node: FileNode, mode: SizeMode): number {
  return mode === 'physical' ? node.physicalBytes : node.logicalBytes;
}

export interface SunburstArc {
  node: FileNode;
  depth: number;
  startAngle: number;
  endAngle: number;
  innerRadius: number;
  outerRadius: number;
  color: string;
}

const SUNBURST_PALETTE = [
  '#2563EB',
  '#0D9488',
  '#D97706',
  '#4F46E5',
  '#0284C7',
  '#059669',
  '#B45309',
  '#6366F1'
];

export function computeSunburstArcs(
  root: FileNode,
  mode: SizeMode,
  options?: { maxDepth?: number; innerRadius?: number; ringWidth?: number }
): SunburstArc[] {
  const maxDepth = options?.maxDepth ?? 3;
  const baseInner = options?.innerRadius ?? 74;
  const ringWidth = options?.ringWidth ?? 46;
  const total = nodeSize(root, mode);
  if (total <= 0) return [];

  const arcs: SunburstArc[] = [];

  function walk(node: FileNode, depth: number, startAngle: number, endAngle: number, colorIndex: number) {
    if (depth > maxDepth || !node.children.length) return;
    const parentVal = nodeSize(node, mode);
    if (parentVal <= 0) return;

    const span = endAngle - startAngle;
    let cursor = startAngle;

    const sorted = [...node.children].sort((a, b) => nodeSize(b, mode) - nodeSize(a, mode));
    sorted.forEach((child, idx) => {
      const val = nodeSize(child, mode);
      if (val <= 0) return;
      const frac = val / parentVal;
      const childSpan = span * frac;
      const childEnd = cursor + childSpan;

      // Skip micro-slivers under 0.015 rad (~0.85 deg) to keep SVG crisp
      if (childSpan >= 0.015) {
        const cIdx = depth === 1 ? idx % SUNBURST_PALETTE.length : colorIndex;
        arcs.push({
          node: child,
          depth,
          startAngle: cursor,
          endAngle: childEnd,
          innerRadius: baseInner + (depth - 1) * ringWidth,
          outerRadius: baseInner + depth * ringWidth - 2,
          color: SUNBURST_PALETTE[cIdx]
        });
        walk(child, depth + 1, cursor, childEnd, cIdx);
      }
      cursor = childEnd;
    });
  }

  walk(root, 1, 0, Math.PI * 2, 0);
  return arcs;
}

export function polarToCartesian(cx: number, cy: number, radius: number, angleRad: number): { x: number; y: number } {
  const adjusted = angleRad - Math.PI / 2;
  return {
    x: cx + radius * Math.cos(adjusted),
    y: cy + radius * Math.sin(adjusted)
  };
}

export function describeArcPath(
  cx: number,
  cy: number,
  innerR: number,
  outerR: number,
  startAngle: number,
  endAngle: number
): string {
  const safeEnd = Math.min(endAngle, startAngle + Math.PI * 2 - 0.0001);
  const largeArc = safeEnd - startAngle > Math.PI ? 1 : 0;

  const p1 = polarToCartesian(cx, cy, outerR, startAngle);
  const p2 = polarToCartesian(cx, cy, outerR, safeEnd);
  const p3 = polarToCartesian(cx, cy, innerR, safeEnd);
  const p4 = polarToCartesian(cx, cy, innerR, startAngle);

  return [
    `M ${p1.x.toFixed(2)} ${p1.y.toFixed(2)}`,
    `A ${outerR} ${outerR} 0 ${largeArc} 1 ${p2.x.toFixed(2)} ${p2.y.toFixed(2)}`,
    `L ${p3.x.toFixed(2)} ${p3.y.toFixed(2)}`,
    `A ${innerR} ${innerR} 0 ${largeArc} 0 ${p4.x.toFixed(2)} ${p4.y.toFixed(2)}`,
    'Z'
  ].join(' ');
}

export interface TreemapRect {
  node: FileNode;
  x: number;
  y: number;
  width: number;
  height: number;
  ageBucket: AgeBucket;
  color: string;
}

export const AGE_COLORS: Record<AgeBucket, string> = {
  recent: '#2563EB',
  month: '#0D9488',
  quarter: '#D97706',
  stale: '#B45309'
};

export function computeTreemapRects(
  root: FileNode,
  mode: SizeMode,
  width: number,
  height: number,
  nowSeconds: number = Date.now() / 1000
): TreemapRect[] {
  const items = root.children
    .map((node) => ({ node, value: nodeSize(node, mode) }))
    .filter((item) => item.value > 0)
    .sort((a, b) => b.value - a.value);

  if (items.length === 0 || width <= 0 || height <= 0) return [];

  const totalValue = items.reduce((sum, item) => sum + item.value, 0);
  if (totalValue <= 0) return [];

  const rects: TreemapRect[] = [];
  let rx = 0;
  let ry = 0;
  let rw = width;
  let rh = height;
  let remainingValue = totalValue;

  // Slice-and-dice squarified layout by alternating or splitting along shorter side
  let i = 0;
  while (i < items.length) {
    const horizontal = rw >= rh;
    const side = horizontal ? rh : rw;

    let rowValue = 0;
    const row: typeof items = [];
    let bestWorst = Infinity;

    while (i < items.length) {
      const candidate = items[i];
      const nextRowValue = rowValue + candidate.value;
      const rowFraction = nextRowValue / remainingValue;
      const rowThickness = (horizontal ? rw : rh) * rowFraction;

      let worst = 0;
      for (const item of [...row, candidate]) {
        const len = (item.value / nextRowValue) * side;
        const aspect = Math.max(rowThickness / Math.max(len, 0.1), len / Math.max(rowThickness, 0.1));
        if (aspect > worst) worst = aspect;
      }

      if (row.length === 0 || worst <= bestWorst) {
        row.push(candidate);
        rowValue = nextRowValue;
        bestWorst = worst;
        i += 1;
      } else {
        break;
      }
    }

    const rowFraction = rowValue / remainingValue;
    const rowThickness = (horizontal ? rw : rh) * rowFraction;
    let offset = 0;

    for (const item of row) {
      const len = (item.value / rowValue) * side;
      const ageBucket = getAgeBucket(item.node.lastAccessedAt ?? item.node.lastModifiedAt, nowSeconds);
      if (horizontal) {
        rects.push({
          node: item.node,
          x: rx,
          y: ry + offset,
          width: rowThickness,
          height: len,
          ageBucket,
          color: AGE_COLORS[ageBucket]
        });
      } else {
        rects.push({
          node: item.node,
          x: rx + offset,
          y: ry,
          width: len,
          height: rowThickness,
          ageBucket,
          color: AGE_COLORS[ageBucket]
        });
      }
      offset += len;
    }

    if (horizontal) {
      rx += rowThickness;
      rw -= rowThickness;
    } else {
      ry += rowThickness;
      rh -= rowThickness;
    }
    remainingValue -= rowValue;
  }

  return rects;
}

export function resolvePathTrail(root: FileNode, targetPath: string): FileNode[] {
  if (root.path === targetPath) return [root];
  for (const child of root.children) {
    if (targetPath === child.path || targetPath.startsWith(child.path + '/')) {
      return [root, ...resolvePathTrail(child, targetPath)];
    }
  }
  return [root];
}
