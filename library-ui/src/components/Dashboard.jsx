import { useState } from 'react';
import { Bar, BarChart, CartesianGrid, Legend, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts';
import { getMonthly, getOverdue, getPopular, getStats, markOverdue } from '../services/apiService';
import { useApi } from '../hooks/useApi';
import { ErrorLine, Panel, Spinner, StatTile, Th, btnCls, fmtDate, fmtRs } from './ui';

// Validated (dataviz validator, dark mode, surface #16233a): lightness band,
// chroma floor, CVD dE 25.8, normal-vision dE 28.2, contrast >= 3:1.
const SERIES = [
  { key: 'issues', name: 'Issued', color: '#c98a1e' },
  { key: 'returns', name: 'Returned', color: '#4a86d8' },
];

function ChartTooltip({ active, payload, label }) {
  if (!active || !payload?.length) return null;
  const row = payload[0].payload;
  return (
    <div className="rounded border border-line bg-ink px-3 py-2 text-xs shadow-lg">
      <div className="mb-1 font-semibold text-paper">{row.month_name ?? label}</div>
      {SERIES.map((s) => (
        <div key={s.key} className="flex items-center gap-2 text-mute">
          <span className="inline-block h-2.5 w-2.5 rounded-sm" style={{ background: s.color }} />
          {s.name}: <span className="font-semibold text-paper tabular-nums">{row[s.key]}</span>
        </div>
      ))}
      <div className="mt-1 text-mute">Fines collected: <span className="text-paper">{fmtRs(row.fines_collected)}</span></div>
    </div>
  );
}

export default function Dashboard() {
  const stats = useApi(getStats);
  const monthly = useApi(getMonthly);
  const popular = useApi(() => getPopular(8));
  const overdue = useApi(getOverdue);
  const [job, setJob] = useState({ running: false, result: null, error: null });

  const runJob = async () => {
    setJob({ running: true, result: null, error: null });
    try {
      const res = await markOverdue();
      setJob({ running: false, result: res, error: null });
      overdue.refetch();
    } catch (error) {
      setJob({ running: false, result: null, error });
    }
  };

  const s = stats.data;

  return (
    <div className="grid gap-4">
      {stats.error && <ErrorLine error={stats.error} onRetry={stats.refetch} />}

      <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-6">
        <StatTile label="On shelf" value={s ? s.on_shelf : '…'} sub={s && `of ${s.copies} copies · ${s.titles} titles`} />
        <StatTile label="On loan" value={s ? s.on_loan : '…'} tone="accent" />
        <StatTile label="Overdue" value={s ? s.overdue : '…'} sub="past due date" tone={s?.overdue ? 'bad' : 'default'} />
        <StatTile label="Active members" value={s ? s.active_members : '…'} />
        <StatTile label="Fines owed" value={s ? fmtRs(s.fines_outstanding) : '…'} sub="unpaid balance" tone={s?.fines_outstanding ? 'bad' : 'default'} />
        <StatTile label="Fines collected" value={s ? fmtRs(s.fines_collected) : '…'} sub="all payments" />
      </div>

      <div className="grid gap-4 lg:grid-cols-3">
        <Panel title="Monthly circulation · vw_monthly_circulation" className="lg:col-span-2"
          right={monthly.loading && <Spinner />}>
          {monthly.error && <ErrorLine error={monthly.error} onRetry={monthly.refetch} />}
          <div className="h-72" role="img" aria-label="Bar chart of books issued and returned per month">
            <ResponsiveContainer width="100%" height="100%">
              <BarChart data={monthly.data ?? []} barGap={2} margin={{ top: 8, right: 8, left: -12, bottom: 0 }}>
                <CartesianGrid vertical={false} stroke="#2a3a55" strokeDasharray="0" />
                <XAxis dataKey="month_name" tick={{ fill: '#a9b6ca', fontSize: 12 }} axisLine={{ stroke: '#2a3a55' }} tickLine={false} />
                <YAxis allowDecimals={false} tick={{ fill: '#a9b6ca', fontSize: 12 }} axisLine={false} tickLine={false} />
                <Tooltip content={<ChartTooltip />} cursor={{ fill: 'rgba(246,242,234,0.06)' }} />
                <Legend wrapperStyle={{ fontSize: 12 }} iconType="square"
                  formatter={(value) => <span style={{ color: '#a9b6ca' }}>{value}</span>} />
                {SERIES.map((ser) => (
                  <Bar key={ser.key} dataKey={ser.key} name={ser.name} fill={ser.color}
                    radius={[4, 4, 0, 0]} maxBarSize={36} stroke="#16233a" strokeWidth={2} />
                ))}
              </BarChart>
            </ResponsiveContainer>
          </div>
          {monthly.data && (
            <table className="sr-only">
              <caption>Issues and returns per month</caption>
              <thead><tr><th>Month</th><th>Issued</th><th>Returned</th><th>Fines collected</th></tr></thead>
              <tbody>
                {monthly.data.map((m) => (
                  <tr key={m.month}><td>{m.month_name}</td><td>{m.issues}</td><td>{m.returns}</td><td>{m.fines_collected}</td></tr>
                ))}
              </tbody>
            </table>
          )}
        </Panel>

        <Panel title="Most borrowed · RANK()" right={popular.loading && <Spinner />}>
          {popular.error && <ErrorLine error={popular.error} onRetry={popular.refetch} />}
          <ol className="space-y-2">
            {popular.data?.map((b) => (
              <li key={b.book_id} className="flex items-baseline gap-3">
                <span className="w-6 shrink-0 text-right font-display text-lg font-bold text-amber">{b.popularity_rank}</span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-paper">{b.title}</span>
                  <span className="block truncate text-xs text-mute">{b.author}</span>
                </span>
                <span className="shrink-0 text-xs text-mute tabular-nums">{b.times_borrowed}×</span>
              </li>
            ))}
          </ol>
        </Panel>
      </div>

      <Panel
        title="Overdue books · vw_overdue_books"
        right={
          <div className="flex items-center gap-3">
            {job.result && <span className="text-xs text-ok">✓ Job done · {job.result.marked} newly flagged</span>}
            {job.error && <span className="text-xs text-bad">✕ {job.error.message}</span>}
            <button className={btnCls + ' !py-1 text-xs'} onClick={runJob} disabled={job.running}>
              {job.running ? 'Running…' : 'Run overdue job (cursor)'}
            </button>
          </div>
        }
      >
        {overdue.error && <ErrorLine error={overdue.error} onRetry={overdue.refetch} />}
        <div className="overflow-x-auto">
          <table className="w-full min-w-[760px] text-sm">
            <thead className="border-b border-line">
              <tr><Th>Issue</Th><Th>Member</Th><Th>Book</Th><Th>Due</Th><Th right>Days late</Th><Th right>Fine so far</Th></tr>
            </thead>
            <tbody className={overdue.loading ? 'opacity-50' : ''}>
              {overdue.data?.length === 0 && (
                <tr><td colSpan={6} className="py-4 text-center text-mute">No overdue books.</td></tr>
              )}
              {overdue.data?.map((o) => (
                <tr key={o.issue_id} className="border-b border-line/60 hover:bg-raised">
                  <td className="py-2 pr-4 font-mono text-mute">#{o.issue_id}</td>
                  <td className="py-2 pr-4">{o.member} <span className="text-xs text-mute">· {o.membership.toLowerCase()}</span></td>
                  <td className="py-2 pr-4">{o.book}</td>
                  <td className="py-2 pr-4 text-mute">{fmtDate(o.due_date)}</td>
                  <td className="py-2 pr-4 text-right font-semibold text-bad tabular-nums">{o.days_overdue}</td>
                  <td className="py-2 pr-4 text-right tabular-nums">{fmtRs(o.est_fine)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </Panel>
    </div>
  );
}
