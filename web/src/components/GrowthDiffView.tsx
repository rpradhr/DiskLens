import React from 'react';
import type { CollectorAction, GrowthDiffReport } from '../types';
import { formatBytes, safetyTierLabel } from '../lib/format';

interface GrowthDiffViewProps {
  report: GrowthDiffReport | null;
  window: string;
  onChangeWindow: (w: string) => void;
  stagedPaths: Set<string>;
  onStage: (action: CollectorAction) => void;
}

const WINDOWS = ['24h', '7d', '30d', '90d'];

export const GrowthDiffView: React.FC<GrowthDiffViewProps> = ({
  report,
  window,
  onChangeWindow,
  stagedPaths,
  onStage
}) => {
  return (
    <section className="surface-panel" aria-label="Disk growth diff timeline">
      <div className="panel-header">
        <div>
          <h2 className="panel-title">What changed on disk</h2>
          {report && (
            <p style={{ margin: '0.25rem 0 0', fontSize: 'var(--text-sm)', color: 'var(--text-muted)' }}>
              Net change ({report.window}):{' '}
              <strong className="tabular" style={{ color: 'var(--text)' }}>
                {report.totalDeltaBytes >= 0 ? '+' : ''}
                {formatBytes(report.totalDeltaBytes)}
              </strong>{' '}
              across <span className="tabular">{report.snapshotCount}</span> local snapshots (DB{' '}
              <span className="tabular">{formatBytes(report.dbSizeBytes)}</span>)
            </p>
          )}
        </div>

        <div className="segmented" role="group" aria-label="Time window">
          {WINDOWS.map((w) => (
            <button
              key={w}
              type="button"
              aria-pressed={window === w}
              onClick={() => onChangeWindow(w)}
            >
              {w}
            </button>
          ))}
        </div>
      </div>

      {!report || report.entries.length === 0 ? (
        <p style={{ color: 'var(--text-muted)', fontSize: 'var(--text-body)' }}>
          {report && report.snapshotCount < 2
            ? 'Run a second scan after files change to compare directory growth across time.'
            : 'No directory size changes recorded in this window.'}
        </p>
      ) : (
        <div
          tabIndex={0}
          role="region"
          aria-labelledby="growth-diff-caption"
          className="table-wrapper responsive-table"
        >
          <table>
            <caption id="growth-diff-caption" style={{ position: 'absolute', left: '-9999px' }}>
              Directory growth diff ranked by net byte change
            </caption>
            <thead>
              <tr>
                <th>Directory</th>
                <th>Previous</th>
                <th>Current</th>
                <th>Net change</th>
                <th>Safety guidance</th>
                <th>Action</th>
              </tr>
            </thead>
            <tbody>
              {report.entries.map((entry) => {
                const isStaged = stagedPaths.has(entry.path);
                const tierClass = entry.safetyTier ? `tier-${entry.safetyTier}` : '';
                return (
                  <tr key={entry.path}>
                    <th>
                      <div>{entry.name}</div>
                      <div className="mono" style={{ color: 'var(--text-muted)', fontWeight: 400 }}>
                        {entry.path}
                      </div>
                    </th>
                    <td data-label="Previous" className="tabular">
                      {formatBytes(entry.previousBytes)}
                    </td>
                    <td data-label="Current" className="tabular">
                      {formatBytes(entry.currentBytes)}
                    </td>
                    <td data-label="Net change" className="tabular" style={{ fontWeight: 700 }}>
                      {entry.deltaBytes >= 0 ? '+' : ''}
                      {formatBytes(entry.deltaBytes)} ({entry.percentChange >= 0 ? '+' : ''}
                      {entry.percentChange}%)
                    </td>
                    <td data-label="Safety guidance" className={`tier-cell ${tierClass}`}>
                      {entry.ruleName ? `${entry.ruleName} (${safetyTierLabel(entry.safetyTier)})` : safetyTierLabel(entry.safetyTier)}
                    </td>
                    <td data-label="Action">
                      <button
                        type="button"
                        className="btn btn-sm"
                        disabled={isStaged || entry.currentBytes <= 0}
                        onClick={() =>
                          onStage({
                            kind: entry.safetyTier === 'evict_local_only' ? 'evict' : 'trash',
                            path: entry.path,
                            label: entry.ruleName ?? entry.name,
                            estimatedBytes: entry.currentBytes,
                            safetyTier: entry.safetyTier ?? null
                          })
                        }
                      >
                        {isStaged ? 'Staged' : 'Stage'}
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
