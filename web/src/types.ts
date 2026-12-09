export type SafetyTier =
  | 'regenerable_cache'
  | 'safe_to_purge'
  | 'evict_local_only'
  | 'user_data_caution';

export type RuleCategory = 'developer' | 'ai' | 'containers' | 'macos' | 'cloud';

export interface RuleDefinition {
  id: string;
  name: string;
  category: RuleCategory;
  safetyTier: SafetyTier;
  pathPatterns: string[];
  plainEnglishReason: string;
  rebuildsAutomatically: boolean;
  evictOnly: boolean;
  cliHint?: string | null;
}

export interface RuleMatch {
  id?: string;
  rule: RuleDefinition;
  matchedPath: string;
  physicalBytes: number;
  logicalBytes: number;
  lastAccessedAt?: number | null;
  itemCount: number;
}

export interface FileNode {
  id?: string;
  name: string;
  path: string;
  isDirectory: boolean;
  physicalBytes: number;
  logicalBytes: number;
  cloneSavingsBytes: number;
  fileCount: number;
  lastAccessedAt?: number | null;
  lastModifiedAt?: number | null;
  safetyTier?: SafetyTier | null;
  ruleId?: string | null;
  ruleName?: string | null;
  ruleReason?: string | null;
  evictOnly: boolean;
  children: FileNode[];
}

export interface LocalSnapshot {
  dateString: string;
  name: string;
}

export interface HiddenSpaceInfo {
  volumeTotalBytes: number;
  volumeAvailableBytes: number;
  volumeUsedBytes: number;
  purgeableBytes: number;
  localSnapshots: LocalSnapshot[];
  restrictedPathsCount: number;
}

export interface ScanSummary {
  rootPath: string;
  totalPhysicalBytes: number;
  totalLogicalBytes: number;
  cloneSavingsBytes: number;
  hardLinkDedupeBytes: number;
  fileCount: number;
  directoryCount: number;
  durationMs: number;
  scannedAt: number;
}

export interface ScanResult {
  summary: ScanSummary;
  rootNode: FileNode;
  categoryMatches: RuleMatch[];
  hiddenSpace: HiddenSpaceInfo;
}

export interface GrowthDiffEntry {
  path: string;
  name: string;
  previousBytes: number;
  currentBytes: number;
  deltaBytes: number;
  percentChange: number;
  safetyTier?: SafetyTier | null;
  ruleName?: string | null;
}

export interface GrowthDiffReport {
  window: string;
  rootPath: string;
  fromTimestamp?: number | null;
  toTimestamp?: number | null;
  totalDeltaBytes: number;
  entries: GrowthDiffEntry[];
  snapshotCount: number;
  dbSizeBytes: number;
}

export interface AssociatedArtifact {
  kind: string;
  path: string;
  physicalBytes: number;
}

export interface AppBundleInfo {
  name: string;
  bundleId: string;
  version?: string | null;
  appPath: string;
  appBytes: number;
  associatedPaths: AssociatedArtifact[];
  totalBytes: number;
}

export interface OrphanItem {
  name: string;
  bundleId: string;
  path: string;
  category: string;
  physicalBytes: number;
  lastModifiedAt?: number | null;
}

export interface AppsAndOrphansReport {
  apps: AppBundleInfo[];
  orphans: OrphanItem[];
}

export type CollectorActionKind = 'trash' | 'delete' | 'evict' | 'purge_snapshot';

export interface CollectorAction {
  kind: CollectorActionKind;
  path: string;
  label: string;
  estimatedBytes: number;
  safetyTier?: SafetyTier | null;
}

export interface BlockedAction {
  path: string;
  reason: string;
}

export interface DryRunReport {
  approvedActions: CollectorAction[];
  blockedActions: BlockedAction[];
  totalEstimatedBytes: number;
  cliCommands: string[];
}

export interface ActionExecutionItem {
  path: string;
  kind: CollectorActionKind;
  succeeded: boolean;
  reclaimedBytes: number;
  message: string;
}

export interface CleanupExecutionResult {
  results: ActionExecutionItem[];
  totalReclaimedBytes: number;
  succeededCount: number;
  failedCount: number;
}

export interface DuplicateFileItem {
  path: string;
  name: string;
  directory: string;
  logicalBytes: number;
  physicalBytes: number;
  lastModifiedAt?: number | null;
  isAPFSClone: boolean;
  isSuggestedKeep: boolean;
}

export interface DuplicateGroup {
  sha256: string;
  fileSizeBytes: number;
  physicalBytesPerCopy: number;
  reclaimableBytes: number;
  apfsCloneCount: number;
  files: DuplicateFileItem[];
}

export interface DuplicateScanReport {
  rootPath: string;
  minSizeBytes: number;
  scannedFilesCount: number;
  candidateFilesCount: number;
  hashedFilesCount: number;
  groupCount: number;
  totalDuplicateFiles: number;
  totalReclaimableBytes: number;
  apfsCloneCount: number;
  durationMs: number;
  groups: DuplicateGroup[];
}

export type SizeMode = 'physical' | 'logical';
export type WorkspaceTab = 'map' | 'dupes' | 'diff' | 'categories' | 'apps';
export type MapMode = 'sunburst' | 'treemap' | 'columns';
