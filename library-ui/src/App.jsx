import { useState } from 'react';
import Dashboard from './components/Dashboard';
import CirculationDesk from './components/CirculationDesk';
import Catalogue from './components/Catalogue';
import Members from './components/Members';
import AuditLog from './components/AuditLog';
import { getHealth } from './services/apiService';
import { useApi } from './hooks/useApi';

const VIEWS = [
  { id: 'dashboard', label: 'Dashboard', icon: '▦', Component: Dashboard },
  { id: 'desk', label: 'Circulation', icon: '⇄', Component: CirculationDesk },
  { id: 'catalogue', label: 'Catalogue', icon: '▤', Component: Catalogue },
  { id: 'members', label: 'Members', icon: '◉', Component: Members },
  { id: 'audit', label: 'Audit log', icon: '≡', Component: AuditLog },
];

export default function App() {
  const [view, setView] = useState('dashboard');
  const active = VIEWS.find((v) => v.id === view);
  const health = useApi(getHealth);
  const live = !!health.data && !health.error;

  return (
    <div className="flex h-full bg-ink">
      <aside className="flex w-52 shrink-0 flex-col border-r border-line bg-panel">
        <div className="border-b border-line px-4 py-4">
          <div className="font-display text-lg font-bold tracking-tight text-paper">
            Library<span className="text-amber">Desk</span>
          </div>
          <div className="text-[11px] uppercase tracking-widest text-mute">MySQL · circulation & fines</div>
        </div>

        <nav className="flex-1 py-2">
          {VIEWS.map((v) => (
            <button
              key={v.id}
              onClick={() => setView(v.id)}
              aria-current={view === v.id ? 'page' : undefined}
              className={`flex w-full items-center gap-3 border-l-2 px-4 py-2.5 text-left text-sm transition-colors ${
                view === v.id
                  ? 'border-amber bg-amber/10 font-semibold text-amber'
                  : 'border-transparent text-mute hover:text-paper'
              }`}
            >
              <span aria-hidden="true" className="w-4 text-center">{v.icon}</span>
              {v.label}
            </button>
          ))}
        </nav>

        <div className="border-t border-line px-4 py-3 text-xs">
          <span className={live ? 'text-ok' : 'text-bad'}>●</span>{' '}
          <span className="text-mute">
            {live ? `API live · ${health.data.database}` : health.loading ? 'Connecting…' : 'API offline'}
          </span>
          {!live && !health.loading && (
            <button onClick={health.refetch} className="ml-2 text-amber underline">retry</button>
          )}
        </div>
      </aside>

      <main className="min-w-0 flex-1 overflow-y-auto p-5">
        <h1 className="mb-4 font-display text-2xl font-bold text-paper">{active.label}</h1>
        {/* key remounts the view, so switching pages always shows fresh data */}
        <active.Component key={active.id} />
      </main>
    </div>
  );
}
