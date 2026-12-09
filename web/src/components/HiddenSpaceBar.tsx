import React from 'react';
import type { CollectorAction, HiddenSpaceInfo, ScanSummary } from '../types';
import { formatBytes } from '../lib/format';

interface HiddenSpaceBarProps {
  summary: ScanSummary;
  hiddenSpace: HiddenSpaceInfo;
  onStageSnapshotPurge: (action: CollectorAction) => void;
}

export const HiddenSpaceBar: React.FC<HiddenSpaceBarProps> = ({
  summary,
  hiddenSpace,
  onStageSnapshotPurge
}) => {
  const total = Math.max(1, hiddenSpace.volumeTotalBytes);
  const usedPct = Math.min(100, (hiddenSpace.volumeUsedBytes / total) * 100);
  const purgeablePct = Math.min(100 - usedPct, (hiddenSpace.purgeableBytes / total) * 100);

  return (
    <section className="volume-bar" aria-label="APFS volume and hidden space summary">
      <div className="volume-stats">
        <div className="volume-metrics">
          <span>
            Scanned: <strong className="tabular">{formatBytes(summary.totalPhysicalBytes)}</strong>{' '}
            ({summary.durationMs} ms)
          </span>
          <span>
            APFS clone savings: <strong className="tabular">{formatBytes(summary.cloneSavingsBytes)}</strong>
          </span>
          <span>
            Volume available: <strong className="tabular">{formatBytes(hiddenSpace.volumeAvailableBytes)}</strong>
          </span>
          <span>
            macOS purgeable: <strong className="tabular">{formatBytes(hiddenSpace.purgeableBytes)}</strong>
          </span>
          {hiddenSpace.restrictedPathsCount > 0 && (
            <span>
              Restricted paths: <strong className="tabular">{hiddenSpace.restrictedPathsCount}</strong>
            </span>
          )}
        </div>
      </div>

      <div className="volume-meter" aria-hidden="true">
        <div className="volume-meter-used" style={{ width: `${usedPct.toFixed(1)}%` }} />
        <div className="volume-meter-purgeable" style={{ width: `${purgeablePct.toFixed(1)}%` }} />
      </div>

      {hiddenSpace.localSnapshots.length > 0 && (
        <div className="snapshot-row">
          <span>
            Local Time Machine snapshots detected:{' '}
            <strong className="tabular">{hiddenSpace.localSnapshots.length}</strong>
          </span>
          <div style={{ display: 'flex', gap: '0.5rem', flexWrap: 'wrap' }}>
            {hiddenSpace.localSnapshots.slice(0, 3).map((snap) => (
              <button
                key={snap.name}
                type="button"
                className="btn btn-sm"
                onClick={() =>
                  onStageSnapshotPurge({
                    kind: 'purge_snapshot',
                    path: snap.dateString,
                    label: `Local Snapshot ${snap.dateString}`,
                    estimatedBytes: 0,
                    safetyTier: 'safe_to_purge'
                  })
                }
              >
                Stage purge {snap.dateString}
              </button>
            ))}
          </div>
        </div>
      )}
    </section>
  );
};
