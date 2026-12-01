-- =====================================================================
--  File 09 : QUICK ACTIONS  (cheat sheet for the viva)
--  Click inside ONE block and press Ctrl+Enter to run just that line.
--  Change the numbers (member id, copy id, issue id, fine id) as needed.
-- =====================================================================
USE library_db;
SET SQL_SAFE_UPDATES = 0;


-- ---------------------------------------------------------------------
-- A. LOOK-UPS (find the ids you need first)
-- ---------------------------------------------------------------------
-- Copies on the shelf (pick a copy_id to issue)
SELECT bc.copy_id, b.title, bc.shelf_location
FROM book_copies bc JOIN books b ON b.book_id = bc.book_id
WHERE bc.status = 'AVAILABLE' ORDER BY bc.copy_id;

-- Members who are allowed to borrow right now (pick a member_id)
SELECT member_id, name, membership, books_in_hand, slots_left, borrowing_status
FROM vw_active_members_summary ORDER BY member_id;

-- Books currently out (pick an issue_id to return or renew)
SELECT i.issue_id, m.name, b.title, i.issue_date, i.due_date, i.renew_count
FROM issues i
JOIN members m      ON m.member_id = i.member_id
JOIN book_copies bc ON bc.copy_id  = i.copy_id
JOIN books b        ON b.book_id   = bc.book_id
WHERE i.return_date IS NULL ORDER BY i.due_date;

-- Fines not fully paid (pick a fine_id to pay)
SELECT f.fine_id, m.name, f.amount, f.status
FROM fines f JOIN members m ON m.member_id = f.member_id
WHERE f.status <> 'PAID';


-- ---------------------------------------------------------------------
-- B. DESK ACTIONS (stored procedures)
-- ---------------------------------------------------------------------
-- Issue a book:  sp_issue_book(member_id, copy_id, OUT issue_id, OUT due_date)
CALL sp_issue_book(13, 4, @new_issue, @due);
SELECT @new_issue AS issue_id, @due AS due_date;

-- Return a book:  sp_return_book(issue_id, OUT days_late, OUT fine)
CALL sp_return_book(@new_issue, @days_late, @fine);
SELECT @days_late AS days_late, @fine AS fine;

-- Return a LATE book (shows the trigger creating a fine). Use an overdue issue_id:
SELECT issue_id, member, book, days_overdue, est_fine FROM vw_overdue_books;
-- CALL sp_return_book(<issue_id from above>, @d, @f);  SELECT @d, @f;

-- Renew a book:  sp_renew_book(issue_id, OUT new_due_date)
CALL sp_issue_book(15, 8, @renew_issue, @due);
CALL sp_renew_book(@renew_issue, @new_due);
SELECT @new_due AS new_due_date;

-- Pay a fine:  sp_pay_fine(fine_id, amount, 'CASH' | 'UPI' | 'CARD', OUT balance)
-- CALL sp_pay_fine(<fine_id>, 10, 'UPI', @bal);  SELECT @bal AS balance_left;

-- Run the overdue job (cursor procedure)
CALL sp_mark_overdue(@marked);
SELECT @marked AS newly_marked_overdue;

-- Full report for one member (4 result tabs)
CALL sp_member_report(6);


-- ---------------------------------------------------------------------
-- C. ADD / CHANGE DATA (triggers fire where noted)
-- ---------------------------------------------------------------------
-- Add a new member (student, 1-year membership)
INSERT INTO members (name, email, phone, type_id, join_date, expiry_date)
VALUES ('Demo Student', 'demo.student@example.com', '9810000099', 1,
        CURDATE(), DATE_ADD(CURDATE(), INTERVAL 1 YEAR));
SELECT * FROM members ORDER BY member_id DESC LIMIT 1;

-- Add a new book with one copy
INSERT INTO books (isbn, title, author_id, publisher_id, category_id, publish_year, price)
VALUES ('9789300000318', 'Let Us C', 1, 1, 1, 2023, 399.00);
INSERT INTO book_copies (book_id, shelf_location) VALUES (LAST_INSERT_ID(), 'CS-R31-A');
SELECT b.book_id, b.title, bc.copy_id, bc.status
FROM books b JOIN book_copies bc ON bc.book_id = b.book_id
ORDER BY b.book_id DESC LIMIT 1;

-- Expire a membership -> trigger sets status to EXPIRED automatically
UPDATE members SET expiry_date = CURDATE() - INTERVAL 1 DAY WHERE member_id = 13;
SELECT member_id, name, status, expiry_date FROM members WHERE member_id = 13;

-- Renew it again -> trigger sets status back to ACTIVE
UPDATE members SET expiry_date = CURDATE() + INTERVAL 1 YEAR WHERE member_id = 13;
SELECT member_id, name, status, expiry_date FROM members WHERE member_id = 13;

-- Try to delete a book that is out on loan -> trigger blocks it (shows an error)
-- DELETE FROM books WHERE book_id = 1;


-- ---------------------------------------------------------------------
-- D. REPORTS (views)
-- ---------------------------------------------------------------------
SELECT * FROM vw_overdue_books ORDER BY days_overdue DESC;
SELECT * FROM vw_available_books;
SELECT * FROM vw_member_fines ORDER BY balance DESC;
SELECT * FROM vw_popular_books;
SELECT * FROM vw_monthly_circulation ORDER BY month;
SELECT * FROM vw_active_members_summary;
SELECT * FROM audit_log ORDER BY log_id DESC;


-- ---------------------------------------------------------------------
-- E. SHOW THE CODE / STRUCTURE (if asked "show me the trigger")
-- ---------------------------------------------------------------------
SHOW TABLES;
DESCRIBE issues;
SHOW FULL TABLES WHERE Table_type = 'VIEW';
SHOW PROCEDURE STATUS WHERE Db = 'library_db';
SHOW TRIGGERS;
SHOW CREATE PROCEDURE sp_issue_book;
SHOW CREATE TRIGGER trg_issues_after_update;
SHOW CREATE VIEW vw_overdue_books;
