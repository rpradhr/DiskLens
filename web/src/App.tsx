import React, { useCallback, useEffect, useMemo, useState } from 'react';
import type {
  AppsAndOrphansReport,
  CollectorAction,
  DryRunReport,
  DuplicateScanReport,
  FileNode,
  GrowthDiffReport,
  MapMode,
  ScanResult,
  SizeMode,
  WorkspaceTab
} from './types';
import { api } from './lib/api';
import { formatBytes } from './lib/format';
import { resolvePathTrail } from './lib/layout';
import { stageAction, totalStagedBytes, unstageAction } from './lib/collector';
import { HiddenSpaceBar } from './components/HiddenSpaceBar';
import { SunburstView } from './components/SunburstView';
import { TreemapView } from './components/TreemapView';
import { MillerColumnsView } from './components/MillerColumnsView';
import { InspectorPanel } from './components/InspectorPanel';
import { DuplicatesView } from './components/DuplicatesView';
import { GrowthDiffView } from './components/GrowthDiffView';
import { SmartCategoriesView } from './components/SmartCategoriesView';
import { AppsOrphansView } from './components/AppsOrphansView';
import { CollectorDialog } from './components/CollectorDialog';

function findNodeByPath(root: FileNode, path: string): FileNode | null {
  if (root.path === path) return root;
  for (const child of root.children) {
    if (path === child.path || path.startsWith(child.path + '/')) {
      const found = findNodeByPath(child, path);
      if (found) return found;
    }
  }
  return null;
}

