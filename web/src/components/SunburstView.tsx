import React, { useMemo, useState } from 'react';
import type { FileNode, SizeMode } from '../types';
import { computeSunburstArcs, describeArcPath, nodeSize } from '../lib/layout';
import { formatBytes, formatPercent } from '../lib/format';

interface SunburstViewProps {
  root: FileNode;
  sizeMode: SizeMode;
  selectedPath: string;
  onSelect: (node: FileNode) => void;
  onDrillDown: (node: FileNode) => void;
}

export const SunburstView: React.FC<SunburstViewProps> = ({
  root,
  sizeMode,
  selectedPath,
  onSelect,
  onDrillDown
}) => {
  const [hovered, setHovered] = useState<FileNode | null>(null);
  const arcs = useMemo(() => computeSunburstArcs(root, sizeMode), [root, sizeMode]);
  const total = nodeSize(root, sizeMode);
  const centerNode = hovered ?? root;
  const centerValue = nodeSize(centerNode, sizeMode);

  return (
    <div className="sunburst-wrap">
      <svg
        className="sunburst-svg"
        viewBox="0 0 440 440"
        role="img"
        aria-label={`Sunburst storage chart for ${root.name}`}
      >
        <g>
          {arcs.map((arc) => {
            const isSelected = arc.node.path === selectedPath;
            const pathData = describeArcPath(220, 220, arc.innerRadius, arc.outerRadius, arc.startAngle, arc.endAngle);
            return (
              <path
                key={arc.node.path}
                d={pathData}
                fill={arc.color}
                fillOpacity={arc.depth === 1 ? 0.92 : arc.depth === 2 ? 0.72 : 0.54}
                stroke={isSelected ? 'var(--text)' : 'var(--surface)'}
                strokeWidth={isSelected ? 2.5 : 1.25}
                className="sunburst-arc"
                tabIndex={0}
                role="button"
                aria-label={`${arc.node.name}: ${formatBytes(nodeSize(arc.node, sizeMode))}`}
                onMouseEnter={() => setHovered(arc.node)}
                onMouseLeave={() => setHovered(null)}
                onClick={() => {
                  onSelect(arc.node);
                  if (arc.node.isDirectory && arc.node.children.length > 0) {
                    onDrillDown(arc.node);
                  }
                }}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault();
                    onSelect(arc.node);
                    if (arc.node.isDirectory && arc.node.children.length > 0) {
                      onDrillDown(arc.node);
                    }
                  }
                }}
              />
            );
          })}
          <circle
            cx={220}
            cy={220}
            r={66}
            fill="var(--surface)"
            stroke="var(--border)"
            strokeWidth={1}
          />
          <text
            x={220}
            y={212}
            textAnchor="middle"
            fill="var(--text)"
            fontSize="18"
            fontWeight="700"
            className="tabular"
          >
            {formatBytes(centerValue)}
          </text>
          <text
            x={220}
            y={232}
            textAnchor="middle"
            fill="var(--text-muted)"
            fontSize="13"
          >
            {centerNode.name.length > 16 ? centerNode.name.slice(0, 15) + '…' : centerNode.name}
          </text>
          {hovered && (
            <text
              x={220}
              y={250}
              textAnchor="middle"
              fill="var(--text-muted)"
              fontSize="13"
              className="tabular"
            >
              {formatPercent(centerValue, total)}
            </text>
          )}
        </g>
      </svg>
    </div>
  );
};
