-- =====================================================================
--  File 08 : DEMONSTRATION / TEST SCRIPT
--  Walks through a day at the circulation desk: calls every procedure,
--  shows each trigger's effect with before/after SELECTs, and
--  deliberately breaks every rule to show the validation messages.
--
--  Expected failures are run through sp_demo_try(), which catches the
--  error and prints it as a result row. That way the whole file still
--  runs top to bottom without Workbench stopping at the first error.
-- =====================================================================
USE library_db;
SET SQL_SAFE_UPDATES = 0;

DROP PROCEDURE IF EXISTS sp_demo_try;
DELIMITER $$
-- Test helper: runs one SQL statement; reports BLOCKED + the message if
-- it raises an error, or ALLOWED if it succeeds.
CREATE PROCEDURE sp_demo_try(IN p_test VARCHAR(120), IN p_sql TEXT)
BEGIN
    DECLARE v_msg   TEXT;
    DECLARE v_errno INT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT, v_errno = MYSQL_ERRNO;
        SELECT p_test AS test_case, 'BLOCKED' AS outcome, v_errno AS error_code, v_msg AS message;
    END;

    SET @demo_sql = p_sql;
    PREPARE demo_stmt FROM @demo_sql;
    EXECUTE demo_stmt;
    DEALLOCATE PREPARE demo_stmt;
    SELECT p_test AS test_case, 'ALLOWED' AS outcome, NULL AS error_code, 'no error' AS message;
END$$
DELIMITER ;


-- =====================================================================
-- STEP 1. Start of day: run the nightly overdue job (CURSOR procedure)
-- =====================================================================
SELECT status, COUNT(*) AS loans FROM issues GROUP BY status;      -- before

CALL sp_mark_overdue(@marked);
SELECT @marked AS loans_marked_overdue;                             -- expect 8

SELECT status, COUNT(*) AS loans FROM issues GROUP BY status;      -- after
SELECT record_id AS issue_id, details
FROM audit_log WHERE action = 'OVERDUE_NOTICE' ORDER BY log_id;    -- 8 notices

-- Running it again marks nothing: it only picks up loans still 'ISSUED'
CALL sp_mark_overdue(@marked);
SELECT @marked AS marked_on_second_run;                             -- expect 0


-- =====================================================================
-- STEP 2. Successful issue: member 3 (clean record) borrows copy 3
--         trigger trg_issues_after_insert flips the copy to ISSUED
-- =====================================================================
SELECT copy_id, status FROM book_copies WHERE copy_id = 3;          -- AVAILABLE

CALL sp_issue_book(3, 3, @issue_id, @due);
SELECT @issue_id AS new_issue_id, @due AS due_date,
       DATEDIFF(@due, CURDATE()) AS loan_days;                      -- 14 days (student)

SELECT copy_id, status FROM book_copies WHERE copy_id = 3;          -- ISSUED (trigger)
SELECT * FROM audit_log WHERE action = 'ISSUE' ORDER BY log_id DESC LIMIT 1;


-- =====================================================================
-- STEP 3. Renewals: allowed twice, third one is refused
-- =====================================================================
CALL sp_renew_book(@issue_id, @new_due);
SELECT @new_due AS due_after_renewal_1;
CALL sp_renew_book(@issue_id, @new_due);
SELECT @new_due AS due_after_renewal_2;

CALL sp_demo_try('Third renewal of the same loan',
                 CONCAT('CALL sp_renew_book(', @issue_id, ', @x)'));

SELECT issue_id, due_date, renew_count FROM issues WHERE issue_id = @issue_id;