export const App: React.FC = () => {
  const [scanPath, setScanPath] = useState('');
  const [scanResult, setScanResult] = useState<ScanResult | null>(null);
  const [isScanning, setIsScanning] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);

  const [sizeMode, setSizeMode] = useState<SizeMode>('physical');
  const [activeTab, setActiveTab] = useState<WorkspaceTab>('map');
  const [mapMode, setMapMode] = useState<MapMode>('sunburst');
  const [palette, setPalette] = useState<'alabaster' | 'graphite' | 'linen' | 'nordic' | 'iris' | 'titanium'>(() => {
    const saved = typeof window !== 'undefined' ? window.localStorage.getItem('disklens.palette') : null;
    if (saved === 'graphite' || saved === 'linen' || saved === 'nordic' || saved === 'iris' || saved === 'titanium') {
      return saved;
    }
    return 'alabaster';
  });
  const [theme, setTheme] = useState<'auto' | 'light' | 'dark'>(() => {
    const saved = typeof window !== 'undefined' ? window.localStorage.getItem('disklens.theme') : null;
    if (saved === 'light' || saved === 'dark') return saved;
    return 'auto';
  });

  const [zoomPath, setZoomPath] = useState<string>('');
  const [selectedPath, setSelectedPath] = useState<string>('');

  const [diffWindow, setDiffWindow] = useState('7d');
  const [diffReport, setDiffReport] = useState<GrowthDiffReport | null>(null);
  const [appsReport, setAppsReport] = useState<AppsAndOrphansReport | null>(null);
  const [dupeReport, setDupeReport] = useState<DuplicateScanReport | null>(null);
  const [dupeMinSize, setDupeMinSize] = useState(1048576);
  const [isScanningDupes, setIsScanningDupes] = useState(false);

  const [stagedActions, setStagedActions] = useState<CollectorAction[]>([]);
  const [collectorOpen, setCollectorOpen] = useState(false);
  const [skipTrash, setSkipTrash] = useState(false);
  const [dryRunReport, setDryRunReport] = useState<DryRunReport | null>(null);
  const [isExecuting, setIsExecuting] = useState(false);

  useEffect(() => {
    const rootEl = document.documentElement;
    if (palette === 'alabaster') {
      rootEl.removeAttribute('data-palette');
    } else {
      rootEl.setAttribute('data-palette', palette);
    }
    try {
      window.localStorage.setItem('disklens.palette', palette);
    } catch {
      // ignore storage errors
    }
  }, [palette]);

  useEffect(() => {
    const rootEl = document.documentElement;
    if (theme === 'auto') {
      rootEl.removeAttribute('data-theme');
    } else {
      rootEl.setAttribute('data-theme', theme);
    }
    try {
      window.localStorage.setItem('disklens.theme', theme);
    } catch {
      // ignore storage errors
    }
  }, [theme]);

  const loadInitial = useCallback(async () => {
    setIsScanning(true);
    setErrorMsg(null);
    try {
      const cfg = await api.getConfig();
      setScanPath(cfg.defaultRoot);
      const latest = await api.getLatestScan();
      setScanResult(latest);
      setZoomPath(latest.rootNode.path);
      setSelectedPath(latest.rootNode.children[0]?.path ?? latest.rootNode.path);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Failed to load initial scan');
    } finally {
      setIsScanning(false);
    }
  }, []);

  useEffect(() => {
    void loadInitial();
  }, [loadInitial]);

  const handleScan = async (e?: React.FormEvent) => {
    e?.preventDefault();
    if (!scanPath.trim()) return;
    setIsScanning(true);
    setErrorMsg(null);
    setStatusMsg(null);
    try {
      const res = await api.runScan(scanPath.trim());
      setScanResult(res);
      setZoomPath(res.rootNode.path);
      setSelectedPath(res.rootNode.children[0]?.path ?? res.rootNode.path);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Scan failed');
    } finally {
      setIsScanning(false);
    }
  };

  useEffect(() => {
    if (activeTab === 'diff' && scanResult) {
      void api.getDiff(diffWindow, scanResult.summary.rootPath).then(setDiffReport).catch(() => {});
    }
    if (activeTab === 'apps' && !appsReport) {
      void api.getAppsAndOrphans().then(setAppsReport).catch(() => {});
    }
  }, [activeTab, diffWindow, scanResult, appsReport]);

  useEffect(() => {
    if (!collectorOpen || stagedActions.length === 0) {
      setDryRunReport(null);
      return;
    }
    void api.dryRunCollector(stagedActions, skipTrash).then(setDryRunReport).catch(() => {});
  }, [collectorOpen, stagedActions, skipTrash]);

  const zoomedNode = useMemo(() => {
    if (!scanResult) return null;
    return findNodeByPath(scanResult.rootNode, zoomPath) ?? scanResult.rootNode;
  }, [scanResult, zoomPath]);

  const selectedNode = useMemo(() => {
    if (!scanResult) return null;
    return findNodeByPath(scanResult.rootNode, selectedPath) ?? zoomedNode ?? scanResult.rootNode;
  }, [scanResult, selectedPath, zoomedNode]);

  const breadcrumbs = useMemo(() => {
    if (!scanResult || !zoomedNode) return [];
    return resolvePathTrail(scanResult.rootNode, zoomedNode.path);
  }, [scanResult, zoomedNode]);

  const stagedPathSet = useMemo(() => new Set(stagedActions.map((a) => a.path)), [stagedActions]);

  const handleStage = (action: CollectorAction) => {
    setStagedActions((prev) => stageAction(prev, action));
  };

  const handleRunDuplicates = async (customMinSize?: number) => {
    const target = scanPath.trim() || scanResult?.summary.rootPath;
    if (!target) return;
    setIsScanningDupes(true);
    setErrorMsg(null);
    try {
      const rep = await api.findDuplicates(target, customMinSize ?? dupeMinSize);
      setDupeReport(rep);
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Duplicate scan failed');
    } finally {
      setIsScanningDupes(false);
    }
  };

  const handleExecuteCollector = async (confirmPermanent: boolean) => {
    if (stagedActions.length === 0) return;
    setIsExecuting(true);
    setErrorMsg(null);
    try {
      const res = await api.executeCollector(stagedActions, skipTrash, confirmPermanent);
      setCollectorOpen(false);
      setStagedActions([]);
      setStatusMsg(
        `Cleanup complete: reclaimed ${formatBytes(res.totalReclaimedBytes)} (${res.succeededCount} succeeded, ${res.failedCount} failed).`
      );
      if (scanPath.trim()) {
        const refreshed = await api.runScan(scanPath.trim());
        setScanResult(refreshed);
        setZoomPath(refreshed.rootNode.path);
        setSelectedPath(refreshed.rootNode.children[0]?.path ?? refreshed.rootNode.path);
      }
      if (activeTab === 'apps') {
        const refreshedApps = await api.getAppsAndOrphans();
        setAppsReport(refreshedApps);
      }
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Cleanup execution failed');
    } finally {
      setIsExecuting(false);
    }
  };

  // Spacebar Quick Look on non-directory selected node when not typing in an input
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.code === 'Space' && selectedNode && !selectedNode.isDirectory) {
        const tag = (e.target as HTMLElement | null)?.tagName;
        if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'BUTTON') return;
        e.preventDefault();
        void api.quickLook(selectedNode.path);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [selectedNode]);

  return (
    <div className="app-shell">
      <header className="topbar">
        <div className="topbar-inner">
          <div className="brand">
            <svg width="24" height="24" viewBox="0 0 128 128" fill="none" aria-hidden="true">
              <rect x="6" y="6" width="116" height="116" rx="28" fill="#18181B" />
              <ellipse cx="64" cy="84" rx="34" ry="13" fill="#3B82F6" fillOpacity="0.28" stroke="#60A5FA" strokeWidth="3.5" />
              <ellipse cx="64" cy="65" rx="34" ry="13" fill="#14B8A6" fillOpacity="0.32" stroke="#2DD4BF" strokeWidth="3.5" />
              <ellipse cx="64" cy="46" rx="34" ry="13" fill="#F8FAFC" fillOpacity="0.92" stroke="#FFFFFF" strokeWidth="3" />
              <ellipse cx="64" cy="46" rx="10" ry="3.8" fill="#18181B" />
            </svg>
            <span>DiskLens</span>
          </div>

          <form className="scan-form" onSubmit={handleScan}>
            <input
              type="text"
              className="path-input"
              aria-label="Directory path to scan"
              value={scanPath}
              onChange={(e) => setScanPath(e.target.value)}
              placeholder="/Users/you"
            />
            <button type="submit" className="btn btn-primary" disabled={isScanning}>
              {isScanning ? 'Scanning…' : 'Scan'}
            </button>
          </form>

          <div className="topbar-controls">
            <div className="segmented" role="group" aria-label="Accounting mode">
              <button
                type="button"
                aria-pressed={sizeMode === 'physical'}
                onClick={() => setSizeMode('physical')}
              >
                Physical
              </button>
              <button
                type="button"
                aria-pressed={sizeMode === 'logical'}
                onClick={() => setSizeMode('logical')}
              >
                Logical
              </button>
            </div>

            <select
              className="theme-select"
              aria-label="Color palette"
              value={palette}
              onChange={(e) => setPalette(e.target.value as typeof palette)}
            >
              <option value="alabaster">Alabaster &amp; Cobalt</option>
              <option value="graphite">Graphite &amp; Glacier</option>
              <option value="linen">Warm Linen &amp; Terracotta</option>
              <option value="nordic">Nordic Slate &amp; Sage</option>
              <option value="iris">Obsidian &amp; Iris</option>
              <option value="titanium">Titanium &amp; Signal</option>
            </select>

            <select
              className="theme-select"
              aria-label="Appearance mode"
              value={theme}
              onChange={(e) => setTheme(e.target.value as typeof theme)}
            >
              <option value="auto">Auto</option>
              <option value="light">Light</option>
              <option value="dark">Dark</option>
            </select>

            <button
              type="button"
              className="btn btn-primary"
              onClick={() => setCollectorOpen(true)}
            >
              Collector ({stagedActions.length}) ·{' '}
              <span className="tabular">{formatBytes(totalStagedBytes(stagedActions))}</span>
            </button>
          </div>
        </div>
      </header>

      <main className="workspace">
        {errorMsg && <div className="error-banner" role="alert">{errorMsg}</div>}
        {statusMsg && (
          <div className="status-banner" role="status">
            <span>{statusMsg}</span>
            <button type="button" className="btn btn-sm" onClick={() => setStatusMsg(null)}>
              Dismiss
            </button>
          </div>
        )}

        {scanResult && (
          <HiddenSpaceBar
            summary={scanResult.summary}
            hiddenSpace={scanResult.hiddenSpace}
            onStageSnapshotPurge={handleStage}
          />
        )}

        <div className="tablist" role="tablist" aria-label="DiskLens views">
          {(
            [
              { id: 'map', label: 'Space map' },
              { id: 'dupes', label: `Duplicates (${dupeReport?.groupCount ?? 0})` },
              { id: 'diff', label: 'Growth diff' },
              { id: 'categories', label: `Smart categories (${scanResult?.categoryMatches.length ?? 0})` },
              { id: 'apps', label: 'Apps and orphans' }
            ] as const
          ).map((t) => (
            <button
              key={t.id}
              type="button"
              role="tab"
              className="tab-btn"
              aria-selected={activeTab === t.id}
              onClick={() => setActiveTab(t.id)}
            >
              {t.label}
            </button>
          ))}
        </div>

        {activeTab === 'map' && scanResult && zoomedNode && selectedNode && (
          <div className="map-layout">
            <section className="surface-panel" aria-label="Visual storage explorer">
              <div className="panel-header">
                <h1 className="panel-title">Storage map</h1>
                <div className="segmented" role="group" aria-label="Visualization mode">
                  <button
                    type="button"
                    aria-pressed={mapMode === 'sunburst'}
                    onClick={() => setMapMode('sunburst')}
                  >
                    Sunburst
                  </button>
                  <button
                    type="button"
                    aria-pressed={mapMode === 'treemap'}
                    onClick={() => setMapMode('treemap')}
                  >
                    Treemap
                  </button>
                  <button
                    type="button"
                    aria-pressed={mapMode === 'columns'}
                    onClick={() => setMapMode('columns')}
                  >
                    Columns
                  </button>
                </div>
              </div>

              <nav className="breadcrumbs" aria-label="Folder breadcrumbs">
                {breadcrumbs.map((crumb, idx) => (
                  <React.Fragment key={crumb.path}>
                    {idx > 0 && <span aria-hidden="true">/</span>}
                    <button
                      type="button"
                      className="crumb-btn"
                      onClick={() => {
                        setZoomPath(crumb.path);
                        setSelectedPath(crumb.path);
                      }}
                    >
                      {crumb.name}
                    </button>
                  </React.Fragment>
                ))}
              </nav>

              {mapMode === 'sunburst' && (
                <SunburstView
                  root={zoomedNode}
                  sizeMode={sizeMode}
                  selectedPath={selectedNode.path}
                  onSelect={(n) => setSelectedPath(n.path)}
                  onDrillDown={(n) => setZoomPath(n.path)}
                />
              )}

              {mapMode === 'treemap' && (
                <TreemapView
                  root={zoomedNode}
                  sizeMode={sizeMode}
                  selectedPath={selectedNode.path}
                  onSelect={(n) => setSelectedPath(n.path)}
                  onDrillDown={(n) => setZoomPath(n.path)}
                />
              )}

              {mapMode === 'columns' && (
                <MillerColumnsView
                  root={scanResult.rootNode}
                  sizeMode={sizeMode}
                  selectedPath={selectedNode.path}
                  onSelect={(n) => {
                    setSelectedPath(n.path);
                    if (n.isDirectory) setZoomPath(n.path);
                  }}
                />
              )}
            </section>

            <InspectorPanel
              node={selectedNode}
              sizeMode={sizeMode}
              isStaged={stagedPathSet.has(selectedNode.path)}
              onStage={handleStage}
              onReveal={(p) => void api.revealInFinder(p)}
              onQuickLook={(p) => void api.quickLook(p)}
            />
          </div>
        )}

        {activeTab === 'dupes' && (
          <DuplicatesView
            scanPath={scanPath || scanResult?.summary.rootPath || ''}
            minSizeBytes={dupeMinSize}
            onChangeMinSize={(bytes) => {
              setDupeMinSize(bytes);
              if (dupeReport) void handleRunDuplicates(bytes);
            }}
            report={dupeReport}
            isScanning={isScanningDupes}
            onRunScan={() => void handleRunDuplicates()}
            stagedPaths={stagedPathSet}
            onStage={handleStage}
            onReveal={(p) => void api.revealInFinder(p)}
            onQuickLook={(p) => void api.quickLook(p)}
          />
        )}

        {activeTab === 'diff' && (
          <GrowthDiffView
            report={diffReport}
            window={diffWindow}
            onChangeWindow={setDiffWindow}
            stagedPaths={stagedPathSet}
            onStage={handleStage}
          />
        )}

        {activeTab === 'categories' && scanResult && (
          <SmartCategoriesView
            matches={scanResult.categoryMatches}
            stagedPaths={stagedPathSet}
            onStage={handleStage}
          />
        )}

        {activeTab === 'apps' && (
          <AppsOrphansView
            report={appsReport}
            stagedPaths={stagedPathSet}
            onStage={handleStage}
          />
        )}
      </main>

      <CollectorDialog
        open={collectorOpen}
        actions={stagedActions}
        dryRunReport={dryRunReport}
        skipTrash={skipTrash}
        isExecuting={isExecuting}
        onToggleSkipTrash={setSkipTrash}
        onRemoveAction={(p, k) => setStagedActions((prev) => unstageAction(prev, p, k))}
        onClearAll={() => setStagedActions([])}
        onExecute={(confirmPermanent) => void handleExecuteCollector(confirmPermanent)}
        onClose={() => setCollectorOpen(false)}
      />
    </div>
  );
};
