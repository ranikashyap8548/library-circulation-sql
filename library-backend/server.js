// =====================================================================
// server.js: Library Circulation API (Express 5 + mysql2, raw SQL)
//
// The business rules live IN THE DATABASE, not in this file:
//   * desk actions  -> stored procedures (validation + START TRANSACTION
//                      ... COMMIT / ROLLBACK + SELECT ... FOR UPDATE)
//   * side effects  -> triggers (copy status, fines, fine status, audit)
//   * reports       -> views
// This server only validates input shapes, calls them, and maps
// database errors to clean HTTP responses.
// =====================================================================
import dotenv from 'dotenv';
import express from 'express';
import cors from 'cors';
import mysql from 'mysql2/promise';

dotenv.config({ quiet: true });

const pool = mysql.createPool({
  host: process.env.DB_HOST ?? 'localhost',
  port: Number(process.env.DB_PORT ?? 3306),
  user: process.env.DB_USER ?? 'root',
  password: process.env.DB_PASSWORD ?? '',
  database: process.env.DB_NAME ?? 'library_db',
  connectionLimit: 10,
  dateStrings: true,      // DATE -> 'YYYY-MM-DD', no timezone shifting
  decimalNumbers: true,   // DECIMAL -> JS number (fines are small Rs amounts)
});

const app = express();
app.use(cors({ origin: process.env.CORS_ORIGIN ?? 'http://localhost:5173' })); // Vite dev server
app.use(express.json());

// ---------------------------------------------------------------------
// Error model (matches apiService.js): body = { code, message, details }
// ---------------------------------------------------------------------
class AppError extends Error {
  constructor(status, code, message, details) {
    super(message);
    this.status = status;
    this.code = code;
    this.details = details;
  }
}

// Translate MySQL error numbers into the frontend's error codes.
function toAppError(err) {
  if (err instanceof AppError) return err;
  switch (err.errno) {
    case 1644: // SIGNAL SQLSTATE '45000' raised by a procedure or trigger
      return new AppError(422, 'RULE_VIOLATION', err.sqlMessage);
    case 3819: // CHECK constraint violated
      return new AppError(422, 'CONSTRAINT_VIOLATION', 'Check constraint violated. Rollback executed.',
        { detail: err.sqlMessage });
    case 1451:
    case 1452: // foreign key violation
      return new AppError(422, 'FOREIGN_KEY_VIOLATION', 'Referenced record does not exist.',
        { detail: err.sqlMessage });
    case 1062: // duplicate key
      return new AppError(409, 'DUPLICATE', 'A record with that value already exists.');
    case 1205: // lock wait timeout
    case 1213: // deadlock
      return new AppError(409, 'LOCK_CONTENTION', 'Row is locked by another request. Safe to retry.');
    case 1049:
      return new AppError(503, 'DB_NOT_INITIALISED', 'Database library_db not found. Run init.sql first.');
    case 1045:
      return new AppError(503, 'DB_AUTH', 'MySQL rejected the username/password in .env.');
    default:
      break;
  }
  if (err.code === 'ECONNREFUSED') {
    return new AppError(503, 'DB_UNREACHABLE', 'Cannot reach MySQL. Is the MySQL80 service running?');
  }
  return new AppError(500, 'INTERNAL_ERROR', 'Internal server error.'); // never leak SQL internals
}

// Input helpers
function positiveInt(value, name) {
  const n = Number(value);
  if (!Number.isInteger(n) || n <= 0 || n > 2_147_483_647) {
    throw new AppError(400, 'BAD_REQUEST', `${name} must be a positive whole number.`);
  }
  return n;
}

function money(value, name) {
  const n = Number(value);
  if (!Number.isFinite(n) || n <= 0 || Math.round(n * 100) !== n * 100) {
    throw new AppError(400, 'BAD_REQUEST', `${name} must be a positive amount with at most 2 decimals.`);
  }
  return n;
}

// A procedure's OUT parameters are session variables, so the CALL and the
// SELECT that reads them must run on the SAME connection.
async function callWithOut(callSql, params, outSql) {
  const conn = await pool.getConnection();
  try {
    await conn.query(callSql, params);
    const [[out]] = await conn.query(outSql);
    return out;
  } finally {
    conn.release();
  }
}

// =====================================================================
// READ ENDPOINTS (views and plain SELECTs)
// =====================================================================

// GET /api/health -> { database, version, today }
app.get('/api/health', async (req, res) => {
  const [[row]] = await pool.query(
    'SELECT DATABASE() AS `database`, VERSION() AS version, CURDATE() AS today');
  res.json(row);
});

