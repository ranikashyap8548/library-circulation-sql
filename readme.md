# Library Desk: Book Circulation & Fine System

A full-stack library management system built with **React**, **Node.js**, **Express**, and **MySQL 8.0** (`library_db`). The business rules live in the database itself: stored procedures validate and run every desk action inside a transaction, triggers keep stock, fines and the audit trail in sync automatically, and views serve every report. The web app is a thin layer on top.

---

## Core Architecture & Features

- **Stored-Procedure Desk Actions:** Issuing, returning, renewing and paying fines are each one procedure call (`sp_issue_book`, `sp_return_book`, `sp_renew_book`, `sp_pay_fine`). Each validates its rules, raises a clear `SIGNAL` error when one is broken, and runs inside `START TRANSACTION … COMMIT`, with an `EXIT HANDLER` that runs `ROLLBACK` on any failure.
- **Concurrency Control:** `SELECT … FOR UPDATE` locks the member and copy rows while a book is issued, so two librarians can never lend the same copy at the same moment.
- **Automatic Fines via Triggers:** When a book comes back late, `trg_issues_after_update` inserts the fine: `LEAST(DATEDIFF(return, due) × rate, cap)`. When a payment arrives, `trg_payments_after_insert` sets the fine to `PARTIAL` or `PAID`.
- **Date Functions Everywhere:** Due dates (`DATE_ADD`), days late (`DATEDIFF`), tenure (`TIMESTAMPDIFF`), monthly reports (`DATE_FORMAT`, `LAST_DAY`) are all calculated, never typed in.
- **Cursor-Based Nightly Job:** `sp_mark_overdue` walks every late loan with a cursor, flags it `OVERDUE` and writes a notice. It can also be scheduled as a MySQL `EVENT`.
- **Reporting Views:** `vw_overdue_books`, `vw_available_books`, `vw_member_fines`, `vw_popular_books` (`RANK()`), `vw_monthly_circulation`, `vw_active_members_summary`.
- **Audit Trail:** Every issue, return, renewal, payment, status change and deletion is logged to `audit_log` by triggers.
- **Raw SQL Backend:** Express talks to MySQL with parameterised queries through `mysql2`, with no ORM. MySQL error numbers are mapped to clean HTTP errors (`1644` SIGNAL → 422, deadlock or lock timeout → 409).

---

## Tech Stack

- **Frontend:** React, Vite, Tailwind CSS, Recharts
- **Backend:** Node.js, Express, mysql2, CORS, dotenv
- **Database:** MySQL 8.0 (`library_db`)

---

## Repository Structure

```text
library-circulation-sql/
├── library-backend/
│   ├── init.sql                  # Creates library_db: tables, sample data, views, procedures, triggers
│   ├── server.js                 # Express API that calls the stored procedures and views
│   ├── package.json              # Backend dependencies and scripts
│   ├── .env.example              # Copy to .env and add your MySQL password
│   ├── library_full_project.sql  # init.sql + date functions + queries + demo, in one script
│   └── sql/                      # The same SQL, split into parts (for the viva)
│       ├── 01_schema.sql             11 tables, PK / FK / UNIQUE / CHECK / DEFAULT
│       ├── 02_sample_data.sql        30 books, 60 copies, 25 members, 50 loans (dates relative to today)
│       ├── 03_views.sql              6 views
│       ├── 04_procedures.sql         6 stored procedures + nightly event
│       ├── 05_triggers.sql           6 triggers
│       ├── 06_date_functions.sql     every date function with a real query
│       ├── 07_analytical_queries.sql 20 queries: JOINs, HAVING, CTEs, window functions
│       ├── 08_demo_tests.sql         step-by-step demo that breaks every rule on purpose
│       └── 09_quick_actions.sql      one-line commands for any action
├── library-ui/
│   ├── src/
│   │   ├── components/           # Dashboard, CirculationDesk, Catalogue, Members, AuditLog, ui
│   │   ├── hooks/useApi.js       # Fetch hook (keeps old data on screen while refreshing)
│   │   ├── services/apiService.js# API client + endpoint contract
│   │   └── App.jsx               # Sidebar layout and navigation
│   ├── index.html
│   └── package.json
└── readme.md
```

---

## Local Setup & Installation

### 1. Clone the Repository
```bash
git clone https://github.com/ranikashyap8548/library-circulation-sql.git
cd library-circulation-sql
```

### 2. Initialize the MySQL Database
Make sure the MySQL 8.0 server is running, then load the schema, data, views, procedures and triggers:
```bash
mysql -u root -p < library-backend/init.sql
```
In **MySQL Workbench**, open `library-backend/init.sql` instead and press ⚡ (*Execute All*).
Re-running it resets the database to fresh sample data.

### 3. Configure Environment Variables
Copy `library-backend/.env.example` to `library-backend/.env` and add your MySQL password:
```env
PORT=3000
DB_HOST=localhost
DB_PORT=3306
DB_USER=root
DB_PASSWORD=your_mysql_password
DB_NAME=library_db
```

### 4. Start the Backend
```bash
cd library-backend
npm install
npm start          # → Library API listening on :3000
```

### 5. Start the Frontend (in a second terminal)
```bash
cd library-ui
npm install
npm run dev        # → open http://localhost:5173
```

---

## API Endpoints

| Method | Endpoint | Database object |
| :--- | :--- | :--- |
| `GET` | `/api/stats` | counts over tables and views |
| `GET` | `/api/circulation/monthly` | `vw_monthly_circulation` |
| `GET` | `/api/books/popular` | `vw_popular_books` |
| `GET` | `/api/overdue` | `vw_overdue_books` |
| `GET` | `/api/books?q=` | `vw_available_books` |
| `GET` | `/api/members` | `vw_active_members_summary` + `vw_member_fines` |
| `GET` | `/api/members/:id/report` | `CALL sp_member_report` |
| `GET` | `/api/loans`, `/api/fines`, `/api/audit` | `issues`, `fines`, `audit_log` |
| `POST` | `/api/issue` | `CALL sp_issue_book` |
| `POST` | `/api/return` | `CALL sp_return_book` |
| `POST` | `/api/renew` | `CALL sp_renew_book` |
| `POST` | `/api/fines/pay` | `CALL sp_pay_fine` |
| `POST` | `/api/jobs/mark-overdue` | `CALL sp_mark_overdue` |

Errors always come back as `{ code, message, details }`, for example
`422 RULE_VIOLATION: "Issue refused: unpaid fine balance of Rs 30.00"`.

---

## Data Integrity Guarantees

| Mechanism | MySQL Implementation | Purpose |
| :--- | :--- | :--- |
| **Atomic desk actions** | `START TRANSACTION` / `COMMIT`, `EXIT HANDLER … ROLLBACK; RESIGNAL` | A failed issue, return or payment leaves no half-written data. |
| **Pessimistic locking** | `SELECT … FOR UPDATE` on member and copy rows | The same copy can never be issued twice at once. |
| **Rule enforcement** | Procedure checks + `trg_issues_before_insert` | Limits, unpaid fines, overdue books and suspended members are blocked, even on a direct `INSERT`. |
| **Automatic fines** | `trg_issues_after_update` with `DATEDIFF` and `LEAST` | One fine formula in one place; it cannot be skipped or miscalculated. |
| **Schema constraints** | `CHECK`, `FOREIGN KEY`, `UNIQUE`, one fine per loan | Invalid dates, negative amounts and orphan rows are rejected. |
| **Audit trail** | Triggers write to `audit_log` | A history of every circulation event. |

---

## Contributors

- **Rani Kashyap** ([@ranikashyap8548](https://github.com/ranikashyap8548))
