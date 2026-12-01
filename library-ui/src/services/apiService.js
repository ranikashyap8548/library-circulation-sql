// ─────────────────────────────────────────────────────────────
// API layer: every call goes to library-backend (Express + MySQL)
// ─────────────────────────────────────────────────────────────
const BASE_URL = import.meta.env.VITE_API_URL ?? 'http://localhost:3000';

export class ApiError extends Error {
  constructor(status, code, message, details = null) {
    super(message);
    this.status = status;   // HTTP status (0 = network failure)
    this.code = code;       // e.g. RULE_VIOLATION, LOCK_CONTENTION
    this.details = details;
  }
}

async function request(path, options = {}) {
  let res;
  try {
    res = await fetch(`${BASE_URL}${path}`, {
      headers: { 'Content-Type': 'application/json' },
      ...options,
    });
  } catch {
    throw new ApiError(0, 'NETWORK', 'Cannot reach the API server. Is library-backend running?');
  }
  const body = await res.json().catch(() => null);
  if (!res.ok) {
    throw new ApiError(res.status, body?.code ?? `HTTP_${res.status}`, body?.message ?? res.statusText, body);
  }
  return body;
}

const post = (path, data) => request(path, { method: 'POST', body: JSON.stringify(data ?? {}) });

/**
 * CONTRACT
 * GET  /api/health                → { database, version, today }
 * GET  /api/stats                 → { titles, copies, on_shelf, on_loan, overdue, active_members, fines_outstanding, fines_collected }
 * GET  /api/circulation/monthly   → [{ month, month_name, issues, returns, fines_collected }]
 * GET  /api/books/popular?limit=  → [{ book_id, title, author, times_borrowed, popularity_rank }]
 * GET  /api/overdue               → vw_overdue_books rows
 * GET  /api/books?q=              → [{ book_id, title, author, category, total_copies, available_copies, ..., available_copy_ids }]
 * GET  /api/members               → [{ member_id, name, membership, status, books_in_hand, max_books, fine_balance, borrowing_status }]
 * GET  /api/members/:id/report    → { profile, in_hand: [], history: [], fines }
 * GET  /api/loans                 → open loans
 * GET  /api/fines                 → fines not fully paid
 * GET  /api/audit?page=&limit=    → { data: [], page, total_pages, total }
 * POST /api/issue {member_id, copy_id}        → { issue_id, due_date }
 * POST /api/return {issue_id}                 → { issue_id, days_late, fine }
 * POST /api/renew {issue_id}                  → { issue_id, due_date }
 * POST /api/fines/pay {fine_id, amount, mode} → { fine_id, balance, status }
 * POST /api/jobs/mark-overdue                 → { marked }
 *      errors: 400 BAD_REQUEST | 409 LOCK_CONTENTION | 422 RULE_VIOLATION | 503 DB_*  → { code, message }
 */
export const getHealth = () => request('/api/health');
export const getStats = () => request('/api/stats');
export const getMonthly = () => request('/api/circulation/monthly');
export const getPopular = (limit = 8) => request(`/api/books/popular?limit=${limit}`);
export const getOverdue = () => request('/api/overdue');
export const getBooks = (q = '') => request(`/api/books?q=${encodeURIComponent(q)}`);
export const getMembers = () => request('/api/members');
export const getMemberReport = (id) => request(`/api/members/${id}/report`);
export const getLoans = () => request('/api/loans');
export const getFines = () => request('/api/fines');
export const getAudit = (page = 1, limit = 15) => request(`/api/audit?page=${page}&limit=${limit}`);

export const issueBook = (memberId, copyId) => post('/api/issue', { member_id: memberId, copy_id: copyId });
export const returnBook = (issueId) => post('/api/return', { issue_id: issueId });
export const renewBook = (issueId) => post('/api/renew', { issue_id: issueId });
export const payFine = (fineId, amount, mode) => post('/api/fines/pay', { fine_id: fineId, amount, mode });
export const markOverdue = () => post('/api/jobs/mark-overdue');
