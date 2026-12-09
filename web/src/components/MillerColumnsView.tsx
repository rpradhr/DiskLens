import React, { useMemo } from 'react';
import type { FileNode, SizeMode } from '../types';
import { nodeSize, resolvePathTrail } from '../lib/layout';
import { formatBytes } from '../lib/format';

interface MillerColumnsViewProps {
  root: FileNode;
  sizeMode: SizeMode;
  selectedPath: string;
  onSelect: (node: FileNode) => void;
}

export const MillerColumnsView: React.FC<MillerColumnsViewProps> = ({
  root,
  sizeMode,
  selectedPath,
  onSelect
}) => {
  const trail = useMemo(() => resolvePathTrail(root, selectedPath), [root, selectedPath]);

  const columns = useMemo(() => {
    const cols: FileNode[][] = [];
    for (const dir of trail) {
      if (dir.isDirectory && dir.children.length > 0) {
        const sorted = [...dir.children].sort((a, b) => nodeSize(b, sizeMode) - nodeSize(a, sizeMode));
        cols.push(sorted);
      }
    }
    return cols;
  }, [trail, sizeMode]);

  return (
    <div className="columns-scroll" role="region" aria-label="Miller column browser" tabIndex={0}>
      {columns.map((items, colIdx) => (
        <div key={colIdx} className="miller-col">
          {items.map((item) => {
            const isSelected = trail.some((t) => t.path === item.path) || item.path === selectedPath;
            return (
              <button
                key={item.path}
                type="button"
                className="miller-row"
                aria-selected={isSelected}
                onClick={() => onSelect(item)}
              >
                <span className="miller-name">
                  {item.isDirectory ? `${item.name}/` : item.name}
                </span>
                <span className="tabular">{formatBytes(nodeSize(item, sizeMode))}</span>
              </button>
            );
          })}
        </div>
      ))}
    </div>
  );
};
