-- =====================================================================
--  File 07 : 20 ANALYTICAL QUERIES
--  JOINs, GROUP BY / HAVING, subqueries, CTEs, window functions.
--  "Expected" notes describe the result on the shipped sample data
--  (run straight after files 01-06, before the demo script changes it).
-- =====================================================================
USE library_db;

-- Q1. Full catalogue: every title with author, publisher and category  (multi-table JOIN)
--     Expected: 30 rows, sorted by category then title.
SELECT b.book_id, b.title, a.name AS author, p.name AS publisher,
       c.name AS category, b.publish_year, b.price
FROM books b
JOIN authors    a ON a.author_id    = b.author_id
JOIN publishers p ON p.publisher_id = b.publisher_id
JOIN categories c ON c.category_id  = b.category_id
ORDER BY c.name, b.title;

-- Q2. Stock by category: copies owned, on shelf, out  (GROUP BY + conditional SUM)
--     Expected: 8 rows; Computer Science has the most copies (12).
SELECT c.name AS category,
       COUNT(bc.copy_id)             AS copies,
       SUM(bc.status = 'AVAILABLE')  AS on_shelf,
       SUM(bc.status = 'ISSUED')     AS out_on_loan
FROM categories c
JOIN books b        ON b.category_id = c.category_id
JOIN book_copies bc ON bc.book_id    = b.book_id
GROUP BY c.category_id, c.name
ORDER BY copies DESC, category;

-- Q3. Categories borrowed more than 5 times  (HAVING)
--     Expected: Computer Science leads, followed by History and Biography.
SELECT c.name AS category, COUNT(i.issue_id) AS loans
FROM issues i
JOIN book_copies bc ON bc.copy_id    = i.copy_id
JOIN books b        ON b.book_id     = bc.book_id
JOIN categories c   ON c.category_id = b.category_id
GROUP BY c.category_id, c.name
HAVING COUNT(i.issue_id) > 5
ORDER BY loans DESC;

-- Q4. Titles that have never been borrowed  (LEFT JOIN ... IS NULL)
--     Expected: 4 titles (Fault Lines, Ignited Minds, Steve Jobs, Einstein).
SELECT b.book_id, b.title
FROM books b
LEFT JOIN book_copies bc ON bc.book_id = b.book_id
LEFT JOIN issues i       ON i.copy_id  = bc.copy_id
GROUP BY b.book_id, b.title
HAVING COUNT(i.issue_id) = 0;

-- Q5. Members who borrow more than the average member  (subquery in HAVING)
SELECT m.member_id, m.name, COUNT(*) AS loans
FROM issues i
JOIN members m ON m.member_id = i.member_id
GROUP BY m.member_id, m.name
HAVING COUNT(*) > (SELECT COUNT(*) / COUNT(DISTINCT member_id) FROM issues)
ORDER BY loans DESC;

-- Q6. Top borrower in each membership type  (CTE + RANK() OVER PARTITION BY)
WITH member_loans AS (
    SELECT m.member_id, m.name, t.type_name, COUNT(i.issue_id) AS loans
    FROM members m
    JOIN membership_types t ON t.type_id = m.type_id
    LEFT JOIN issues i      ON i.member_id = m.member_id
    GROUP BY m.member_id, m.name, t.type_name
)
SELECT type_name, name, loans
FROM (SELECT ml.*,
             RANK() OVER (PARTITION BY type_name ORDER BY loans DESC) AS rnk
      FROM member_loans ml) ranked
WHERE rnk = 1
ORDER BY type_name, name;

-- Q7. Running total of fine money collected  (SUM() OVER ORDER BY)
--     Expected: 8 payments; the last running_total equals total collected (Rs 190).
SELECT payment_id,
       DATE(payment_date)                                   AS paid_on,
       amount_paid,
       SUM(amount_paid) OVER (ORDER BY payment_date, payment_id) AS running_total
FROM payments
ORDER BY payment_date, payment_id;

