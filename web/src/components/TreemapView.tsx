import React, { useMemo } from 'react';
import type { FileNode, SizeMode } from '../types';
import { AGE_COLORS, computeTreemapRects, nodeSize } from '../lib/layout';
import { formatBytes } from '../lib/format';

interface TreemapViewProps {
  root: FileNode;
  sizeMode: SizeMode;
  selectedPath: string;
  onSelect: (node: FileNode) => void;
  onDrillDown: (node: FileNode) => void;
}

export const TreemapView: React.FC<TreemapViewProps> = ({
  root,
  sizeMode,
  selectedPath,
  onSelect,
  onDrillDown
}) => {
  const width = 760;
  const height = 380;
  const rects = useMemo(() => computeTreemapRects(root, sizeMode, width, height), [root, sizeMode]);

  return (
    <div className="treemap-wrap">
      <svg
        className="treemap-svg"
        viewBox={`0 0 ${width} ${height}`}
        preserveAspectRatio="none"
        role="img"
        aria-label={`Age-coded treemap for ${root.name}`}
      >
        {rects.map((rect) => {
          const isSelected = rect.node.path === selectedPath;
          const showLabel = rect.width > 74 && rect.height > 34;
          const showSize = rect.width > 74 && rect.height > 52;
          return (
            <g
              key={rect.node.path}
              className="treemap-rect"
              tabIndex={0}
              role="button"
              aria-label={`${rect.node.name}: ${formatBytes(nodeSize(rect.node, sizeMode))}`}
              onClick={() => {
                onSelect(rect.node);
                if (rect.node.isDirectory && rect.node.children.length > 0) {
                  onDrillDown(rect.node);
                }
              }}
              onKeyDown={(e) => {
                if (e.key === 'Enter' || e.key === ' ') {
                  e.preventDefault();
                  onSelect(rect.node);
                  if (rect.node.isDirectory && rect.node.children.length > 0) {
                    onDrillDown(rect.node);
                  }
                }
              }}
            >
              <rect
                x={rect.x + 1}
                y={rect.y + 1}
                width={Math.max(0, rect.width - 2)}
                height={Math.max(0, rect.height - 2)}
                rx={4}
                fill={rect.color}
                fillOpacity={0.86}
                stroke={isSelected ? 'var(--text)' : 'var(--surface)'}
                strokeWidth={isSelected ? 2.5 : 1}
              />
              {showLabel && (
                <text
                  x={rect.x + 8}
                  y={rect.y + 20}
                  fill="#FFFFFF"
                  fontSize="13"
                  fontWeight="600"
                >
                  {rect.node.name.length > 18 ? rect.node.name.slice(0, 17) + '…' : rect.node.name}
                </text>
              )}
              {showSize && (
                <text
                  x={rect.x + 8}
                  y={rect.y + 38}
                  fill="#FFFFFF"
                  fillOpacity={0.9}
                  fontSize="13"
                  className="tabular"
                >
                  {formatBytes(nodeSize(rect.node, sizeMode))}
                </text>
              )}
            </g>
          );
        })}
      </svg>

      <div className="age-legend" aria-label="File age color legend">
        <span>
          <span className="age-swatch" style={{ background: AGE_COLORS.recent }} />
          Under 7 days
        </span>
        <span>
          <span className="age-swatch" style={{ background: AGE_COLORS.month }} />
          7 to 30 days
        </span>
        <span>
          <span className="age-swatch" style={{ background: AGE_COLORS.quarter }} />
          30 to 90 days
        </span>
        <span>
          <span className="age-swatch" style={{ background: AGE_COLORS.stale }} />
          Over 90 days
        </span>
      </div>
    </div>
  );
};
