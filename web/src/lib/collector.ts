import type { CollectorAction, FileNode } from '../types';

export function stageAction(existing: CollectorAction[], next: CollectorAction): CollectorAction[] {
  const key = `${next.kind}::${next.path}`;
  if (existing.some((item) => `${item.kind}::${item.path}` === key)) {
    return existing;
  }
  return [...existing, next];
}

export function unstageAction(existing: CollectorAction[], path: string, kind: CollectorAction['kind']): CollectorAction[] {
  return existing.filter((item) => !(item.path === path && item.kind === kind));
}

export function totalStagedBytes(actions: CollectorAction[]): number {
  return actions.reduce((sum, item) => sum + Math.max(0, item.estimatedBytes), 0);
}

export function actionFromNode(node: FileNode): CollectorAction {
  return {
    kind: node.evictOnly ? 'evict' : 'trash',
    path: node.path,
    label: node.ruleName ?? node.name,
    estimatedBytes: node.physicalBytes,
    safetyTier: node.safetyTier ?? null
  };
}
