import React, { useState } from 'react';
import type { CollectorAction, RuleCategory, RuleMatch } from '../types';
import { formatBytes, formatRelativeAge, safetyTierLabel } from '../lib/format';

interface SmartCategoriesViewProps {
  matches: RuleMatch[];
  stagedPaths: Set<string>;
  onStage: (action: CollectorAction) => void;
}

const CATEGORIES: Array<{ id: 'all' | RuleCategory; label: string }> = [
  { id: 'all', label: 'All' },
  { id: 'developer', label: 'Developer' },
  { id: 'ai', label: 'Local AI' },
  { id: 'containers', label: 'Containers' },
  { id: 'macos', label: 'macOS' },
  { id: 'cloud', label: 'Cloud caches' }
];

export const SmartCategoriesView: React.FC<SmartCategoriesViewProps> = ({
  matches,
  stagedPaths,
  onStage
}) => {
  const [filter, setFilter] = useState<'all' | RuleCategory>('all');
  const filtered = filter === 'all' ? matches : matches.filter((m) => m.rule.category === filter);

  return (
    <section className="surface-panel" aria-label="Smart developer, AI, and cloud categories">
      <div className="panel-header">
        <h2 className="panel-title">Detected caches and bloat</h2>

        <div className="segmented" role="group" aria-label="Filter category">
          {CATEGORIES.map((c) => (
            <button
              key={c.id}
              type="button"
              aria-pressed={filter === c.id}
              onClick={() => setFilter(c.id)}
            >
              {c.label}
            </button>
          ))}
        </div>
      </div>

      {filtered.length === 0 ? (
        <p style={{ color: 'var(--text-muted)', fontSize: 'var(--text-body)' }}>
          No matching developer, AI, or cloud cache footprints detected under the scanned path.
        </p>
      ) : (
        <div
          tabIndex={0}
          role="region"
          aria-labelledby="smart-categories-caption"
          className="table-wrapper responsive-table"
        >
          <table>
            <caption id="smart-categories-caption" style={{ position: 'absolute', left: '-9999px' }}>
              Detected developer, AI, and cloud storage categories
            </caption>
            <thead>
              <tr>
                <th>Item &amp; explanation</th>
                <th>Size on disk</th>
                <th>Last accessed</th>
                <th>Safety tier</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((match) => {
                const isStaged = stagedPaths.has(match.matchedPath);
                const tierClass = `tier-${match.rule.safetyTier}`;
                return (
                  <tr key={`${match.rule.id}::${match.matchedPath}`}>
                    <th>
                      <div>{match.rule.name}</div>
                      <div className="mono" style={{ color: 'var(--text-muted)', fontWeight: 400 }}>
                        {match.matchedPath}
                      </div>
                      <p style={{ margin: '0.25rem 0 0', fontWeight: 400, color: 'var(--text-muted)', maxWidth: '58ch' }}>
                        {match.rule.plainEnglishReason}
                      </p>
                    </th>
                    <td data-label="Size on disk" className="tabular" style={{ fontWeight: 700 }}>
                      {formatBytes(match.physicalBytes)}
                    </td>
                    <td data-label="Last accessed">{formatRelativeAge(match.lastAccessedAt)}</td>
                    <td data-label="Safety tier" className={`tier-cell ${tierClass}`}>
                      {safetyTierLabel(match.rule.safetyTier)}
                    </td>
                    <td data-label="Action">
                      <button
                        type="button"
                        className="btn btn-sm btn-primary"
                        disabled={isStaged}
                        onClick={() =>
                          onStage({
                            kind: match.rule.evictOnly ? 'evict' : 'trash',
                            path: match.matchedPath,
                            label: match.rule.name,
                            estimatedBytes: match.physicalBytes,
                            safetyTier: match.rule.safetyTier
                          })
                        }
                      >
                        {isStaged
                          ? 'Staged'
                          : match.rule.evictOnly
                            ? 'Evict local copy'
                            : 'Stage'}
                      </button>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
};
