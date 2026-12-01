import { useState } from 'react';
import { getFines, getLoans, issueBook, payFine, renewBook, returnBook } from '../services/apiService';
import { useApi } from '../hooks/useApi';
import { ErrorLine, Panel, Spinner, Th, btnCls, fmtDate, fmtRs, inputCls, smallBtnCls } from './ui';

const TABS = [
  { id: 'issue', label: 'Issue', proc: 'sp_issue_book' },
  { id: 'return', label: 'Return', proc: 'sp_return_book' },
  { id: 'renew', label: 'Renew', proc: 'sp_renew_book' },
  { id: 'pay', label: 'Pay fine', proc: 'sp_pay_fine' },
];

const ERROR_HINT = {
  422: 'The stored procedure refused it and rolled back. Nothing was changed.',
  409: 'Another request held the row lock. Nothing was changed. Safe to retry.',
  400: 'Check the values you typed.',
  503: 'The API cannot talk to MySQL. Check the backend terminal.',
  0: 'Start the backend: cd library-backend && npm start',
};

function NumberField({ label, value, onChange, placeholder, disabled, step }) {
  return (
    <label className="block">
      <span className="mb-1 block text-xs uppercase tracking-wider text-mute">{label}</span>
      <input type="number" min="1" step={step} value={value} onChange={onChange}
        placeholder={placeholder} disabled={disabled} className={inputCls} />
    </label>
  );
}

const stamp = () => new Date().toLocaleTimeString('en-GB', { hour12: false });

function describe(kind, r) {
  switch (kind) {
    case 'issue': return `Issue #${r.issue_id} created · copy ${r.copy_id} → member ${r.member_id} · due ${fmtDate(r.due_date)}`;
    case 'return': return r.fine > 0
      ? `Issue #${r.issue_id} returned ${r.days_late} day(s) late · trigger raised a fine of ${fmtRs(r.fine)}`
      : `Issue #${r.issue_id} returned on time · no fine`;
    case 'renew': return `Issue #${r.issue_id} renewed · new due date ${fmtDate(r.due_date)}`;
    case 'pay': return `Fine #${r.fine_id}: paid ${fmtRs(r.amount)} by ${r.mode} · balance ${fmtRs(r.balance)} · status ${r.status}`;
    default: return 'Done';
  }
}

