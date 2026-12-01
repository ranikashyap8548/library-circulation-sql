export function Panel({ title, right, children, className = '' }) {
  return (
    <section className={`flex flex-col rounded-lg border border-line bg-panel ${className}`}>
      <header className="flex min-h-11 items-center justify-between gap-3 border-b border-line px-4 py-2">
        <h2 className="font-display text-xs font-bold uppercase tracking-widest text-mute">{title}</h2>
        {right}
      </header>
      <div className="min-h-0 flex-1 p-4">{children}</div>
    </section>
  );
}

export const Spinner = ({ className = '' }) => (
  <span
    role="status"
    aria-label="Loading"
    className={`inline-block h-3.5 w-3.5 animate-spin rounded-full border-2 border-amber border-t-transparent ${className}`}
  />
);

export const ErrorLine = ({ error, onRetry }) => (
  <div className="mb-3 flex items-center justify-between gap-3 rounded border border-bad/50 bg-bad/10 px-3 py-2 text-sm text-bad">
    <span>
      <b>✕ Error</b> · {error.status ? `HTTP ${error.status}` : 'Offline'} · {error.message}
    </span>
    {onRetry && (
      <button onClick={onRetry} className="shrink-0 rounded border border-bad/60 px-2 py-0.5 hover:bg-bad/10">
        Retry
      </button>
    )}
  </div>
);

export function StatTile({ label, value, sub, tone = 'default' }) {
  const color = tone === 'bad' ? 'text-bad' : tone === 'accent' ? 'text-amber' : 'text-paper';
  return (
    <div className="rounded-lg border border-line bg-panel px-4 py-3">
      <div className="text-xs uppercase tracking-wider text-mute">{label}</div>
      <div className={`mt-1 font-display text-3xl font-bold tabular-nums ${color}`}>{value}</div>
      {sub && <div className="mt-0.5 text-xs text-mute">{sub}</div>}
    </div>
  );
}

const BADGE = {
  ACTIVE: 'border-ok/50 text-ok',
  PAID: 'border-ok/50 text-ok',
  'CAN BORROW': 'border-ok/50 text-ok',
  ISSUED: 'border-amber/50 text-amber',
  PARTIAL: 'border-amber/50 text-amber',
  'AT LIMIT': 'border-amber/50 text-amber',
  RETURN: 'border-ok/50 text-ok',
  ISSUE: 'border-amber/50 text-amber',
  RENEW: 'border-series-returns/60 text-[#8fb4ea]',
  PAYMENT: 'border-ok/50 text-ok',
};

// A text label always travels with the colour, so status is never colour-alone.
export function Badge({ children }) {
  const key = String(children);
  const style = BADGE[key] ?? (/BLOCKED|OVERDUE|UNPAID|EXPIRED|SUSPENDED/.test(key)
    ? 'border-bad/50 text-bad'
    : 'border-line text-mute');
  return (
    <span className={`inline-block whitespace-nowrap rounded border px-1.5 py-0.5 text-[11px] font-semibold uppercase tracking-wide ${style}`}>
      {children}
    </span>
  );
}

export const Th = ({ children, right = false }) => (
  <th className={`py-2 pr-4 text-[11px] font-semibold uppercase tracking-wider text-mute ${right ? 'text-right' : 'text-left'}`}>
    {children}
  </th>
);

export const inputCls =
  'w-full rounded border border-line bg-raised px-3 py-2 font-mono text-paper outline-none placeholder:text-mute/60 focus:border-amber disabled:opacity-50';

export const btnCls =
  'rounded border border-amber bg-amber/10 px-4 py-2 text-sm font-semibold text-amber hover:bg-amber/20 disabled:cursor-not-allowed disabled:opacity-40';

export const smallBtnCls =
  'rounded border border-line px-2 py-0.5 text-xs text-mute hover:border-amber hover:text-amber disabled:opacity-40';

export const fmtRs = (n) => `₹${Number(n ?? 0).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;

export const fmtDate = (s) => {
  if (!s) return '—';
  const d = new Date(String(s).replace(' ', 'T') + (String(s).length === 10 ? 'T00:00:00' : ''));
  return d.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' });
};

export const fmtDateTime = (s) =>
  s ? new Date(String(s).replace(' ', 'T')).toLocaleString('en-GB', { dateStyle: 'medium', timeStyle: 'short' }) : '—';
