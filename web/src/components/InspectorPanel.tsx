import React from 'react';
import type { CollectorAction, FileNode, SizeMode } from '../types';
import { formatBytes, formatRelativeAge, safetyTierLabel } from '../lib/format';
import { actionFromNode } from '../lib/collector';

interface InspectorPanelProps {
  node: FileNode;
  sizeMode: SizeMode;
  isStaged: boolean;
  onStage: (action: CollectorAction) => void;
  onReveal: (path: string) => void;
  onQuickLook: (path: string) => void;
}

export const InspectorPanel: React.FC<InspectorPanelProps> = ({
  node,
  sizeMode,
  isStaged,
  onStage,
  onReveal,
  onQuickLook
}) => {
  const tierClass = node.safetyTier ? `tier-${node.safetyTier}` : '';
  const primarySize = sizeMode === 'physical' ? node.physicalBytes : node.logicalBytes;

  return (
    <aside className="surface-panel" aria-label="Selected item inspector">
      <h2 className="panel-title">{node.name}</h2>
      <p className="mono" style={{ color: 'var(--text-muted)', marginTop: '0.25rem' }}>
        {node.path}
      </p>

      <dl className="inspector-kv">
        <dt>Physical size (on disk)</dt>
        <dd className="tabular">{formatBytes(node.physicalBytes)}</dd>

        <dt>Logical size</dt>
        <dd className="tabular">{formatBytes(node.logicalBytes)}</dd>

        <dt>APFS clone savings</dt>
        <dd className="tabular">{formatBytes(node.cloneSavingsBytes)}</dd>

        <dt>Items</dt>
        <dd className="tabular">{node.fileCount.toLocaleString()}</dd>

        <dt>Last accessed</dt>
        <dd>{formatRelativeAge(node.lastAccessedAt ?? node.lastModifiedAt)}</dd>

        <dt>Safety classification</dt>
        <dd className={tierClass}>{safetyTierLabel(node.safetyTier)}</dd>
      </dl>

      {node.ruleReason ? (
        <div className={`safety-note ${tierClass}`}>
          <strong>{node.ruleName}</strong>
          <p style={{ margin: '0.25rem 0 0' }}>{node.ruleReason}</p>
        </div>
      ) : (
        <div className="safety-note">
          <p style={{ margin: 0 }}>
            Inspect contents in Finder or Quick Look before staging. Deletions default to macOS Trash.
          </p>
        </div>
      )}

      <div className="inspector-actions">
        <button
          type="button"
          className="btn btn-primary"
          disabled={isStaged || primarySize === 0}
          onClick={() => onStage(actionFromNode(node))}
        >
          {isStaged
            ? 'Staged in Collector'
            : node.evictOnly
              ? 'Stage Evict Local Copy'
              : 'Stage in Collector'}
        </button>

        <button type="button" className="btn" onClick={() => onReveal(node.path)}>
          Reveal in Finder
        </button>

        {!node.isDirectory && (
          <button type="button" className="btn" onClick={() => onQuickLook(node.path)}>
            Quick Look
          </button>
        )}
      </div>
    </aside>
  );
};
