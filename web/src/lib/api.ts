import type {
  AppsAndOrphansReport,
  CleanupExecutionResult,
  CollectorAction,
  DryRunReport,
  DuplicateScanReport,
  GrowthDiffReport,
  HiddenSpaceInfo,
  RuleDefinition,
  ScanResult
} from '../types';

async function requestJSON<T>(url: string, init?: RequestInit): Promise<T> {
  const res = await fetch(url, {
    headers: { 'Content-Type': 'application/json' },
    ...init
  });
  if (!res.ok) {
    const text = await res.text();
    throw new Error(text || `HTTP ${res.status}`);
  }
  return res.json() as Promise<T>;
}

export const api = {
  getConfig: () => requestJSON<{ defaultRoot: string; dbPath: string; version: string }>('/api/config'),
  getLatestScan: () => requestJSON<ScanResult>('/api/scan/latest'),
  runScan: (path: string, maxDepth = 6) =>
    requestJSON<ScanResult>('/api/scan', {
      method: 'POST',
      body: JSON.stringify({ path, maxDepth, recordHistory: true })
    }),
  getVolume: () => requestJSON<HiddenSpaceInfo>('/api/volume'),
  getDiff: (window: string, root: string) =>
    requestJSON<GrowthDiffReport>(`/api/diff?window=${encodeURIComponent(window)}&root=${encodeURIComponent(root)}`),
  getAppsAndOrphans: () => requestJSON<AppsAndOrphansReport>('/api/apps'),
  findDuplicates: (path: string, minSizeBytes = 1048576) =>
    requestJSON<DuplicateScanReport>('/api/duplicates', {
      method: 'POST',
      body: JSON.stringify({ path, minSizeBytes, maxGroups: 300, skipAppBundles: true })
    }),
  getRules: () => requestJSON<RuleDefinition[]>('/api/rules'),
  dryRunCollector: (actions: CollectorAction[], skipTrash: boolean) =>
    requestJSON<DryRunReport>('/api/collector/dry-run', {
      method: 'POST',
      body: JSON.stringify({ actions, skipTrash })
    }),
  executeCollector: (actions: CollectorAction[], skipTrash: boolean, confirmPermanentDelete: boolean) =>
    requestJSON<CleanupExecutionResult>('/api/collector/execute', {
      method: 'POST',
      body: JSON.stringify({ actions, skipTrash, confirmPermanentDelete })
    }),
  revealInFinder: (path: string) =>
    requestJSON<{ ok: boolean }>('/api/system/reveal', {
      method: 'POST',
      body: JSON.stringify({ path })
    }),
  quickLook: (path: string) =>
    requestJSON<{ ok: boolean }>('/api/system/quicklook', {
      method: 'POST',
      body: JSON.stringify({ path })
    })
};
