-- =====================================================================
--  File 06 : DATE FUNCTIONS
--  Each block: the function, what it does, and a real query using it.
-- =====================================================================
USE library_db;

-- ---------------------------------------------------------------------
-- D1. CURDATE() / NOW()
--     CURDATE() = today's date (DATE); NOW() = date + time (DATETIME).
-- ---------------------------------------------------------------------
SELECT CURDATE() AS today, NOW() AS current_timestamp_now;

-- ---------------------------------------------------------------------
-- D2. DATE_ADD(date, INTERVAL n unit)  - add a period to a date.
--     Due date if each membership type borrowed a book today.
-- ---------------------------------------------------------------------
SELECT type_name,
       loan_days,
       DATE_ADD(CURDATE(), INTERVAL loan_days DAY) AS due_if_issued_today
FROM membership_types;

-- ---------------------------------------------------------------------
-- D3. DATE_SUB(date, INTERVAL n unit)  - subtract a period.
--     Loans made in the last 7 days.
-- ---------------------------------------------------------------------
SELECT i.issue_id, m.name AS member, b.title, i.issue_date
FROM issues i
JOIN members m      ON m.member_id = i.member_id
JOIN book_copies bc ON bc.copy_id  = i.copy_id
JOIN books b        ON b.book_id   = bc.book_id
WHERE i.issue_date >= DATE_SUB(CURDATE(), INTERVAL 7 DAY)
ORDER BY i.issue_date DESC;

-- ---------------------------------------------------------------------
-- D4. DATEDIFF(later, earlier)  - number of days between two dates.
--     Days overdue for every book still out past its due date.
-- ---------------------------------------------------------------------
SELECT i.issue_id, m.name AS member, i.due_date,
       DATEDIFF(CURDATE(), i.due_date) AS days_overdue
FROM issues i
JOIN members m ON m.member_id = i.member_id
WHERE i.return_date IS NULL
  AND i.due_date < CURDATE()
ORDER BY days_overdue DESC;

-- ---------------------------------------------------------------------
-- D5. TIMESTAMPDIFF(unit, start, end)  - difference in any unit.
--     Membership tenure in months and average loan length in days.
-- ---------------------------------------------------------------------
SELECT m.name,
       m.join_date,
       TIMESTAMPDIFF(MONTH, m.join_date, CURDATE()) AS months_as_member
FROM members m
ORDER BY months_as_member DESC
LIMIT 10;

SELECT ROUND(AVG(TIMESTAMPDIFF(DAY, issue_date, return_date)), 1) AS avg_days_kept
FROM issues
WHERE return_date IS NOT NULL;

-- ---------------------------------------------------------------------
-- D6. DATE_FORMAT(date, format)  - display a date in a chosen style.
--     %d day, %b short month, %M full month, %Y year, %W weekday.
-- ---------------------------------------------------------------------
SELECT issue_id,
       DATE_FORMAT(issue_date, '%d %b %Y') AS issued_on,
       DATE_FORMAT(due_date,   '%W, %d %M %Y') AS due_on
FROM issues
WHERE return_date IS NULL
ORDER BY due_date
LIMIT 5;

-- Month-wise issue count
SELECT DATE_FORMAT(issue_date, '%Y-%m') AS month,
       COUNT(*)                         AS books_issued
FROM issues
GROUP BY DATE_FORMAT(issue_date, '%Y-%m')
ORDER BY month;

-- ---------------------------------------------------------------------
-- D7. DAYNAME(date)  - weekday name. Which weekdays are busiest?
-- ---------------------------------------------------------------------
SELECT DAYNAME(issue_date) AS weekday,
       COUNT(*)            AS issues
FROM issues
GROUP BY DAYNAME(issue_date), WEEKDAY(issue_date)
ORDER BY WEEKDAY(issue_date);

-- ---------------------------------------------------------------------
-- D8. MONTH(date) / YEAR(date)  - extract parts of a date.
--     Books issued in the current calendar month.
-- ---------------------------------------------------------------------
SELECT i.issue_id, m.name AS member, b.title, i.issue_date
FROM issues i
JOIN members m      ON m.member_id = i.member_id
JOIN book_copies bc ON bc.copy_id  = i.copy_id
JOIN books b        ON b.book_id   = bc.book_id
WHERE MONTH(i.issue_date) = MONTH(CURDATE())
  AND YEAR(i.issue_date)  = YEAR(CURDATE())
ORDER BY i.issue_date;

-- ---------------------------------------------------------------------
-- D9. LAST_DAY(date)  - last date of that month.
--     Days left in this month, and fines collected so far this month.
-- ---------------------------------------------------------------------
SELECT LAST_DAY(CURDATE())                     AS month_end,
       DATEDIFF(LAST_DAY(CURDATE()), CURDATE()) AS days_left_in_month;

SELECT COALESCE(SUM(amount_paid), 0) AS fines_collected_this_month
FROM payments
WHERE payment_date >= DATE_FORMAT(CURDATE(), '%Y-%m-01')
  AND payment_date <  LAST_DAY(CURDATE()) + INTERVAL 1 DAY;

-- ---------------------------------------------------------------------
-- D10. Combined: members whose membership expires in the next 30 days
-- ---------------------------------------------------------------------
SELECT member_id, name, email,
       DATE_FORMAT(expiry_date, '%d %b %Y')   AS expires_on,
       DATEDIFF(expiry_date, CURDATE())       AS days_left
FROM members
WHERE expiry_date BETWEEN CURDATE() AND DATE_ADD(CURDATE(), INTERVAL 30 DAY)
ORDER BY expiry_date;

-- ---------------------------------------------------------------------
-- D11. Combined: fine money collected per month
-- ---------------------------------------------------------------------
SELECT DATE_FORMAT(payment_date, '%Y-%m') AS month,
       COUNT(*)                           AS payments,
       SUM(amount_paid)                   AS amount_collected
FROM payments
GROUP BY DATE_FORMAT(payment_date, '%Y-%m')
ORDER BY month;