// GET /api/stats -> headline numbers for the dashboard
app.get('/api/stats', async (req, res) => {
  const [[row]] = await pool.query(`
    SELECT
      (SELECT COUNT(*) FROM books)                                        AS titles,
      (SELECT COUNT(*) FROM book_copies)                                  AS copies,
      (SELECT COUNT(*) FROM book_copies WHERE status = 'AVAILABLE')       AS on_shelf,
      (SELECT COUNT(*) FROM issues WHERE return_date IS NULL)             AS on_loan,
      (SELECT COUNT(*) FROM vw_overdue_books)                             AS overdue,
      (SELECT COUNT(*) FROM members
        WHERE status = 'ACTIVE' AND expiry_date >= CURDATE())             AS active_members,
      (SELECT COALESCE(SUM(balance), 0) FROM vw_member_fines)             AS fines_outstanding,
      (SELECT COALESCE(SUM(amount_paid), 0) FROM payments)                AS fines_collected
  `);
  res.json(row);
});

// GET /api/circulation/monthly -> vw_monthly_circulation
app.get('/api/circulation/monthly', async (req, res) => {
  const [rows] = await pool.query(
    'SELECT month, month_name, issues, returns, fines_collected FROM vw_monthly_circulation ORDER BY month');
  res.json(rows);
});

// GET /api/books/popular?limit=8 -> vw_popular_books (RANK window function)
app.get('/api/books/popular', async (req, res) => {
  const limit = Math.min(30, Math.max(1, parseInt(req.query.limit, 10) || 8));
  const [rows] = await pool.query(
    `SELECT book_id, title, author, times_borrowed, popularity_rank
     FROM vw_popular_books ORDER BY popularity_rank, title LIMIT ?`, [limit]);
  res.json(rows);
});

// GET /api/overdue -> vw_overdue_books
app.get('/api/overdue', async (req, res) => {
  const [rows] = await pool.query('SELECT * FROM vw_overdue_books ORDER BY days_overdue DESC');
  res.json(rows);
});

// GET /api/books?q=algo -> vw_available_books + the ids of copies on the shelf
app.get('/api/books', async (req, res) => {
  const q = `%${String(req.query.q ?? '').trim()}%`;
  const [rows] = await pool.query(`
    SELECT v.book_id, v.title, v.author, v.category,
           v.total_copies, v.available_copies, v.issued_copies, v.unusable_copies,
           (SELECT GROUP_CONCAT(bc.copy_id ORDER BY bc.copy_id)
              FROM book_copies bc
             WHERE bc.book_id = v.book_id AND bc.status = 'AVAILABLE') AS available_copy_ids
    FROM vw_available_books v
    WHERE v.title LIKE ? OR v.author LIKE ? OR v.category LIKE ?
    ORDER BY v.title`, [q, q, q]);
  res.json(rows);
});

// GET /api/members -> every member with what they hold and owe
app.get('/api/members', async (req, res) => {
  const [rows] = await pool.query(`
    SELECT m.member_id, m.name, m.email, t.type_name AS membership, m.status, m.expiry_date,
           COALESCE(l.books_in_hand, 0)                      AS books_in_hand,
           t.max_books                                       AS max_books,
           COALESCE(f.balance, 0)                            AS fine_balance,
           CASE
             WHEN s.member_id IS NOT NULL THEN s.borrowing_status
             WHEN m.status <> 'ACTIVE'    THEN CONCAT('BLOCKED - ', LOWER(m.status))
             ELSE 'BLOCKED - expired'
           END                                               AS borrowing_status
    FROM members m
    JOIN membership_types t ON t.type_id = m.type_id
    LEFT JOIN (SELECT member_id, COUNT(*) AS books_in_hand
               FROM issues WHERE return_date IS NULL
               GROUP BY member_id) l          ON l.member_id = m.member_id
    LEFT JOIN vw_member_fines f              ON f.member_id = m.member_id
    LEFT JOIN vw_active_members_summary s    ON s.member_id = m.member_id
    ORDER BY m.member_id`);
  res.json(rows);
});

// GET /api/members/:id/report -> sp_member_report (4 result sets)
app.get('/api/members/:id/report', async (req, res) => {
  const id = positiveInt(req.params.id, 'member id');
  const [results] = await pool.query('CALL sp_member_report(?)', [id]);
  const [profile, inHand, history, fines] = results;
  res.json({ profile: profile[0], in_hand: inHand, history, fines: fines[0] });
});

// GET /api/loans -> books currently out
app.get('/api/loans', async (req, res) => {
  const [rows] = await pool.query(`
    SELECT i.issue_id, i.member_id, m.name AS member, b.title, i.copy_id,
           i.issue_date, i.due_date, i.renew_count,
           DATEDIFF(i.due_date, CURDATE()) AS days_left
    FROM issues i
    JOIN members     m  ON m.member_id = i.member_id
    JOIN book_copies bc ON bc.copy_id  = i.copy_id
    JOIN books       b  ON b.book_id   = bc.book_id
    WHERE i.return_date IS NULL
    ORDER BY i.due_date, i.issue_id`);
  res.json(rows);
});

