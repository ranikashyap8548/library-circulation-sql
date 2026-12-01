-- =====================================================================
--  File 05 : TRIGGERS
--  Triggers fire automatically on INSERT / UPDATE / DELETE, so the rules
--  hold even when someone bypasses the stored procedures and writes to
--  a table directly.
--    BEFORE triggers -> validate or adjust the row (can SIGNAL to block)
--    AFTER  triggers -> keep related tables in sync + write audit_log
-- =====================================================================
USE library_db;

DROP TRIGGER IF EXISTS trg_issues_before_insert;
DROP TRIGGER IF EXISTS trg_issues_after_insert;
DROP TRIGGER IF EXISTS trg_issues_after_update;
DROP TRIGGER IF EXISTS trg_payments_after_insert;
DROP TRIGGER IF EXISTS trg_books_before_delete;
DROP TRIGGER IF EXISTS trg_members_before_update;

DELIMITER $$

-- ---------------------------------------------------------------------
-- 1. BEFORE INSERT on issues: last line of defence for a new loan.
--    Blocks the INSERT if the copy is not on the shelf, the member is
--    at their limit, or the member owes money.
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_issues_before_insert
BEFORE INSERT ON issues
FOR EACH ROW
BEGIN
    DECLARE v_max_books   INT;
    DECLARE v_in_hand     INT;
    DECLARE v_unpaid      INT;
    DECLARE v_copy_status VARCHAR(10);
    DECLARE v_msg         VARCHAR(255);

    SELECT status INTO v_copy_status
    FROM book_copies WHERE copy_id = NEW.copy_id;

    IF v_copy_status <> 'AVAILABLE' THEN
        SET v_msg = CONCAT('Trigger blocked issue: copy ', NEW.copy_id, ' is ', v_copy_status);
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    SELECT t.max_books INTO v_max_books
    FROM members m
    JOIN membership_types t ON t.type_id = m.type_id
    WHERE m.member_id = NEW.member_id;

    SELECT COUNT(*) INTO v_in_hand
    FROM issues
    WHERE member_id = NEW.member_id AND return_date IS NULL;

    IF v_in_hand >= v_max_books THEN
        SET v_msg = CONCAT('Trigger blocked issue: member ', NEW.member_id,
                           ' already holds the maximum of ', v_max_books, ' books');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    SELECT COUNT(*) INTO v_unpaid
    FROM fines
    WHERE member_id = NEW.member_id AND status <> 'PAID';

    IF v_unpaid > 0 THEN
        SET v_msg = CONCAT('Trigger blocked issue: member ', NEW.member_id,
                           ' has ', v_unpaid, ' unpaid fine(s)');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
END$$

-- ---------------------------------------------------------------------
-- 2. AFTER INSERT on issues: take the copy off the shelf + audit
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_issues_after_insert
AFTER INSERT ON issues
FOR EACH ROW
BEGIN
    UPDATE book_copies
    SET    status  = 'ISSUED'
    WHERE  copy_id = NEW.copy_id;

    INSERT INTO audit_log (table_name, action, record_id, details)
    VALUES ('issues', 'ISSUE', NEW.issue_id,
            CONCAT('Copy ', NEW.copy_id, ' issued to member ', NEW.member_id,
                   ', due ', DATE_FORMAT(NEW.due_date, '%d %b %Y')));
END$$

