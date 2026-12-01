import { useEffect, useState } from 'react';
import { getBooks } from '../services/apiService';
import { useApi } from '../hooks/useApi';
import { ErrorLine, Panel, Spinner, Th, inputCls } from './ui';

export default function Catalogue() {
  const [text, setText] = useState('');
  const [q, setQ] = useState('');
  const books = useApi(() => getBooks(q), [q]);

  // Debounce typing so every keystroke is not a query.
  useEffect(() => {
    const t = setTimeout(() => setQ(text), 250);
    return () => clearTimeout(t);
  }, [text]);

  return (
    <Panel
      title="Catalogue · vw_available_books"
      right={
        <span className="flex items-center gap-2 text-xs text-mute">
          {books.loading && <Spinner />}
          {books.data ? `${books.data.length} titles` : '…'}
        </span>
      }
    >
      <input value={text} onChange={(e) => setText(e.target.value)} placeholder="Search title, author or category…"
        aria-label="Search the catalogue" className={inputCls + ' mb-4 max-w-md font-sans'} />

      {books.error && <ErrorLine error={books.error} onRetry={books.refetch} />}

      <div className="overflow-x-auto">
        <table className="w-full min-w-[820px] text-sm">
          <thead className="border-b border-line">
            <tr>
              <Th>Title</Th><Th>Author</Th><Th>Category</Th>
              <Th right>Copies</Th><Th right>On shelf</Th><Th right>Out</Th><Th right>Lost / damaged</Th>
              <Th>Copy IDs on shelf</Th>
            </tr>
          </thead>
          <tbody className={books.loading ? 'opacity-50' : ''}>
            {books.data?.length === 0 && (
              <tr><td colSpan={8} className="py-4 text-center text-mute">No titles match “{q}”.</td></tr>
            )}
            {books.data?.map((b) => (
              <tr key={b.book_id} className="border-b border-line/60 hover:bg-raised">
                <td className="py-2 pr-4 text-paper">{b.title}</td>
                <td className="py-2 pr-4 text-mute">{b.author}</td>
                <td className="py-2 pr-4 text-mute">{b.category}</td>
                <td className="py-2 pr-4 text-right tabular-nums">{b.total_copies}</td>
                <td className={`py-2 pr-4 text-right font-semibold tabular-nums ${b.available_copies ? 'text-ok' : 'text-mute'}`}>
                  {b.available_copies}
                </td>
                <td className="py-2 pr-4 text-right tabular-nums">{b.issued_copies}</td>
                <td className={`py-2 pr-4 text-right tabular-nums ${b.unusable_copies ? 'text-bad' : 'text-mute'}`}>{b.unusable_copies}</td>
                <td className="py-2">
                  {b.available_copy_ids
                    ? b.available_copy_ids.split(',').map((id) => (
                        <span key={id} className="mr-1 inline-block rounded border border-line px-1.5 font-mono text-xs text-amber">{id}</span>
                      ))
                    : <span className="text-xs text-mute">none: all out</span>}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </Panel>
  );
}
