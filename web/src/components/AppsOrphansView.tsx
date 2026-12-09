import React from 'react';
import type { AppsAndOrphansReport, CollectorAction } from '../types';
import { formatBytes, formatRelativeAge } from '../lib/format';

interface AppsOrphansViewProps {
  report: AppsAndOrphansReport | null;
  stagedPaths: Set<string>;
  onStage: (action: CollectorAction) => void;
}

export const AppsOrphansView: React.FC<AppsOrphansViewProps> = ({
  report,
  stagedPaths,
  onStage
}) => {
  if (!report) {
    return (
      <section className="surface-panel">
        <p style={{ color: 'var(--text-muted)' }}>Loading installed applications and orphaned support files…</p>
      </section>
    );
  }

  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '1rem' }}>
      <section className="surface-panel" aria-label="Orphaned application support files">
        <div className="panel-header">
          <h2 className="panel-title">Orphaned support files ({report.orphans.length})</h2>
        </div>

        {report.orphans.length === 0 ? (
          <p style={{ color: 'var(--text-muted)' }}>No orphaned Library files detected.</p>
        ) : (
          <div
            tabIndex={0}
            role="region"
            aria-labelledby="orphans-caption"
            className="table-wrapper responsive-table"
          >
            <table>
              <caption id="orphans-caption" style={{ position: 'absolute', left: '-9999px' }}>
                Orphaned support files left behind by uninstalled apps
              </caption>
              <thead>
                <tr>
                  <th>Orphan item</th>
                  <th>Category</th>
                  <th>Size</th>
                  <th>Last modified</th>
                  <th>Action</th>
                </tr>
              </thead>
              <tbody>
                {report.orphans.map((orphan) => {
                  const isStaged = stagedPaths.has(orphan.path);
                  return (
                    <tr key={orphan.path}>
                      <th>
                        <div>{orphan.name}</div>
                        <div className="mono" style={{ color: 'var(--text-muted)', fontWeight: 400 }}>
                          {orphan.path}
                        </div>
                      </th>
                      <td data-label="Category">{orphan.category}</td>
                      <td data-label="Size" className="tabular" style={{ fontWeight: 700 }}>
                        {formatBytes(orphan.physicalBytes)}
                      </td>
                      <td data-label="Last modified">{formatRelativeAge(orphan.lastModifiedAt)}</td>
                      <td data-label="Action">
                        <button
                          type="button"
                          className="btn btn-sm"
                          disabled={isStaged}
                          onClick={() =>
                            onStage({
                              kind: 'trash',
                              path: orphan.path,
                              label: `Orphan: ${orphan.name}`,
                              estimatedBytes: orphan.physicalBytes,
                              safetyTier: 'safe_to_purge'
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

      <section className="surface-panel" aria-label="Installed applications">
        <div className="panel-header">
          <h2 className="panel-title">Installed applications ({report.apps.length})</h2>
        </div>

        {report.apps.length === 0 ? (
          <p style={{ color: 'var(--text-muted)' }}>No .app bundles found in configured application folders.</p>
        ) : (
          <div
            tabIndex={0}
            role="region"
            aria-labelledby="apps-caption"
            className="table-wrapper responsive-table"
          >
            <table>
              <caption id="apps-caption" style={{ position: 'absolute', left: '-9999px' }}>
                Installed macOS applications and associated Library footprints
              </caption>
              <thead>
                <tr>
                  <th>Application</th>
                  <th>Bundle ID</th>
                  <th>App bundle</th>
                  <th>Library artifacts</th>
                  <th>Total footprint</th>
                  <th>Action</th>
                </tr>
              </thead>
              <tbody>
                {report.apps.slice(0, 60).map((app) => {
                  const isStaged = stagedPaths.has(app.appPath);
                  const libBytes = app.totalBytes - app.appBytes;
                  return (
                    <tr key={app.appPath}>
                      <th>
                        <div>
                          {app.name} {app.version ? `(${app.version})` : ''}
                        </div>
                      </th>
                      <td data-label="Bundle ID" className="mono">
                        {app.bundleId}
                      </td>
                      <td data-label="App bundle" className="tabular">
                        {formatBytes(app.appBytes)}
                      </td>
                      <td data-label="Library artifacts" className="tabular">
                        {app.associatedPaths.length} ({formatBytes(libBytes)})
                      </td>
                      <td data-label="Total footprint" className="tabular" style={{ fontWeight: 700 }}>
                        {formatBytes(app.totalBytes)}
                      </td>
                      <td data-label="Action">
                        <button
                          type="button"
                          className="btn btn-sm"
                          disabled={isStaged}
                          onClick={() => {
                            onStage({
                              kind: 'trash',
                              path: app.appPath,
                              label: `App: ${app.name}`,
                              estimatedBytes: app.appBytes,
                              safetyTier: 'user_data_caution'
                            });
                            for (const art of app.associatedPaths) {
                              onStage({
                                kind: 'trash',
                                path: art.path,
                                label: `${app.name} (${art.kind})`,
                                estimatedBytes: art.physicalBytes,
                                safetyTier: 'regenerable_cache'
                              });
                            }
                          }}
                        >
                          {isStaged ? 'Staged' : 'Stage app + data'}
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
    </div>
  );
};