-- ---------------------------------------------------------------------
-- 3. AFTER UPDATE on issues
--    a) return_date set  -> copy back to AVAILABLE, fine if late
--         fine = LEAST(DATEDIFF(return, due) * fine_per_day, max_fine)
--    b) due_date changed -> it was a renewal, log it
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_issues_after_update
AFTER UPDATE ON issues
FOR EACH ROW
BEGIN
    DECLARE v_rate DECIMAL(6,2);
    DECLARE v_cap  DECIMAL(8,2);
    DECLARE v_days INT;

    IF OLD.return_date IS NULL AND NEW.return_date IS NOT NULL THEN

        UPDATE book_copies
        SET    status  = 'AVAILABLE'
        WHERE  copy_id = NEW.copy_id
          AND  status  = 'ISSUED';

        IF NEW.return_date > NEW.due_date THEN
            SELECT t.fine_per_day, t.max_fine INTO v_rate, v_cap
            FROM members m
            JOIN membership_types t ON t.type_id = m.type_id
            WHERE m.member_id = NEW.member_id;

            SET v_days = DATEDIFF(NEW.return_date, NEW.due_date);

            INSERT INTO fines (issue_id, member_id, days_late, amount, fine_date, status)
            VALUES (NEW.issue_id, NEW.member_id, v_days,
                    LEAST(v_days * v_rate, v_cap), NEW.return_date, 'UNPAID');
        END IF;

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('issues', 'RETURN', NEW.issue_id,
                CONCAT('Copy ', NEW.copy_id, ' returned by member ', NEW.member_id,
                       IF(NEW.return_date > NEW.due_date,
                          CONCAT(', ', DATEDIFF(NEW.return_date, NEW.due_date), ' day(s) late'),
                          ', on time')));

    ELSEIF NEW.due_date <> OLD.due_date THEN

        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('issues', 'RENEW', NEW.issue_id,
                CONCAT('Renewal ', NEW.renew_count, ': due date ',
                       DATE_FORMAT(OLD.due_date, '%d %b'), ' -> ',
                       DATE_FORMAT(NEW.due_date, '%d %b %Y')));
    END IF;
END$$

-- ---------------------------------------------------------------------
-- 4. AFTER INSERT on payments: recompute the fine's status
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_payments_after_insert
AFTER INSERT ON payments
FOR EACH ROW
BEGIN
    DECLARE v_paid   DECIMAL(10,2);
    DECLARE v_amount DECIMAL(8,2);

    SELECT COALESCE(SUM(amount_paid), 0) INTO v_paid
    FROM payments WHERE fine_id = NEW.fine_id;

    SELECT amount INTO v_amount
    FROM fines WHERE fine_id = NEW.fine_id;

    UPDATE fines
    SET    status  = IF(v_paid >= v_amount, 'PAID', 'PARTIAL')
    WHERE  fine_id = NEW.fine_id;

    INSERT INTO audit_log (table_name, action, record_id, details)
    VALUES ('payments', 'PAYMENT', NEW.payment_id,
            CONCAT('Rs ', NEW.amount_paid, ' by ', NEW.mode, ' against fine ', NEW.fine_id,
                   ' (paid ', v_paid, ' of ', v_amount, ')'));
END$$

-- ---------------------------------------------------------------------
-- 5. BEFORE DELETE on books: never delete a title while a copy is out
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_books_before_delete
BEFORE DELETE ON books
FOR EACH ROW
BEGIN
    DECLARE v_out INT;
    DECLARE v_msg VARCHAR(255);

    SELECT COUNT(*) INTO v_out
    FROM book_copies
    WHERE book_id = OLD.book_id AND status = 'ISSUED';

    IF v_out > 0 THEN
        SET v_msg = CONCAT('Cannot delete "', OLD.title, '": ', v_out,
                           ' copy/copies currently issued');
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;

    INSERT INTO audit_log (table_name, action, record_id, details)
    VALUES ('books', 'DELETE', OLD.book_id, CONCAT('Deleted "', OLD.title, '"'));
END$$

-- ---------------------------------------------------------------------
-- 6. BEFORE UPDATE on members: keep status in line with expiry_date
--    * ACTIVE  member whose expiry_date has passed -> EXPIRED
--    * EXPIRED member whose expiry_date was extended -> ACTIVE
--    SUSPENDED members are left alone (a librarian decision).
-- ---------------------------------------------------------------------
CREATE TRIGGER trg_members_before_update
BEFORE UPDATE ON members
FOR EACH ROW
BEGIN
    IF NEW.status = 'ACTIVE' AND NEW.expiry_date < CURDATE() THEN
        SET NEW.status = 'EXPIRED';
    ELSEIF OLD.status = 'EXPIRED' AND NEW.status = 'EXPIRED'
           AND NEW.expiry_date >= CURDATE() THEN
        SET NEW.status = 'ACTIVE';
    END IF;

    IF NEW.status <> OLD.status THEN
        INSERT INTO audit_log (table_name, action, record_id, details)
        VALUES ('members', 'STATUS', NEW.member_id,
                CONCAT(OLD.status, ' -> ', NEW.status,
                       ' (expiry ', DATE_FORMAT(NEW.expiry_date, '%d %b %Y'), ')'));
    END IF;
END$$

DELIMITER ;