-- Q8. Each member's most recent loan  (CTE + ROW_NUMBER)
--     Expected: 25 rows, one per member.
WITH ranked AS (
    SELECT i.member_id, i.issue_id, i.issue_date, b.title,
           ROW_NUMBER() OVER (PARTITION BY i.member_id
                              ORDER BY i.issue_date DESC, i.issue_id DESC) AS rn
    FROM issues i
    JOIN book_copies bc ON bc.copy_id = i.copy_id
    JOIN books b        ON b.book_id  = bc.book_id
)
SELECT m.name, r.title AS latest_book, r.issue_date
FROM ranked r
JOIN members m ON m.member_id = r.member_id
WHERE r.rn = 1
ORDER BY r.issue_date DESC;

-- Q9. Average days a book is kept, by category  (AVG of DATEDIFF)
SELECT c.name AS category,
       ROUND(AVG(DATEDIFF(i.return_date, i.issue_date)), 1) AS avg_days_kept,
       COUNT(*)                                            AS returns
FROM issues i
JOIN book_copies bc ON bc.copy_id    = i.copy_id
JOIN books b        ON b.book_id     = bc.book_id
JOIN categories c   ON c.category_id = b.category_id
WHERE i.return_date IS NOT NULL
GROUP BY c.category_id, c.name
ORDER BY avg_days_kept DESC;

-- Q10. On-time return rate per membership type  (CASE inside aggregate)
--      Expected: 32 returns overall, 20 on time (62.5%).
SELECT t.type_name,
       COUNT(*)                                                   AS returns,
       SUM(i.return_date <= i.due_date)                           AS on_time,
       ROUND(100 * SUM(i.return_date <= i.due_date) / COUNT(*), 1) AS on_time_pct
FROM issues i
JOIN members m          ON m.member_id = i.member_id
JOIN membership_types t ON t.type_id   = m.type_id
WHERE i.return_date IS NOT NULL
GROUP BY t.type_id, t.type_name
ORDER BY on_time_pct DESC;

-- Q11. Fines raised vs collected, per category  (JOIN + derived table)
SELECT c.name AS category,
       SUM(f.amount)               AS fines_raised,
       SUM(COALESCE(p.paid, 0))    AS collected
FROM fines f
JOIN issues i       ON i.issue_id    = f.issue_id
JOIN book_copies bc ON bc.copy_id    = i.copy_id
JOIN books b        ON b.book_id     = bc.book_id
JOIN categories c   ON c.category_id = b.category_id
LEFT JOIN (SELECT fine_id, SUM(amount_paid) AS paid
           FROM payments GROUP BY fine_id) p ON p.fine_id = f.fine_id
GROUP BY c.category_id, c.name
ORDER BY fines_raised DESC;

-- Q12. Who has which book right now  (circulation desk list)
--      Expected: 18 rows (10 not yet due + 8 overdue).
SELECT m.name AS member, b.title, i.copy_id, bc.shelf_location,
       i.issue_date, i.due_date,
       IF(i.due_date < CURDATE(), 'OVERDUE', 'ON LOAN') AS state
FROM issues i
JOIN members m      ON m.member_id = i.member_id
JOIN book_copies bc ON bc.copy_id  = i.copy_id
JOIN books b        ON b.book_id   = bc.book_id
WHERE i.return_date IS NULL
ORDER BY i.due_date;

-- Q13. Members owing more than Rs 50  (query on a VIEW + filter)
--      Expected: Sameer Qureshi (300), Nikhil Agarwal (80).
SELECT member, membership, balance
FROM vw_member_fines
WHERE balance > 50
ORDER BY balance DESC;

-- Q14. Days a copy sat on the shelf between two loans  (LAG window function)
SELECT copy_id, issue_id, issue_date,
       LAG(return_date) OVER (PARTITION BY copy_id ORDER BY issue_date) AS prev_return,
       DATEDIFF(issue_date,
                LAG(return_date) OVER (PARTITION BY copy_id ORDER BY issue_date)) AS idle_days