export default function CirculationDesk() {
  const [tab, setTab] = useState('issue');
  const [form, setForm] = useState({ member_id: '', copy_id: '', issue_id: '', fine_id: '', amount: '', mode: 'CASH' });
  const [state, setState] = useState({ status: 'idle', result: null, error: null, kind: null });
  const [log, setLog] = useState([]);
  const loans = useApi(getLoans);
  const fines = useApi(getFines);

  const set = (k) => (e) => setForm((f) => ({ ...f, [k]: e.target.value }));
  const pushLog = (kind, text) =>
    setLog((l) => [{ id: crypto.randomUUID(), kind, text, t: stamp() }, ...l].slice(0, 14));

  async function run(kind, label, fn) {
    if (state.status === 'loading') return;
    setState({ status: 'loading', result: null, error: null, kind });
    pushLog('info', `CALL ${label}`);
    try {
      const result = await fn();
      setState({ status: 'success', result, error: null, kind });
      pushLog('ok', `COMMIT · ${describe(kind, result)}`);
      loans.refetch();
      fines.refetch();
    } catch (error) {
      setState({ status: 'error', result: null, error, kind });
      pushLog('err', `ROLLBACK · ${error.message}`);
    }
  }

  const submit = (e) => {
    e.preventDefault();
    if (tab === 'issue') run('issue', `sp_issue_book(${form.member_id}, ${form.copy_id})`, () => issueBook(form.member_id, form.copy_id));
    if (tab === 'return') run('return', `sp_return_book(${form.issue_id})`, () => returnBook(form.issue_id));
    if (tab === 'renew') run('renew', `sp_renew_book(${form.issue_id})`, () => renewBook(form.issue_id));
    if (tab === 'pay') run('pay', `sp_pay_fine(${form.fine_id}, ${form.amount}, '${form.mode}')`, () => payFine(form.fine_id, form.amount, form.mode));
  };

  const loading = state.status === 'loading';
  const ready = {
    issue: form.member_id && form.copy_id,
    return: form.issue_id,
    renew: form.issue_id,
    pay: form.fine_id && form.amount,
  }[tab];

  // A plain function (not a component), so React keeps the same <input> between renders.
  const field = (label, k, placeholder) => (
    <NumberField key={k} label={label} value={form[k]} onChange={set(k)} placeholder={placeholder}
      disabled={loading} step={k === 'amount' ? '0.01' : '1'} />
  );

  return (
    <div className="grid gap-4">
      <div className="grid gap-4 lg:grid-cols-3">
        <Panel title="Circulation desk · stored procedures" className="lg:col-span-2">
          <div role="tablist" className="mb-4 flex gap-1 border-b border-line">
            {TABS.map((t) => (
              <button key={t.id} role="tab" aria-selected={tab === t.id} onClick={() => setTab(t.id)}
                className={`-mb-px border-b-2 px-4 py-2 text-sm font-semibold ${tab === t.id
                  ? 'border-amber text-amber' : 'border-transparent text-mute hover:text-paper'}`}>
                {t.label}
              </button>
            ))}
          </div>

          <form onSubmit={submit} className="grid items-end gap-3 sm:grid-cols-[1fr_1fr_auto]">
            {tab === 'issue' && (<>
              {field('Member ID', 'member_id', 'e.g. 3')}
              {field('Copy ID', 'copy_id', 'e.g. 3')}
            </>)}
            {(tab === 'return' || tab === 'renew') && (<>
              {field('Issue ID', 'issue_id', 'pick from Books on loan')}
              <div className="hidden sm:block" />
            </>)}
            {tab === 'pay' && (<>
              {field('Fine ID', 'fine_id', 'pick from Unpaid fines')}
              <div className="grid grid-cols-[1fr_auto] gap-2">
                {field('Amount (₹)', 'amount', '10')}
                <label className="block">
                  <span className="mb-1 block text-xs uppercase tracking-wider text-mute">Mode</span>
                  <select value={form.mode} onChange={set('mode')} disabled={loading} className={inputCls}>
                    <option>CASH</option><option>UPI</option><option>CARD</option>
                  </select>
                </label>
              </div>
            </>)}
            <button type="submit" disabled={loading || !ready} className={btnCls + ' min-w-36'}>
              {loading ? 'Running…' : `CALL ${TABS.find((t) => t.id === tab).proc}`}
            </button>
          </form>

          <div className="mt-4 min-h-28">
            {state.status === 'idle' && (
              <div className="rounded border border-dashed border-line p-4 text-sm text-mute">
                Fill in the IDs, or use the buttons in the tables below. Member and copy IDs are on the Members and Catalogue pages.
              </div>
            )}
            {loading && (
              <div className="flex items-center gap-2 rounded border border-amber/50 bg-amber/5 p-4 text-sm text-amber">
                <Spinner /> Transaction in progress: locking rows, checking rules…
              </div>
            )}
            {state.status === 'success' && (
              <div className="rounded border border-ok/50 bg-ok/10 p-4">
                <div className="font-display text-base font-bold text-ok">✓ Committed</div>
                <p className="mt-1 text-sm text-paper">{describe(state.kind, state.result)}</p>
              </div>
            )}
            {state.status === 'error' && (
              <div className="rounded border border-bad/60 bg-bad/10 p-4">
                <div className="font-display text-base font-bold text-bad">
                  ✕ Refused{state.error.status ? ` · HTTP ${state.error.status}` : ''} · {state.error.code}
                </div>
                <p className="mt-1 text-sm text-paper">{state.error.message}</p>
                <p className="mt-1 text-xs text-mute">{ERROR_HINT[state.error.status] ?? 'Unexpected error.'}</p>
              </div>
            )}
          </div>
        </Panel>

        <Panel title="Session log">
          <ul className="max-h-80 space-y-1.5 overflow-y-auto font-mono text-xs">
            {log.length === 0 && <li className="text-mute">No activity yet.</li>}
            {log.map((l) => (
              <li key={l.id} className={l.kind === 'ok' ? 'text-ok' : l.kind === 'err' ? 'text-bad' : 'text-amber'}>
                <span className="text-mute">{l.t}</span> {l.text}
              </li>
            ))}
          </ul>
        </Panel>
      </div>

      <div className="grid gap-4 min-[1800px]:grid-cols-2">
        <Panel title="Books on loan" right={loans.loading && <Spinner />}>
          {loans.error && <ErrorLine error={loans.error} onRetry={loans.refetch} />}
          <div className="max-h-[26rem] overflow-auto">
            <table className="w-full min-w-[560px] text-sm">
              <thead className="sticky top-0 border-b border-line bg-panel">
                <tr><Th>Issue</Th><Th>Member</Th><Th>Book</Th><Th>Due</Th><Th right>Actions</Th></tr>
              </thead>
              <tbody>
                {loans.data?.map((l) => (
                  <tr key={l.issue_id} className="border-b border-line/60 hover:bg-raised">
                    <td className="py-1.5 pr-4 font-mono text-mute">#{l.issue_id}</td>
                    <td className="whitespace-nowrap py-1.5 pr-4">{l.member}</td>
                    <td className="max-w-80 truncate py-1.5 pr-4" title={l.title}>{l.title}</td>
                    <td className={`py-1.5 pr-4 whitespace-nowrap ${l.days_left < 0 ? 'text-bad' : 'text-mute'}`}>
                      {fmtDate(l.due_date)}{l.days_left < 0 && ` · ${-l.days_left}d late`}
                    </td>
                    <td className="py-1.5 text-right whitespace-nowrap">
                      <button className={smallBtnCls} disabled={loading}
                        onClick={() => run('return', `sp_return_book(${l.issue_id})`, () => returnBook(l.issue_id))}>Return</button>{' '}
                      <button className={smallBtnCls} disabled={loading}
                        onClick={() => run('renew', `sp_renew_book(${l.issue_id})`, () => renewBook(l.issue_id))}>Renew</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>

        <Panel title="Unpaid fines" right={fines.loading && <Spinner />}>
          {fines.error && <ErrorLine error={fines.error} onRetry={fines.refetch} />}
          <div className="max-h-[26rem] overflow-auto">
            <table className="w-full min-w-[520px] text-sm">
              <thead className="sticky top-0 border-b border-line bg-panel">
                <tr><Th>Fine</Th><Th>Member</Th><Th right>Amount</Th><Th right>Balance</Th><Th right> </Th></tr>
              </thead>
              <tbody>
                {fines.data?.length === 0 && (
                  <tr><td colSpan={5} className="py-4 text-center text-mute">No unpaid fines.</td></tr>
                )}
                {fines.data?.map((f) => (
                  <tr key={f.fine_id} className="border-b border-line/60 hover:bg-raised">
                    <td className="py-1.5 pr-4 font-mono text-mute">#{f.fine_id}</td>
                    <td className="py-1.5 pr-4">{f.member}<span className="block text-xs text-mute">{f.days_late} day(s) late · {f.status.toLowerCase()}</span></td>
                    <td className="py-1.5 pr-4 text-right tabular-nums">{fmtRs(f.amount)}</td>
                    <td className="py-1.5 pr-4 text-right font-semibold text-bad tabular-nums">{fmtRs(f.balance)}</td>
                    <td className="py-1.5 text-right">
                      <button className={smallBtnCls} disabled={loading} onClick={() => {
                        setTab('pay');
                        setForm((fm) => ({ ...fm, fine_id: String(f.fine_id), amount: String(f.balance) }));
                      }}>Pay…</button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </Panel>
      </div>
    </div>
  );
}