-- =====================================================================
-- STEP 4. Validation: each rule in sp_issue_book, broken on purpose
-- =====================================================================
CALL sp_demo_try('Member does not exist (999)',        'CALL sp_issue_book(999, 7, @x, @y)');
CALL sp_demo_try('Suspended member (24)',              'CALL sp_issue_book(24, 7, @x, @y)');
CALL sp_demo_try('Expired membership (25)',            'CALL sp_issue_book(25, 7, @x, @y)');
CALL sp_demo_try('Copy already issued (copy 1)',       'CALL sp_issue_book(2, 1, @x, @y)');
CALL sp_demo_try('Lost copy (copy 60)',                'CALL sp_issue_book(2, 60, @x, @y)');
CALL sp_demo_try('Borrowing limit reached (member 1)', 'CALL sp_issue_book(1, 7, @x, @y)');
CALL sp_demo_try('Has overdue books (member 4)',       'CALL sp_issue_book(4, 7, @x, @y)');
CALL sp_demo_try('Has unpaid fine (member 2)',         'CALL sp_issue_book(2, 7, @x, @y)');

-- Same rules hold even if someone skips the procedure and INSERTs directly:
-- trigger trg_issues_before_insert blocks it.
CALL sp_demo_try('Direct INSERT for member at limit (trigger)',
    'INSERT INTO issues (copy_id, member_id, issue_date, due_date)
     VALUES (7, 1, CURDATE(), CURDATE() + INTERVAL 14 DAY)');
CALL sp_demo_try('Direct INSERT of an issued copy (trigger)',
    'INSERT INTO issues (copy_id, member_id, issue_date, due_date)
     VALUES (1, 3, CURDATE(), CURDATE() + INTERVAL 14 DAY)');

-- A failed call leaves no partial data behind (ROLLBACK in handler)
SELECT COUNT(*) AS loans_for_member_24_today
FROM issues WHERE member_id = 24 AND issue_date = CURDATE();        -- 0


-- =====================================================================
-- STEP 5. Paying a fine: partial, over-payment, then full
--         trigger trg_payments_after_insert updates the fine status
-- =====================================================================
SELECT fine_id INTO @fine FROM fines WHERE member_id = 2 AND status <> 'PAID' LIMIT 1;
SELECT fine_id, amount, status FROM fines WHERE fine_id = @fine;    -- 30.00 UNPAID

CALL sp_pay_fine(@fine, 10, 'UPI', @balance);
SELECT @balance AS balance_left;                                    -- 20.00
SELECT fine_id, amount, status FROM fines WHERE fine_id = @fine;    -- PARTIAL

CALL sp_demo_try('Pay more than the balance',
                 CONCAT('CALL sp_pay_fine(', @fine, ', 50, ''CASH'', @b)'));
CALL sp_demo_try('Pay a zero amount',
                 CONCAT('CALL sp_pay_fine(', @fine, ', 0, ''CASH'', @b)'));

CALL sp_pay_fine(@fine, 20, 'CASH', @balance);
SELECT @balance AS balance_left;                                    -- 0.00
SELECT fine_id, amount, status FROM fines WHERE fine_id = @fine;    -- PAID

CALL sp_demo_try('Pay a fine that is already PAID',
                 CONCAT('CALL sp_pay_fine(', @fine, ', 5, ''CASH'', @b)'));

-- With the fine cleared, member 2 can borrow again
CALL sp_issue_book(2, 7, @issue2, @due2);
SELECT @issue2 AS issue_id_for_member_2, @due2 AS due_date;


-- =====================================================================
-- STEP 6. Late return: member 6 brings back an overdue book
--         trigger trg_issues_after_update creates the fine
--         Student rate Rs 5/day, so 16 days late -> Rs 80
-- =====================================================================
SELECT issue_id INTO @late_issue
FROM issues WHERE member_id = 6 AND return_date IS NULL LIMIT 1;

SELECT i.issue_id, i.copy_id, i.due_date, DATEDIFF(CURDATE(), i.due_date) AS days_late,
       bc.status AS copy_status
FROM issues i JOIN book_copies bc ON bc.copy_id = i.copy_id
WHERE i.issue_id = @late_issue;                                     -- copy ISSUED

CALL sp_return_book(@late_issue, @days_late, @fine_amt);
SELECT @days_late AS days_late, @fine_amt AS fine_raised;           -- 16, 80.00

SELECT i.issue_id, i.return_date, i.status, bc.status AS copy_status
FROM issues i JOIN book_copies bc ON bc.copy_id = i.copy_id
WHERE i.issue_id = @late_issue;                                     -- RETURNED, AVAILABLE
SELECT * FROM fines WHERE issue_id = @late_issue;                   -- new fine row

-- Fine cap: member 12's book is 31 days late; 31 x 5 = 155, under the
-- Rs 200 student cap, so the full 155 is charged
SELECT issue_id INTO @capped FROM issues WHERE member_id = 12 AND return_date IS NULL LIMIT 1;
CALL sp_return_book(@capped, @d, @f);
SELECT @d AS days_late, @f AS fine_raised;                          -- 31, 155.00

CALL sp_demo_try('Return the same loan twice',
                 CONCAT('CALL sp_return_book(', @late_issue, ', @d, @f)'));
CALL sp_demo_try('Renew an overdue book (member 7)',
                 CONCAT('CALL sp_renew_book(',
                        (SELECT issue_id FROM issues WHERE member_id = 7 AND return_date IS NULL LIMIT 1),
                        ', @x)'));


-- =====================================================================
-- STEP 7. On-time return: member 3 returns today's book, so no fine
-- =====================================================================
CALL sp_return_book(@issue_id, @d, @f);
SELECT @d AS days_late, @f AS fine_raised;                          -- 0, 0.00
SELECT copy_id, status FROM book_copies WHERE copy_id = 3;          -- AVAILABLE again


-- =====================================================================
-- STEP 8. Deleting books (trigger trg_books_before_delete)
-- =====================================================================
CALL sp_demo_try('Delete a title with a copy out on loan (book 1)',
                 'DELETE FROM books WHERE book_id = 1');

INSERT INTO books (isbn, title, author_id, publisher_id, category_id, publish_year, price)
VALUES ('9789399999999', 'Catalogue Test Entry', 1, 1, 1, 2024, 100.00);
SET @temp_book = LAST_INSERT_ID();
CALL sp_demo_try('Delete a title with no copies',
                 CONCAT('DELETE FROM books WHERE book_id = ', @temp_book));


-- =====================================================================
-- STEP 9. Membership status trigger (trg_members_before_update)
-- =====================================================================
-- a) An active member's expiry date passes, so status becomes EXPIRED
SELECT member_id, name, status, expiry_date FROM members WHERE member_id = 11;
UPDATE members SET expiry_date = CURDATE() - INTERVAL 1 DAY WHERE member_id = 11;
SELECT member_id, name, status, expiry_date FROM members WHERE member_id = 11;   -- EXPIRED

-- b) An expired member renews, so status goes back to ACTIVE
UPDATE members SET expiry_date = CURDATE() + INTERVAL 365 DAY WHERE member_id = 25;
SELECT member_id, name, status, expiry_date FROM members WHERE member_id = 25;   -- ACTIVE

-- ...but member 25 still owes Rs 80, so borrowing is still blocked
CALL sp_demo_try('Renewed member 25 still has an unpaid fine',
                 'CALL sp_issue_book(25, 8, @x, @y)');


-- =====================================================================
-- STEP 10. Member report procedure (4 result sets)
--          Member 6: 2 past loans, 2 fines (one partly paid, one new)
-- =====================================================================
CALL sp_member_report(6);
CALL sp_demo_try('Report for a member that does not exist',
                 'CALL sp_member_report(999)');


-- =====================================================================
-- STEP 11. Views after the day's activity
-- =====================================================================
SELECT * FROM vw_overdue_books ORDER BY days_overdue DESC;
SELECT * FROM vw_available_books WHERE available_copies = 0;
SELECT * FROM vw_member_fines ORDER BY balance DESC;
SELECT * FROM vw_popular_books WHERE popularity_rank <= 5;
SELECT * FROM vw_monthly_circulation ORDER BY month;
SELECT * FROM vw_active_members_summary ORDER BY member_id;


-- =====================================================================
-- STEP 12. Everything the triggers and procedures logged today
-- =====================================================================
SELECT log_id, table_name, action, record_id, details, logged_at
FROM audit_log
ORDER BY log_id;