FROM issues
WHERE copy_id IN (SELECT copy_id FROM issues GROUP BY copy_id HAVING COUNT(*) > 1)
ORDER BY copy_id, issue_date;

-- Q15. Each category's share of all borrowing  (SUM() OVER () for the grand total)
SELECT c.name AS category,
       COUNT(*)                                          AS loans,
       ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_of_all_loans
FROM issues i
JOIN book_copies bc ON bc.copy_id    = i.copy_id
JOIN books b        ON b.book_id     = bc.book_id
JOIN categories c   ON c.category_id = b.category_id
GROUP BY c.category_id, c.name
ORDER BY loans DESC;

-- Q16. Authors ranked by popularity  (DENSE_RANK - no gaps after ties)
SELECT a.name AS author,
       COUNT(i.issue_id)                                   AS loans,
       DENSE_RANK() OVER (ORDER BY COUNT(i.issue_id) DESC) AS author_rank
FROM authors a
JOIN books b        ON b.author_id = a.author_id
JOIN book_copies bc ON bc.book_id  = b.book_id
LEFT JOIN issues i  ON i.copy_id   = bc.copy_id
GROUP BY a.author_id, a.name
ORDER BY author_rank, author;

-- Q17. Inventory loss: lost or damaged copies and their value
--      Expected: 2 copies (one DAMAGED, one LOST), Rs 1,498 total.
SELECT bc.copy_id, b.title, bc.status, b.price
FROM book_copies bc
JOIN books b ON b.book_id = bc.book_id
WHERE bc.status IN ('LOST', 'DAMAGED')
UNION ALL
SELECT NULL, 'TOTAL', NULL, SUM(b.price)
FROM book_copies bc
JOIN books b ON b.book_id = bc.book_id
WHERE bc.status IN ('LOST', 'DAMAGED');

-- Q18. Members who have hit their borrowing limit  (HAVING vs per-type limit)
--      Expected: Aarav Sharma (3 of 3).
SELECT m.name, t.type_name, COUNT(*) AS books_in_hand, t.max_books
FROM issues i
JOIN members m          ON m.member_id = i.member_id
JOIN membership_types t ON t.type_id   = m.type_id
WHERE i.return_date IS NULL
GROUP BY m.member_id, m.name, t.type_name, t.max_books
HAVING COUNT(*) >= t.max_books;

-- Q19. Due-date calendar for the next 14 days  (recursive CTE)
WITH RECURSIVE calendar AS (
    SELECT CURDATE() AS day
    UNION ALL
    SELECT day + INTERVAL 1 DAY FROM calendar WHERE day < CURDATE() + INTERVAL 13 DAY
)
SELECT cal.day,
       DAYNAME(cal.day)  AS weekday,
       COUNT(i.issue_id) AS books_due
FROM calendar cal
LEFT JOIN issues i ON i.due_date = cal.day AND i.return_date IS NULL
GROUP BY cal.day
ORDER BY cal.day;

-- Q20. Reader segments: members split into 4 equal groups by total days
--      they have kept library books (NTILE).  Open loans count up to today.
--      Expected: 25 members in 4 groups of 7, 6, 6, 6.
SELECT name, loans, reading_days,
       CASE quartile WHEN 1 THEN 'Heavy reader' WHEN 2 THEN 'Regular'
                     WHEN 3 THEN 'Occasional'   ELSE 'Light' END AS segment
FROM (SELECT m.name,
             COUNT(*)                                                         AS loans,
             SUM(DATEDIFF(COALESCE(i.return_date, CURDATE()), i.issue_date))  AS reading_days,
             NTILE(4) OVER (ORDER BY SUM(DATEDIFF(COALESCE(i.return_date, CURDATE()),
                                                  i.issue_date)) DESC)        AS quartile
      FROM members m
      JOIN issues i ON i.member_id = m.member_id
      GROUP BY m.member_id, m.name) s
ORDER BY quartile, reading_days DESC;
