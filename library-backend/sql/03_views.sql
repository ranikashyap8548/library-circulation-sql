-- =====================================================================
--  File 03 : VIEWS
--  Saved queries that act as ready-made reports. Overdue logic is based
--  on dates (due_date < CURDATE()), so views stay correct even before
--  the nightly sp_mark_overdue() job updates the status column.
-- =====================================================================
USE library_db;

-- ---------------------------------------------------------------------
-- 1. Books that are out past their due date, with the fine so far
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_overdue_books AS
SELECT  i.issue_id,
        m.member_id,
        m.name                                   AS member,
        m.phone,
        t.type_name                              AS membership,
        b.title                                  AS book,
        i.copy_id,
        i.issue_date,
        i.due_date,
        DATEDIFF(CURDATE(), i.due_date)          AS days_overdue,
        LEAST(DATEDIFF(CURDATE(), i.due_date) * t.fine_per_day, t.max_fine) AS est_fine
FROM issues i
JOIN members          m  ON m.member_id = i.member_id
JOIN membership_types t  ON t.type_id   = m.type_id
JOIN book_copies      bc ON bc.copy_id  = i.copy_id
JOIN books            b  ON b.book_id   = bc.book_id
WHERE i.return_date IS NULL
  AND i.due_date < CURDATE();

-- ---------------------------------------------------------------------
-- 2. Stock position for every title
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_available_books AS
SELECT  b.book_id,
        b.title,
        a.name                                              AS author,
        c.name                                              AS category,
        COUNT(bc.copy_id)                                   AS total_copies,
        COALESCE(SUM(bc.status = 'AVAILABLE'), 0)           AS available_copies,
        COALESCE(SUM(bc.status = 'ISSUED'), 0)              AS issued_copies,
        COALESCE(SUM(bc.status IN ('LOST','DAMAGED')), 0)   AS unusable_copies
FROM books b
JOIN authors     a  ON a.author_id   = b.author_id
JOIN categories  c  ON c.category_id = b.category_id
LEFT JOIN book_copies bc ON bc.book_id = b.book_id
GROUP BY b.book_id, b.title, a.name, c.name;

-- ---------------------------------------------------------------------
-- 3. Fine ledger per member (payments are summed per fine first, so a
--    fine with several payments is never double-counted)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_member_fines AS
SELECT  m.member_id,
        m.name                                 AS member,
        t.type_name                            AS membership,
        COUNT(f.fine_id)                       AS fines_count,
        SUM(f.amount)                          AS total_fine,
        SUM(COALESCE(p.paid, 0))               AS total_paid,
        SUM(f.amount - COALESCE(p.paid, 0))    AS balance
FROM members m
JOIN membership_types t ON t.type_id   = m.type_id
JOIN fines            f ON f.member_id = m.member_id
LEFT JOIN (SELECT fine_id, SUM(amount_paid) AS paid
           FROM payments
           GROUP BY fine_id) p ON p.fine_id = f.fine_id
GROUP BY m.member_id, m.name, t.type_name;

-- ---------------------------------------------------------------------
-- 4. Most borrowed titles, ranked with a window function
--    RANK() leaves gaps after ties (1,2,3,3,5 ...)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_popular_books AS
SELECT  b.book_id,
        b.title,
        a.name                                          AS author,
        COUNT(i.issue_id)                               AS times_borrowed,
        RANK() OVER (ORDER BY COUNT(i.issue_id) DESC)   AS popularity_rank
FROM books b
JOIN authors a          ON a.author_id = b.author_id
LEFT JOIN book_copies bc ON bc.book_id = b.book_id
LEFT JOIN issues i       ON i.copy_id  = bc.copy_id
GROUP BY b.book_id, b.title, a.name;

-- ---------------------------------------------------------------------
-- 5. Month-wise activity: issues, returns and fine money collected.
--    Three event streams are stacked with UNION ALL, then grouped.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_monthly_circulation AS
SELECT  ev.month_key                       AS month,
        DATE_FORMAT(MIN(ev.event_date), '%b %Y') AS month_name,
        SUM(ev.is_issue)                   AS issues,
        SUM(ev.is_return)                  AS returns,
        SUM(ev.amount)                     AS fines_collected
FROM (
        SELECT DATE_FORMAT(issue_date, '%Y-%m') AS month_key, issue_date AS event_date,
               1 AS is_issue, 0 AS is_return, 0.00 AS amount
        FROM issues
        UNION ALL
        SELECT DATE_FORMAT(return_date, '%Y-%m'), return_date, 0, 1, 0.00
        FROM issues
        WHERE return_date IS NOT NULL
        UNION ALL
        SELECT DATE_FORMAT(payment_date, '%Y-%m'), DATE(payment_date), 0, 0, amount_paid
        FROM payments
     ) ev
GROUP BY ev.month_key;

-- ---------------------------------------------------------------------
-- 6. One-line status for every active member: what they hold, what they
--    owe, and whether they can borrow right now
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW vw_active_members_summary AS
SELECT  m.member_id,
        m.name,
        t.type_name                                        AS membership,
        m.expiry_date,
        DATEDIFF(m.expiry_date, CURDATE())                 AS days_to_expiry,
        COALESCE(l.books_in_hand, 0)                       AS books_in_hand,
        COALESCE(l.overdue_books, 0)                       AS overdue_books,
        t.max_books - COALESCE(l.books_in_hand, 0)         AS slots_left,
        COALESCE(f.balance, 0)                             AS fine_balance,
        CASE
          WHEN COALESCE(l.overdue_books, 0) > 0 THEN 'BLOCKED - overdue book'
          WHEN COALESCE(f.balance, 0) > 0       THEN 'BLOCKED - unpaid fine'
          WHEN COALESCE(l.books_in_hand, 0) >= t.max_books THEN 'AT LIMIT'
          ELSE 'CAN BORROW'
        END                                                AS borrowing_status
FROM members m
JOIN membership_types t ON t.type_id = m.type_id
LEFT JOIN (SELECT member_id,
                  COUNT(*)                    AS books_in_hand,
                  SUM(due_date < CURDATE())   AS overdue_books
           FROM issues
           WHERE return_date IS NULL
           GROUP BY member_id) l ON l.member_id = m.member_id
LEFT JOIN vw_member_fines f ON f.member_id = m.member_id
WHERE m.status = 'ACTIVE'
  AND m.expiry_date >= CURDATE();
