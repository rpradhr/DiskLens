import React, { useEffect, useRef, useState } from 'react';
import type { CollectorAction, DryRunReport } from '../types';
import { formatBytes } from '../lib/format';
import { totalStagedBytes } from '../lib/collector';

interface CollectorDialogProps {
  open: boolean;
  actions: CollectorAction[];
  dryRunReport: DryRunReport | null;
  skipTrash: boolean;
  isExecuting: boolean;
  onToggleSkipTrash: (next: boolean) => void;
  onRemoveAction: (path: string, kind: CollectorAction['kind']) => void;
  onClearAll: () => void;
  onExecute: (confirmPermanent: boolean) => void;
  onClose: () => void;
}

export const CollectorDialog: React.FC<CollectorDialogProps> = ({
  open,
  actions,
  dryRunReport,
  skipTrash,
  isExecuting,
  onToggleSkipTrash,
  onRemoveAction,
  onClearAll,
  onExecute,
  onClose
}) => {
  const dialogRef = useRef<HTMLDialogElement>(null);
  const [confirmPermanentChecked, setConfirmPermanentChecked] = useState(false);

  useEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    if (open && !dialog.open) {
      setConfirmPermanentChecked(false);
      dialog.showModal();
    } else if (!open && dialog.open) {
      dialog.close();
    }
  }, [open]);

  const totalBytes = dryRunReport?.totalEstimatedBytes ?? totalStagedBytes(actions);

  return (
    <dialog
      ref={dialogRef}
      aria-labelledby="collector-dialog-title"
      onClose={() => onClose()}
    >
      <h1 id="collector-dialog-title">
        Collector dry-run review ({actions.length} {actions.length === 1 ? 'item' : 'items'})
      </h1>
      <p style={{ margin: '0 0 0.75rem', fontSize: 'var(--text-sm)', color: 'var(--text-muted)' }}>
        Estimated space to reclaim:{' '}
        <strong className="tabular" style={{ color: 'var(--text)' }}>
          {formatBytes(totalBytes)}
        </strong>
      </p>

      {actions.length === 0 ? (
        <p style={{ color: 'var(--text-muted)' }}>
          Your Collector basket is empty. Stage items from Space map, Growth diff, or Smart categories.
        </p>
      ) : (
        <>
          <div className="table-wrapper" style={{ maxBlockSize: '220px' }}>
            <table>
              <thead>
                <tr>
                  <th>Item</th>
                  <th>Action</th>
                  <th>Size</th>
                  <th></th>
                </tr>
              </thead>
              <tbody>
                {actions.map((act) => (
                  <tr key={`${act.kind}::${act.path}`}>
                    <th>
                      <div>{act.label}</div>
                      <div className="mono" style={{ color: 'var(--text-muted)', fontWeight: 400 }}>
                        {act.path}
                      </div>
                    </th>
                    <td>{act.kind === 'evict' ? 'Evict local' : act.kind === 'purge_snapshot' ? 'Purge snapshot' : skipTrash ? 'Permanent delete' : 'Move to Trash'}</td>
                    <td className="tabular">{formatBytes(act.estimatedBytes)}</td>
                    <td>
                      <button
                        type="button"
                        className="btn btn-sm"
                        onClick={() => onRemoveAction(act.path, act.kind)}
                      >
                        Remove
                      </button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          {dryRunReport && dryRunReport.blockedActions.length > 0 && (
            <div className="error-banner" style={{ marginTop: '0.75rem' }}>
              Blocked by safety guard: {dryRunReport.blockedActions.map((b) => `${b.path} (${b.reason})`).join('; ')}
            </div>
          )}

          {dryRunReport && dryRunReport.cliCommands.length > 0 && (
            <div>
              <p style={{ margin: '0.75rem 0 0.25rem', fontSize: 'var(--text-sm)', fontWeight: 600 }}>
                Exact command preview
              </p>
              <pre className="cli-preview">{dryRunReport.cliCommands.join('\n')}</pre>
            </div>
          )}

          <div style={{ display: 'flex', flexDirection: 'column', gap: '0.5rem', marginTop: '0.75rem' }}>
            <label style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', fontSize: 'var(--text-sm)' }}>
              <input
                type="checkbox"
                checked={skipTrash}
                onChange={(e) => {
                  onToggleSkipTrash(e.target.checked);
                  if (!e.target.checked) setConfirmPermanentChecked(false);
                }}
              />
              Skip macOS Trash (permanent deletion, irreversible)
            </label>

            {skipTrash && (
              <label style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', fontSize: 'var(--text-sm)', color: 'var(--danger)' }}>
                <input
                  type="checkbox"
                  checked={confirmPermanentChecked}
                  onChange={(e) => setConfirmPermanentChecked(e.target.checked)}
                />
                I understand these items will be permanently deleted without Trash recovery
              </label>
            )}
          </div>
        </>
      )}

      <div className="dialog-actions">
        {actions.length > 0 && (
          <button type="button" className="btn" onClick={onClearAll}>
            Clear basket
          </button>
        )}
        <form method="dialog" style={{ display: 'inline' }}>
          <button type="submit" className="btn" autoFocus>
            Cancel
          </button>
        </form>
        {actions.length > 0 && (
          <button
            type="button"
            className={`btn ${skipTrash ? 'btn-danger' : 'btn-primary'}`}
            disabled={
              isExecuting ||
              (dryRunReport?.approvedActions.length ?? actions.length) === 0 ||
              (skipTrash && !confirmPermanentChecked)
            }
            onClick={() => onExecute(confirmPermanentChecked)}
          >
            {isExecuting
              ? 'Running cleanup…'
              : skipTrash
                ? 'Permanently delete'
                : 'Move to Trash'}
          </button>
        )}
      </div>
    </dialog>
  );
};
