-- =====================================================================
--  File 04 : STORED PROCEDURES
--  Every write procedure:
--    * validates its input and raises a clear error with SIGNAL '45000'
--    * runs inside START TRANSACTION ... COMMIT
--    * has an EXIT HANDLER that ROLLBACKs and re-raises (RESIGNAL) the
--      error, so a failed call never leaves half-written data
--  Fine calculation lives in ONE place, the trigger on issues (file 05).
-- =====================================================================
USE library_db;

DROP PROCEDURE IF EXISTS sp_issue_book;
DROP PROCEDURE IF EXISTS sp_return_book;
DROP PROCEDURE IF EXISTS sp_renew_book;
DROP PROCEDURE IF EXISTS sp_pay_fine;
DROP PROCEDURE IF EXISTS sp_mark_overdue;
DROP PROCEDURE IF EXISTS sp_member_report;

DELIMITER $$

-- ---------------------------------------------------------------------
-- sp_issue_book : lend one copy to one member
--   OUT p_issue_id : new loan id
--   OUT p_due_date : issue date + loan_days of the member's type
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_issue_book(
    IN  p_member_id INT,
    IN  p_copy_id   INT,
    OUT p_issue_id  INT,
    OUT p_due_date  DATE)
BEGIN
    DECLARE v_status      VARCHAR(10);
    DECLARE v_expiry      DATE;
    DECLARE v_max_books   INT;
    DECLARE v_loan_days   INT;
    DECLARE v_copy_status VARCHAR(10);
    DECLARE v_in_hand     INT;
    DECLARE v_overdue     INT;
    DECLARE v_balance     DECIMAL(10,2);
    DECLARE v_msg         VARCHAR(255);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    -- 1. member must exist, be ACTIVE and not expired (row locked)
    SELECT m.status, m.expiry_date, t.max_books, t.loan_days
      INTO v_status, v_expiry, v_max_books, v_loan_days
    FROM members m
    JOIN membership_types t ON t.type_id = m.type_id
    WHERE m.member_id = p_member_id
    FOR UPDATE;

    IF v_status IS NULL THEN
        SET v_msg = CONCAT('Issue refused: member ', p_member_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_status <> 'ACTIVE' THEN
        SET v_msg = CONCAT('Issue refused: member ', p_member_id, ' is ', v_status);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_expiry < CURDATE() THEN
        SET v_msg = CONCAT('Issue refused: membership expired on ',
                           DATE_FORMAT(v_expiry, '%d %b %Y'));
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 2. copy must exist and be on the shelf (row locked so two
    --    librarians cannot issue the same copy at the same moment)
    SELECT status INTO v_copy_status
    FROM book_copies
    WHERE copy_id = p_copy_id
    FOR UPDATE;

    IF v_copy_status IS NULL THEN
        SET v_msg = CONCAT('Issue refused: copy ', p_copy_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_copy_status <> 'AVAILABLE' THEN
        SET v_msg = CONCAT('Issue refused: copy ', p_copy_id, ' is ', v_copy_status);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 3. borrowing limit
    SELECT COUNT(*), COALESCE(SUM(due_date < CURDATE()), 0)
      INTO v_in_hand, v_overdue
    FROM issues
    WHERE member_id = p_member_id
      AND return_date IS NULL;

    IF v_in_hand >= v_max_books THEN
        SET v_msg = CONCAT('Issue refused: member already holds ', v_in_hand,
                           ' of ', v_max_books, ' allowed books');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 4. no overdue books in hand
    IF v_overdue > 0 THEN
        SET v_msg = CONCAT('Issue refused: member has ', v_overdue,
                           ' overdue book(s) - return them first');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 5. no unpaid / partially paid fines
    SELECT COALESCE(SUM(f.amount - COALESCE(p.paid, 0)), 0)
      INTO v_balance
    FROM fines f
    LEFT JOIN (SELECT fine_id, SUM(amount_paid) AS paid
               FROM payments GROUP BY fine_id) p ON p.fine_id = f.fine_id
    WHERE f.member_id = p_member_id
      AND f.status <> 'PAID';

    IF v_balance > 0 THEN
        SET v_msg = CONCAT('Issue refused: unpaid fine balance of Rs ', v_balance);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- all checks passed: create the loan
    -- (trigger trg_issues_after_insert marks the copy ISSUED + audit log)
    SET p_due_date = DATE_ADD(CURDATE(), INTERVAL v_loan_days DAY);

    INSERT INTO issues (copy_id, member_id, issue_date, due_date, status)
    VALUES (p_copy_id, p_member_id, CURDATE(), p_due_date, 'ISSUED');

    SET p_issue_id = LAST_INSERT_ID();

    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_return_book : take a copy back
--   OUT p_days_late : DATEDIFF(today, due_date), 0 if on time
--   OUT p_fine      : fine raised for this return (0 if none)
--   The fine row itself is inserted by trg_issues_after_update.
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_return_book(
    IN  p_issue_id  INT,
    OUT p_days_late INT,
    OUT p_fine      DECIMAL(8,2))
BEGIN
    DECLARE v_due      DATE;
    DECLARE v_returned DATE;
    DECLARE v_found    INT DEFAULT 0;
    DECLARE v_msg      VARCHAR(255);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT 1, due_date, return_date
      INTO v_found, v_due, v_returned
    FROM issues
    WHERE issue_id = p_issue_id
    FOR UPDATE;

    IF v_found = 0 THEN
        SET v_msg = CONCAT('Return refused: issue ', p_issue_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_returned IS NOT NULL THEN
        SET v_msg = CONCAT('Return refused: issue ', p_issue_id, ' was already returned on ',
                           DATE_FORMAT(v_returned, '%d %b %Y'));
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    UPDATE issues
    SET    return_date = CURDATE(),
           status      = 'RETURNED'
    WHERE  issue_id    = p_issue_id;

    SET p_days_late = GREATEST(DATEDIFF(CURDATE(), v_due), 0);

    -- read back the fine the trigger just created (0 if returned on time)
    SELECT COALESCE(MAX(amount), 0.00) INTO p_fine
    FROM fines
    WHERE issue_id = p_issue_id;

    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_renew_book : extend a loan by one more loan period
--   Rules: not yet returned, not overdue, at most 2 renewals
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_renew_book(
    IN  p_issue_id     INT,
    OUT p_new_due_date DATE)
BEGIN
    DECLARE v_found     INT DEFAULT 0;
    DECLARE v_due       DATE;
    DECLARE v_returned  DATE;
    DECLARE v_renewals  INT;
    DECLARE v_loan_days INT;
    DECLARE v_msg       VARCHAR(255);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT 1, i.due_date, i.return_date, i.renew_count, t.loan_days
      INTO v_found, v_due, v_returned, v_renewals, v_loan_days
    FROM issues i
    JOIN members          m ON m.member_id = i.member_id
    JOIN membership_types t ON t.type_id   = m.type_id
    WHERE i.issue_id = p_issue_id
    FOR UPDATE;

    IF v_found = 0 THEN
        SET v_msg = CONCAT('Renewal refused: issue ', p_issue_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_returned IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Renewal refused: book already returned';
    END IF;

    IF v_due < CURDATE() THEN
        SET v_msg = CONCAT('Renewal refused: book is ', DATEDIFF(CURDATE(), v_due),
                           ' day(s) overdue - return it and pay the fine');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_renewals >= 2 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Renewal refused: maximum of 2 renewals reached';
    END IF;

    SET p_new_due_date = DATE_ADD(v_due, INTERVAL v_loan_days DAY);

    UPDATE issues
    SET    due_date    = p_new_due_date,
           renew_count = renew_count + 1,
           status      = 'ISSUED'
    WHERE  issue_id    = p_issue_id;

    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_pay_fine : record a full or partial payment
--   trg_payments_after_insert then sets the fine to PARTIAL or PAID
--   OUT p_balance : amount still owed on this fine after the payment
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_pay_fine(
    IN  p_fine_id INT,
    IN  p_amount  DECIMAL(8,2),
    IN  p_mode    VARCHAR(10),
    OUT p_balance DECIMAL(8,2))
BEGIN
    DECLARE v_amount  DECIMAL(8,2);
    DECLARE v_paid    DECIMAL(8,2);
    DECLARE v_status  VARCHAR(10);
    DECLARE v_msg     VARCHAR(255);

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    SELECT amount, status INTO v_amount, v_status
    FROM fines
    WHERE fine_id = p_fine_id
    FOR UPDATE;

    IF v_amount IS NULL THEN
        SET v_msg = CONCAT('Payment refused: fine ', p_fine_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    IF v_status = 'PAID' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment refused: fine is already fully paid';
    END IF;

    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment refused: amount must be greater than 0';
    END IF;

    IF UPPER(COALESCE(p_mode, '')) NOT IN ('CASH', 'UPI', 'CARD') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment refused: mode must be CASH, UPI or CARD';
    END IF;

    SELECT COALESCE(SUM(amount_paid), 0) INTO v_paid
    FROM payments
    WHERE fine_id = p_fine_id;

    IF p_amount > v_amount - v_paid THEN
        SET v_msg = CONCAT('Payment refused: Rs ', p_amount, ' exceeds balance of Rs ',
                           v_amount - v_paid);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    INSERT INTO payments (fine_id, amount_paid, payment_date, mode)
    VALUES (p_fine_id, p_amount, NOW(), UPPER(p_mode));

    SET p_balance = v_amount - v_paid - p_amount;

    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_mark_overdue : nightly job  (CURSOR-based)
--   Walks every open loan past its due date, flags it OVERDUE and
--   writes an "overdue notice" line to audit_log for each member.
--   OUT p_marked : number of loans newly marked
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_mark_overdue(OUT p_marked INT)
BEGIN
    DECLARE v_done     INT DEFAULT 0;
    DECLARE v_issue_id INT;
    DECLARE v_member   VARCHAR(100);
    DECLARE v_email    VARCHAR(120);
    DECLARE v_title    VARCHAR(200);
    DECLARE v_days     INT;
    DECLARE v_fine     DECIMAL(8,2);

    DECLARE cur_overdue CURSOR FOR
        SELECT i.issue_id, m.name, m.email, b.title,
               DATEDIFF(CURDATE(), i.due_date),
               LEAST(DATEDIFF(CURDATE(), i.due_date) * t.fine_per_day, t.max_fine)
        FROM issues i
        JOIN members          m  ON m.member_id = i.member_id
        JOIN membership_types t  ON t.type_id   = m.type_id
        JOIN book_copies      bc ON bc.copy_id  = i.copy_id
        JOIN books            b  ON b.book_id   = bc.book_id
        WHERE i.return_date IS NULL
          AND i.due_date < CURDATE()
          AND i.status = 'ISSUED'
        ORDER BY i.due_date;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_marked = 0;

    START TRANSACTION;
    OPEN cur_overdue;

    overdue_loop: LOOP
        FETCH cur_overdue INTO v_issue_id, v_member, v_email, v_title, v_days, v_fine;
        IF v_done = 1 THEN
            LEAVE overdue_loop;
        END IF;

        UPDATE issues SET status = 'OVERDUE' WHERE issue_id = v_issue_id;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('issues', 'OVERDUE_NOTICE', v_issue_id,
                CONCAT('To ', v_member, ' <', v_email, '>: "', v_title, '" is ',
                       v_days, ' day(s) late, fine so far Rs ', v_fine));

        SET p_marked = p_marked + 1;
    END LOOP;

    CLOSE cur_overdue;
    COMMIT;
END$$

-- ---------------------------------------------------------------------
-- sp_member_report : one member's complete picture (4 result sets)
--   1. profile   2. books in hand   3. loan history   4. fine summary
-- ---------------------------------------------------------------------
CREATE PROCEDURE sp_member_report(IN p_member_id INT)
BEGIN
    DECLARE v_msg VARCHAR(255);

    IF NOT EXISTS (SELECT 1 FROM members WHERE member_id = p_member_id) THEN
        SET v_msg = CONCAT('Member ', p_member_id, ' does not exist');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    -- 1. profile
    SELECT m.member_id, m.name, m.email, t.type_name AS membership, m.status,
           DATE_FORMAT(m.join_date,   '%d %b %Y')       AS joined_on,
           DATE_FORMAT(m.expiry_date, '%d %b %Y')       AS expires_on,
           DATEDIFF(m.expiry_date, CURDATE())           AS days_to_expiry,
           TIMESTAMPDIFF(MONTH, m.join_date, CURDATE()) AS member_for_months
    FROM members m
    JOIN membership_types t ON t.type_id = m.type_id
    WHERE m.member_id = p_member_id;

    -- 2. books currently in hand
    SELECT i.issue_id, b.title, i.copy_id,
           i.issue_date, i.due_date, i.renew_count,
           CASE WHEN i.due_date < CURDATE()
                THEN CONCAT(DATEDIFF(CURDATE(), i.due_date), ' day(s) overdue')
                ELSE CONCAT('due in ', DATEDIFF(i.due_date, CURDATE()), ' day(s)')
           END AS loan_state
    FROM issues i
    JOIN book_copies bc ON bc.copy_id = i.copy_id
    JOIN books       b  ON b.book_id  = bc.book_id
    WHERE i.member_id = p_member_id
      AND i.return_date IS NULL
    ORDER BY i.due_date;

    -- 3. full loan history
    SELECT i.issue_id, b.title, i.issue_date, i.due_date, i.return_date, i.status,
           GREATEST(DATEDIFF(COALESCE(i.return_date, CURDATE()), i.due_date), 0) AS days_late
    FROM issues i
    JOIN book_copies bc ON bc.copy_id = i.copy_id
    JOIN books       b  ON b.book_id  = bc.book_id
    WHERE i.member_id = p_member_id
    ORDER BY i.issue_date DESC;

    -- 4. fines
    SELECT COUNT(f.fine_id)                              AS fines,
           COALESCE(SUM(f.amount), 0)                    AS total_fine,
           COALESCE(SUM(p.paid), 0)                      AS total_paid,
           COALESCE(SUM(f.amount - COALESCE(p.paid, 0)), 0) AS balance
    FROM fines f
    LEFT JOIN (SELECT fine_id, SUM(amount_paid) AS paid
               FROM payments GROUP BY fine_id) p ON p.fine_id = f.fine_id
    WHERE f.member_id = p_member_id;
END$$

DELIMITER ;

-- ---------------------------------------------------------------------
-- Optional: run the overdue job automatically every night at 01:00.
-- Needs the event scheduler:  SET GLOBAL event_scheduler = ON;
-- ---------------------------------------------------------------------
DROP EVENT IF EXISTS ev_nightly_overdue;
CREATE EVENT ev_nightly_overdue
    ON SCHEDULE EVERY 1 DAY
    STARTS TIMESTAMP(CURDATE() + INTERVAL 1 DAY, '01:00:00')
    DO CALL sp_mark_overdue(@overdue_marked);