// GET /api/fines -> fines not yet fully paid
app.get('/api/fines', async (req, res) => {
  const [rows] = await pool.query(`
    SELECT f.fine_id, f.member_id, m.name AS member, b.title, f.days_late,
           f.amount, COALESCE(p.paid, 0) AS paid, f.amount - COALESCE(p.paid, 0) AS balance,
           f.status, f.fine_date
    FROM fines f
    JOIN members     m  ON m.member_id = f.member_id
    JOIN issues      i  ON i.issue_id  = f.issue_id
    JOIN book_copies bc ON bc.copy_id  = i.copy_id
    JOIN books       b  ON b.book_id   = bc.book_id
    LEFT JOIN (SELECT fine_id, SUM(amount_paid) AS paid
               FROM payments GROUP BY fine_id) p ON p.fine_id = f.fine_id
    WHERE f.status <> 'PAID'
    ORDER BY balance DESC, f.fine_id`);
  res.json(rows);
});

// GET /api/audit?page=1&limit=15 -> audit_log, newest first
app.get('/api/audit', async (req, res) => {
  const page = Math.max(1, parseInt(req.query.page, 10) || 1);
  const limit = Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 15));
  const [[data], [[{ total }]]] = await Promise.all([
    pool.query(
      `SELECT log_id, table_name, action, record_id, details, logged_at
       FROM audit_log ORDER BY log_id DESC LIMIT ? OFFSET ?`, [limit, (page - 1) * limit]),
    pool.query('SELECT COUNT(*) AS total FROM audit_log'),
  ]);
  res.json({ data, page, total_pages: Math.max(1, Math.ceil(total / limit)), total });
});

// =====================================================================
// WRITE ENDPOINTS: each one is a single stored-procedure call.
// The procedure owns the transaction: it locks rows with FOR UPDATE,
// validates every rule, and either COMMITs or ROLLBACKs + SIGNALs.
// =====================================================================

// POST /api/issue { member_id, copy_id } -> { issue_id, due_date }
app.post('/api/issue', async (req, res) => {
  const memberId = positiveInt(req.body?.member_id, 'member_id');
  const copyId = positiveInt(req.body?.copy_id, 'copy_id');
  const out = await callWithOut(
    'CALL sp_issue_book(?, ?, @issue_id, @due_date)', [memberId, copyId],
    'SELECT @issue_id AS issue_id, @due_date AS due_date');
  res.status(201).json({ member_id: memberId, copy_id: copyId, ...out });
});

// POST /api/return { issue_id } -> { issue_id, days_late, fine }
app.post('/api/return', async (req, res) => {
  const issueId = positiveInt(req.body?.issue_id, 'issue_id');
  const out = await callWithOut(
    'CALL sp_return_book(?, @days_late, @fine)', [issueId],
    'SELECT @days_late AS days_late, CAST(@fine AS DECIMAL(8,2)) AS fine');
  res.json({ issue_id: issueId, ...out });
});

// POST /api/renew { issue_id } -> { issue_id, due_date }
app.post('/api/renew', async (req, res) => {
  const issueId = positiveInt(req.body?.issue_id, 'issue_id');
  const out = await callWithOut(
    'CALL sp_renew_book(?, @new_due)', [issueId],
    'SELECT @new_due AS due_date');
  res.json({ issue_id: issueId, ...out });
});

// POST /api/fines/pay { fine_id, amount, mode } -> { fine_id, amount, balance, status }
app.post('/api/fines/pay', async (req, res) => {
  const fineId = positiveInt(req.body?.fine_id, 'fine_id');
  const amount = money(req.body?.amount, 'amount');
  const mode = String(req.body?.mode ?? 'CASH').toUpperCase();
  const out = await callWithOut(
    'CALL sp_pay_fine(?, ?, ?, @balance)', [fineId, amount, mode],
    'SELECT CAST(@balance AS DECIMAL(8,2)) AS balance');
  const [[fine]] = await pool.query('SELECT status FROM fines WHERE fine_id = ?', [fineId]);
  res.json({ fine_id: fineId, amount, mode, ...out, status: fine.status });
});

// POST /api/jobs/mark-overdue -> { marked } (the cursor-based nightly job)
app.post('/api/jobs/mark-overdue', async (req, res) => {
  const out = await callWithOut(
    'CALL sp_mark_overdue(@marked)', [],
    'SELECT @marked AS marked');
  res.json(out);
});

// =====================================================================
// 404 + centralized error middleware -> { code, message, details }
// =====================================================================
app.use((req, res) => {
  res.status(404).json({ code: 'NOT_FOUND', message: `No route ${req.method} ${req.path}`, details: null });
});

app.use((err, req, res, _next) => {
  const appErr = err.type === 'entity.parse.failed'
    ? new AppError(400, 'BAD_REQUEST', 'Request body is not valid JSON.')
    : toAppError(err);
  if (appErr.status >= 500) console.error(err);
  res.status(appErr.status).json({
    code: appErr.code,
    message: appErr.message,
    details: appErr.details ?? null,
  });
});

// ---------------------------------------------------------------------
// Boot + graceful shutdown
// ---------------------------------------------------------------------
const PORT = process.env.PORT ?? 3000; // matches the frontend's default BASE_URL
const server = app.listen(PORT, () => console.log(`Library API listening on :${PORT}`));

for (const sig of ['SIGINT', 'SIGTERM']) {
  process.on(sig, () => {
    server.close(async () => { await pool.end(); process.exit(0); });
  });
}
