import React from 'react';
import type { CollectorAction, DuplicateScanReport } from '../types';
import { formatBytes } from '../lib/format';

interface DuplicatesViewProps {
  scanPath: string;
  minSizeBytes: number;
  onChangeMinSize: (bytes: number) => void;
  report: DuplicateScanReport | null;
  isScanning: boolean;
  onRunScan: () => void;
  stagedPaths: Set<string>;
  onStage: (action: CollectorAction) => void;
  onReveal: (path: string) => void;
  onQuickLook: (path: string) => void;
}

const MIN_SIZE_OPTIONS = [
  { label: '4 KB', bytes: 4096 },
  { label: '100 KB', bytes: 102400 },
  { label: '1 MB', bytes: 1048576 },
  { label: '10 MB', bytes: 10485760 },
  { label: '100 MB', bytes: 104857600 }
];

export const DuplicatesView: React.FC<DuplicatesViewProps> = ({
  scanPath,
  minSizeBytes,
  onChangeMinSize,
  report,
  isScanning,
  onRunScan,
  stagedPaths,
  onStage,
  onReveal,
  onQuickLook
}) => {
  const stageAllRedundant = () => {
    if (!report) return;
    for (const group of report.groups) {
      for (const f of group.files) {
        if (f.isSuggestedKeep || f.isAPFSClone || stagedPaths.has(f.path)) continue;
        onStage({
          kind: 'trash',
          path: f.path,
          label: `Duplicate: ${f.name}`,
          estimatedBytes: f.physicalBytes,
          safetyTier: 'safe_to_purge'
        });
      }
    }
  };

  return (
    <section className="surface-panel" aria-label="Duplicate file finder">
      <div className="panel-header">
        <div>
          <h2 className="panel-title">Duplicate files</h2>
          <p className="mono" style={{ margin: '0.25rem 0 0', color: 'var(--text-muted)' }}>
            {scanPath || '~'}
          </p>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', flexWrap: 'wrap' }}>
          <div className="segmented" role="group" aria-label="Minimum file size">
            {MIN_SIZE_OPTIONS.map((opt) => (
              <button
                key={opt.bytes}
                type="button"
                aria-pressed={minSizeBytes === opt.bytes}
                onClick={() => onChangeMinSize(opt.bytes)}
              >
                {opt.label}
              </button>
            ))}
          </div>

          <button type="button" className="btn btn-primary" disabled={isScanning} onClick={onRunScan}>
            {isScanning ? 'Scanning…' : 'Find duplicates'}
          </button>

          {report && report.totalReclaimableBytes > 0 && (
            <button type="button" className="btn" onClick={stageAllRedundant}>
              Stage all redundant ({formatBytes(report.totalReclaimableBytes)})
            </button>
          )}
        </div>
      </div>

      {!report && !isScanning && (
        <p style={{ color: 'var(--text-muted)', fontSize: 'var(--text-body)', margin: 0 }}>
          Find identical files using size grouping, 16 KB partial hashing, full SHA-256 verification, and APFS Copy-on-Write clone detection.
        </p>
      )}

      {report && (
        <>
          <div className="dupe-summary-strip">
            <div>
              <div className="dupe-kpi-label">Duplicate groups</div>
              <div className="dupe-kpi-value tabular">{report.groupCount}</div>
            </div>
            <div>
              <div className="dupe-kpi-label">Redundant copies</div>
              <div className="dupe-kpi-value tabular">{report.totalDuplicateFiles}</div>
            </div>
            <div>
              <div className="dupe-kpi-label">True reclaimable</div>
              <div className="dupe-kpi-value is-safe tabular">{formatBytes(report.totalReclaimableBytes)}</div>
            </div>
            <div>
              <div className="dupe-kpi-label">APFS clones (0 B)</div>
              <div className="dupe-kpi-value tabular">
                {report.apfsCloneCount} ({report.durationMs} ms)
              </div>
            </div>
          </div>

          {report.groups.length === 0 ? (
            <p style={{ color: 'var(--text-muted)', fontSize: 'var(--text-body)', margin: 0 }}>
              No duplicate files found at or above {formatBytes(report.minSizeBytes)} ({report.scannedFilesCount} files scanned in {report.durationMs} ms).
            </p>
          ) : (
            <div className="dupe-groups-list">
              {report.groups.map((group) => (
                <div key={group.sha256} className="dupe-group">
                  <div className="dupe-group-head">
                    <div style={{ fontWeight: 600 }}>
                      <span className="tabular">{formatBytes(group.fileSizeBytes)}</span> × {group.files.length} copies
                      <span className="mono" style={{ marginLeft: '0.625rem', color: 'var(--text-muted)' }}>
                        {group.sha256.slice(0, 12)}
                      </span>
                    </div>
                    <div
                      className="tabular"
                      style={{
                        fontSize: 'var(--text-sm)',
                        fontWeight: 600,
                        color: group.reclaimableBytes > 0 ? 'var(--safe)' : 'var(--text-muted)'
                      }}
                    >
                      Reclaimable: {formatBytes(group.reclaimableBytes)}
                    </div>
                  </div>

                  {group.files.map((f) => {
                    const isStaged = stagedPaths.has(f.path);
                    return (
                      <div key={f.path} className="dupe-file-row">
                        <div style={{ minWidth: 0, flex: 1 }}>
                          <div className="mono" style={{ fontWeight: 600 }}>{f.path}</div>
                          <div className="dupe-file-meta">
                            <span className="tabular">{formatBytes(f.physicalBytes)} physical</span>
                            {f.isSuggestedKeep && <span className="dupe-status-keep">Suggested keep</span>}
                            {f.isAPFSClone && <span className="dupe-status-clone">APFS clone (0 B)</span>}
                          </div>
                        </div>

                        <div style={{ display: 'flex', gap: '0.375rem', flexWrap: 'wrap' }}>
                          <button type="button" className="btn btn-sm" onClick={() => onReveal(f.path)}>
                            Reveal
                          </button>
                          <button type="button" className="btn btn-sm" onClick={() => onQuickLook(f.path)}>
                            Quick Look
                          </button>
                          {!f.isSuggestedKeep && !f.isAPFSClone && (
                            <button
                              type="button"
                              className="btn btn-sm btn-primary"
                              disabled={isStaged}
                              onClick={() =>
                                onStage({
                                  kind: 'trash',
                                  path: f.path,
                                  label: `Duplicate: ${f.name}`,
                                  estimatedBytes: f.physicalBytes,
                                  safetyTier: 'safe_to_purge'
                                })
                              }
                            >
                              {isStaged ? 'Staged' : 'Stage'}
                            </button>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              ))}
            </div>
          )}
        </>
      )}
    </section>
  );
};
