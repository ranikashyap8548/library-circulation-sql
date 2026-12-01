import { useState } from 'react';
import { getAudit } from '../services/apiService';
import { useApi } from '../hooks/useApi';
import { Badge, ErrorLine, Panel, Spinner, Th, fmtDateTime, smallBtnCls } from './ui';

const LIMIT = 15;

export default function AuditLog() {
  const [page, setPage] = useState(1);
  const { data, error, loading, refetch } = useApi(() => getAudit(page, LIMIT), [page]);
  const totalPages = data?.total_pages ?? 1;

  return (
    <Panel
      title="Audit log · written by triggers"
      right={
        <span className="flex items-center gap-3 text-xs text-mute">
          {loading && <Spinner />}
          {data ? `${data.total} entries` : '…'}
          <button className={smallBtnCls} onClick={refetch} disabled={loading}>Refresh</button>
        </span>
      }
    >
      {error && <ErrorLine error={error} onRetry={refetch} />}

      <div className="overflow-x-auto">
        <table className="w-full min-w-[760px] text-sm">
          <thead className="border-b border-line">
            <tr><Th>#</Th><Th>When</Th><Th>Table</Th><Th>Action</Th><Th>Record</Th><Th>Details</Th></tr>
          </thead>
          <tbody className={loading ? 'opacity-50' : ''}>
            {data?.data.map((r) => (
              <tr key={r.log_id} className="border-b border-line/60 hover:bg-raised">
                <td className="py-1.5 pr-4 font-mono text-mute">{r.log_id}</td>
                <td className="whitespace-nowrap py-1.5 pr-4 text-mute">{fmtDateTime(r.logged_at)}</td>
                <td className="py-1.5 pr-4 font-mono text-xs">{r.table_name}</td>
                <td className="py-1.5 pr-4"><Badge>{r.action}</Badge></td>
                <td className="py-1.5 pr-4 font-mono text-mute">{r.record_id ?? '—'}</td>
                <td className="py-1.5 text-paper">{r.details}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="mt-3 flex items-center justify-between">
        <span className="text-xs text-mute">Page {page} of {totalPages}</span>
        <div className="flex gap-2">
          <button className={smallBtnCls} onClick={() => setPage(1)} disabled={page === 1 || loading}>« First</button>
          <button className={smallBtnCls} onClick={() => setPage((p) => p - 1)} disabled={page === 1 || loading}>‹ Prev</button>
          <button className={smallBtnCls} onClick={() => setPage((p) => p + 1)} disabled={page >= totalPages || loading}>Next ›</button>
        </div>
      </div>
    </Panel>
  );
}
