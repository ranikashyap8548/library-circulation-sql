import { useState } from 'react';
import { getMemberReport, getMembers } from '../services/apiService';
import { useApi } from '../hooks/useApi';
import { Badge, ErrorLine, Panel, Spinner, Th, fmtDate, fmtRs } from './ui';

function Report({ id }) {
  const { data, error, loading, refetch } = useApi(() => getMemberReport(id), [id]);
  if (error) return <ErrorLine error={error} onRetry={refetch} />;
  if (!data) return <Spinner />;
  const p = data.profile;

  return (
    <div className={`space-y-4 text-sm ${loading ? 'opacity-50' : ''}`}>
      <div>
        <div className="font-display text-xl font-bold text-paper">{p.name}</div>
        <div className="text-mute">{p.email}</div>
        <div className="mt-2 flex flex-wrap gap-2">
          <Badge>{p.membership}</Badge><Badge>{p.status}</Badge>
        </div>
        <dl className="mt-3 grid grid-cols-[9rem_1fr] gap-y-1">
          <dt className="text-mute">Joined</dt><dd>{p.joined_on}</dd>
          <dt className="text-mute">Expires</dt><dd>{p.expires_on} <span className="text-mute">({p.days_to_expiry} days)</span></dd>
          <dt className="text-mute">Member for</dt><dd>{p.member_for_months} months</dd>
          <dt className="text-mute">Fines</dt>
          <dd>
            {fmtRs(data.fines.total_fine)} raised · {fmtRs(data.fines.total_paid)} paid ·{' '}
            <b className={data.fines.balance > 0 ? 'text-bad' : 'text-ok'}>{fmtRs(data.fines.balance)} owed</b>
          </dd>
        </dl>
      </div>

      <div>
        <h3 className="mb-1 text-xs font-semibold uppercase tracking-wider text-mute">Books in hand ({data.in_hand.length})</h3>
        {data.in_hand.length === 0 && <p className="text-mute">None.</p>}
        <ul className="space-y-1">
          {data.in_hand.map((b) => (
            <li key={b.issue_id} className="flex justify-between gap-3">
              <span className="truncate">#{b.issue_id} · {b.title}</span>
              <span className={`shrink-0 text-xs ${b.loan_state.includes('overdue') ? 'text-bad' : 'text-mute'}`}>{b.loan_state}</span>
            </li>
          ))}
        </ul>
      </div>

      <div>
        <h3 className="mb-1 text-xs font-semibold uppercase tracking-wider text-mute">History ({data.history.length})</h3>
        <ul className="space-y-1">
          {data.history.map((h) => (
            <li key={h.issue_id} className="flex justify-between gap-3">
              <span className="truncate">{h.title}</span>
              <span className="shrink-0 text-xs text-mute">
                {fmtDate(h.issue_date)} · {h.status.toLowerCase()}{h.days_late > 0 && ` · ${h.days_late}d late`}
              </span>
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}

export default function Members() {
  const members = useApi(getMembers);
  const [selected, setSelected] = useState(null);

  return (
    <div className="grid gap-4 xl:grid-cols-5">
      <Panel title="Members" className="xl:col-span-3"
        right={<span className="flex items-center gap-2 text-xs text-mute">{members.loading && <Spinner />}{members.data?.length ?? '…'} members</span>}>
        {members.error && <ErrorLine error={members.error} onRetry={members.refetch} />}
        <div className="overflow-x-auto">
          <table className="w-full min-w-[640px] text-sm">
            <thead className="border-b border-line">
              <tr><Th>ID</Th><Th>Name</Th><Th>Type</Th><Th right>Books</Th><Th right>Owes</Th><Th>Can borrow?</Th></tr>
            </thead>
            <tbody>
              {members.data?.map((m) => (
                <tr key={m.member_id} onClick={() => setSelected(m.member_id)}
                  className={`cursor-pointer border-b border-line/60 hover:bg-raised ${selected === m.member_id ? 'bg-raised' : ''}`}>
                  <td className="py-2 pr-4 font-mono text-amber">{m.member_id}</td>
                  <td className="py-2 pr-4">{m.name}</td>
                  <td className="py-2 pr-4 text-xs text-mute">{m.membership}</td>
                  <td className="py-2 pr-4 text-right tabular-nums">{m.books_in_hand}/{m.max_books}</td>
                  <td className={`py-2 pr-4 text-right tabular-nums ${m.fine_balance > 0 ? 'text-bad' : 'text-mute'}`}>{fmtRs(m.fine_balance)}</td>
                  <td className="py-2"><Badge>{m.borrowing_status}</Badge></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Panel>

      <Panel title="Member report · sp_member_report" className="xl:col-span-2">
        {selected ? <Report id={selected} /> : <p className="text-sm text-mute">Click a member to load their report.</p>}
      </Panel>
    </div>
  );
}
