-- =====================================================================
--  File 02 : SAMPLE DATA
--  All dates are RELATIVE to CURDATE(), so overdue / due-soon cases are
--  correct whenever the script is run.
--  Loaded BEFORE triggers are created, so derived values (copy status,
--  fines, fine status) are filled in explicitly at the end of this file.
-- =====================================================================
USE library_db;
SET SQL_SAFE_UPDATES = 0;

-- ---------------------------------------------------------------------
-- Categories (8)
-- ---------------------------------------------------------------------
INSERT INTO categories (category_id, name) VALUES
 (1,'Computer Science'),(2,'Mathematics'),(3,'Physics'),(4,'Fiction'),
 (5,'History'),(6,'Economics'),(7,'Self-Help'),(8,'Biography');

-- ---------------------------------------------------------------------
-- Authors (15)
-- ---------------------------------------------------------------------
INSERT INTO authors (author_id, name, country) VALUES
 (1,'Abraham Silberschatz','USA'),
 (2,'Thomas H. Cormen','USA'),
 (3,'Andrew S. Tanenbaum','Netherlands'),
 (4,'B. S. Grewal','India'),
 (5,'H. C. Verma','India'),
 (6,'R. K. Narayan','India'),
 (7,'Ruskin Bond','India'),
 (8,'Bipan Chandra','India'),
 (9,'Yuval Noah Harari','Israel'),
 (10,'Raghuram Rajan','India'),
 (11,'Amartya Sen','India'),
 (12,'Dale Carnegie','USA'),
 (13,'Robin Sharma','Canada'),
 (14,'A. P. J. Abdul Kalam','India'),
 (15,'Walter Isaacson','USA');

-- ---------------------------------------------------------------------
-- Publishers (6)
-- ---------------------------------------------------------------------
INSERT INTO publishers (publisher_id, name, city) VALUES
 (1,'Pearson Education','Noida'),
 (2,'McGraw-Hill Education','New Delhi'),
 (3,'Khanna Publishers','New Delhi'),
 (4,'Bharati Bhawan','Patna'),
 (5,'Penguin Random House India','Gurugram'),
 (6,'HarperCollins India','Noida');

-- ---------------------------------------------------------------------
-- Books (30)  -- 2 titles per author
-- ---------------------------------------------------------------------
INSERT INTO books (book_id, isbn, title, author_id, publisher_id, category_id, publish_year, price) VALUES
 (1, '9789300000011','Database System Concepts',                     1, 2, 1, 2019, 895.00),
 (2, '9789300000028','Operating System Concepts',                    1, 2, 1, 2018, 799.00),
 (3, '9789300000035','Introduction to Algorithms',                   2, 1, 1, 2022, 1250.00),
 (4, '9789300000042','Algorithms Unlocked',                          2, 1, 1, 2013, 450.00),
 (5, '9789300000059','Computer Networks',                            3, 1, 1, 2021, 875.00),
 (6, '9789300000066','Modern Operating Systems',                     3, 1, 1, 2015, 820.00),
 (7, '9789300000073','Higher Engineering Mathematics',               4, 3, 2, 2020, 725.00),
 (8, '9789300000080','Numerical Methods in Engineering and Science', 4, 3, 2, 2014, 410.00),
 (9, '9789300000097','Concepts of Physics Vol. 1',                   5, 4, 3, 2017, 465.00),
 (10,'9789300000103','Concepts of Physics Vol. 2',                   5, 4, 3, 2017, 465.00),
 (11,'9789300000110','Malgudi Days',                                 6, 5, 4, 2006, 299.00),
 (12,'9789300000127','The Guide',                                    6, 5, 4, 2010, 250.00),
 (13,'9789300000134','The Blue Umbrella',                            7, 5, 4, 2016, 150.00),
 (14,'9789300000141','The Room on the Roof',                         7, 5, 4, 2015, 199.00),
 (15,'9789300000158','India''s Struggle for Independence',           8, 5, 5, 2016, 499.00),
 (16,'9789300000165','History of Modern India',                      8, 5, 5, 2009, 350.00),
 (17,'9789300000172','Sapiens: A Brief History of Humankind',        9, 6, 5, 2015, 599.00),
 (18,'9789300000189','Homo Deus',                                    9, 6, 5, 2017, 550.00),
 (19,'9789300000196','I Do What I Do',                              10, 6, 6, 2017, 699.00),
 (20,'9789300000202','Fault Lines',                                 10, 6, 6, 2010, 499.00),
 (21,'9789300000219','Development as Freedom',                      11, 5, 6, 2001, 425.00),
 (22,'9789300000226','The Argumentative Indian',                    11, 5, 6, 2006, 450.00),
 (23,'9789300000233','How to Win Friends and Influence People',     12, 6, 7, 2010, 199.00),
 (24,'9789300000240','How to Stop Worrying and Start Living',       12, 6, 7, 2010, 199.00),
 (25,'9789300000257','The Monk Who Sold His Ferrari',               13, 6, 7, 2003, 250.00),
 (26,'9789300000264','The 5 AM Club',                               13, 6, 7, 2018, 350.00),
 (27,'9789300000271','Wings of Fire',                               14, 5, 8, 1999, 275.00),
 (28,'9789300000288','Ignited Minds',                               14, 5, 7, 2002, 225.00),
 (29,'9789300000295','Steve Jobs',                                  15, 6, 8, 2011, 799.00),
 (30,'9789300000301','Einstein: His Life and Universe',             15, 6, 8, 2008, 699.00);

-- ---------------------------------------------------------------------
-- Copies (60) -- 2 copies per title: book b -> copies (2b-1, 2b)
-- Shelf code = category prefix + rack + position, e.g. CS-R01-A
-- ---------------------------------------------------------------------
INSERT INTO book_copies (copy_id, book_id, shelf_location)
SELECT  2 * b.book_id - 1 + n.k                                  AS copy_id,
        b.book_id,
        CONCAT(ELT(b.category_id,'CS','MA','PH','FI','HI','EC','SH','BI'),
               '-R', LPAD(b.book_id, 2, '0'),
               '-', ELT(n.k + 1, 'A', 'B'))                     AS shelf_location
FROM books b
CROSS JOIN (SELECT 0 AS k UNION ALL SELECT 1) n
ORDER BY copy_id;

-- ---------------------------------------------------------------------
-- Membership types (3)
-- ---------------------------------------------------------------------
INSERT INTO membership_types (type_id, type_name, max_books, loan_days, fine_per_day, max_fine) VALUES
 (1,'STUDENT', 3, 14,  5.00, 200.00),
 (2,'FACULTY', 6, 30,  2.00, 150.00),
 (3,'PUBLIC',  2,  7, 10.00, 300.00);

-- ---------------------------------------------------------------------
-- Members (25): 1-15 students, 16-21 faculty, 22-25 public
--   #10, #20 expire within 30 days | #24 SUSPENDED | #25 EXPIRED
-- ---------------------------------------------------------------------
INSERT INTO members (member_id, name, email, phone, type_id, join_date, expiry_date, status) VALUES
 (1, 'Aarav Sharma',      'aarav.sharma@example.com',     '9810000001', 1, CURDATE() - INTERVAL 300 DAY, CURDATE() + INTERVAL  65 DAY, 'ACTIVE'),
 (2, 'Diya Patel',        'diya.patel@example.com',       '9810000002', 1, CURDATE() - INTERVAL 280 DAY, CURDATE() + INTERVAL  85 DAY, 'ACTIVE'),
 (3, 'Rohan Verma',       'rohan.verma@example.com',      '9810000003', 1, CURDATE() - INTERVAL 250 DAY, CURDATE() + INTERVAL 115 DAY, 'ACTIVE'),
 (4, 'Ananya Iyer',       'ananya.iyer@example.com',      '9810000004', 1, CURDATE() - INTERVAL 240 DAY, CURDATE() + INTERVAL 125 DAY, 'ACTIVE'),
 (5, 'Kabir Singh',       'kabir.singh@example.com',      '9810000005', 1, CURDATE() - INTERVAL 220 DAY, CURDATE() + INTERVAL 145 DAY, 'ACTIVE'),
 (6, 'Ishita Reddy',      'ishita.reddy@example.com',     '9810000006', 1, CURDATE() - INTERVAL 210 DAY, CURDATE() + INTERVAL 155 DAY, 'ACTIVE'),
 (7, 'Vivaan Gupta',      'vivaan.gupta@example.com',     '9810000007', 1, CURDATE() - INTERVAL 200 DAY, CURDATE() + INTERVAL 165 DAY, 'ACTIVE'),
 (8, 'Meera Nair',        'meera.nair@example.com',       '9810000008', 1, CURDATE() - INTERVAL 190 DAY, CURDATE() + INTERVAL 175 DAY, 'ACTIVE'),
 (9, 'Arjun Mehta',       'arjun.mehta@example.com',      '9810000009', 1, CURDATE() - INTERVAL 180 DAY, CURDATE() + INTERVAL 185 DAY, 'ACTIVE'),
 (10,'Saanvi Joshi',      'saanvi.joshi@example.com',     '9810000010', 1, CURDATE() - INTERVAL 353 DAY, CURDATE() + INTERVAL  12 DAY, 'ACTIVE'),
 (11,'Aditya Rao',        'aditya.rao@example.com',       '9810000011', 1, CURDATE() - INTERVAL 160 DAY, CURDATE() + INTERVAL 205 DAY, 'ACTIVE'),
 (12,'Kavya Menon',       'kavya.menon@example.com',      '9810000012', 1, CURDATE() - INTERVAL 150 DAY, CURDATE() + INTERVAL 215 DAY, 'ACTIVE'),
 (13,'Reyansh Kapoor',    'reyansh.kapoor@example.com',   '9810000013', 1, CURDATE() - INTERVAL 140 DAY, CURDATE() + INTERVAL 225 DAY, 'ACTIVE'),
 (14,'Tanvi Desai',       'tanvi.desai@example.com',      '9810000014', 1, CURDATE() - INTERVAL 130 DAY, CURDATE() + INTERVAL 235 DAY, 'ACTIVE'),
 (15,'Dhruv Malhotra',    'dhruv.malhotra@example.com',   '9810000015', 1, CURDATE() - INTERVAL 120 DAY, CURDATE() + INTERVAL 245 DAY, 'ACTIVE'),
 (16,'Dr. Sunita Krishnan','sunita.krishnan@example.com', '9810000016', 2, CURDATE() - INTERVAL 700 DAY, CURDATE() + INTERVAL 395 DAY, 'ACTIVE'),
 (17,'Prof. Rajesh Kulkarni','rajesh.kulkarni@example.com','9810000017',2, CURDATE() - INTERVAL 650 DAY, CURDATE() + INTERVAL 445 DAY, 'ACTIVE'),
 (18,'Dr. Neha Bhatt',    'neha.bhatt@example.com',       '9810000018', 2, CURDATE() - INTERVAL 600 DAY, CURDATE() + INTERVAL 495 DAY, 'ACTIVE'),
 (19,'Prof. Vikram Sethi','vikram.sethi@example.com',     '9810000019', 2, CURDATE() - INTERVAL 500 DAY, CURDATE() + INTERVAL 230 DAY, 'ACTIVE'),
 (20,'Dr. Priya Chauhan', 'priya.chauhan@example.com',    '9810000020', 2, CURDATE() - INTERVAL 705 DAY, CURDATE() + INTERVAL  25 DAY, 'ACTIVE'),
 (21,'Prof. Anil Saxena', 'anil.saxena@example.com',      '9810000021', 2, CURDATE() - INTERVAL 400 DAY, CURDATE() + INTERVAL 330 DAY, 'ACTIVE'),
 (22,'Rahul Khanna',      'rahul.khanna@example.com',     '9810000022', 3, CURDATE() - INTERVAL 200 DAY, CURDATE() + INTERVAL 165 DAY, 'ACTIVE'),
 (23,'Pooja Bansal',      'pooja.bansal@example.com',     '9810000023', 3, CURDATE() - INTERVAL 180 DAY, CURDATE() + INTERVAL 185 DAY, 'ACTIVE'),
 (24,'Sameer Qureshi',    'sameer.qureshi@example.com',   '9810000024', 3, CURDATE() - INTERVAL 150 DAY, CURDATE() + INTERVAL 215 DAY, 'SUSPENDED'),
 (25,'Nikhil Agarwal',    'nikhil.agarwal@example.com',   '9810000025', 3, CURDATE() - INTERVAL 370 DAY, CURDATE() - INTERVAL   5 DAY, 'EXPIRED');

-- ---------------------------------------------------------------------
-- Issues (50) over the last ~3 months.
-- A staging table holds "days ago" offsets; due_date is then derived
-- from each member's loan_days, so the data is always self-consistent.
--   20 returned on time | 12 returned late | 10 out, not yet due
--    8 out and overdue
-- ---------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS seed_issues;
CREATE TEMPORARY TABLE seed_issues (
  member_id  INT NOT NULL,
  copy_id    INT NOT NULL,
  issue_ago  INT NOT NULL,      -- issued N days ago
  return_ago INT NULL           -- returned N days ago (NULL = still out)
);

INSERT INTO seed_issues (member_id, copy_id, issue_ago, return_ago) VALUES
 -- returned (on time and late)
 (11, 1, 88, 80), (20, 1, 70, 45), ( 2, 1, 40, 20),
 (13, 2, 75, 70), ( 3, 2, 60, 52), (14, 2, 45, 25),
 (15, 5, 85, 70), (21, 5, 65, 30),
 (16, 6, 80, 60), ( 5, 6, 55, 40),
 ( 7,33, 70, 58), (22,33, 50, 35), ( 3,33, 30, 18),
 (17,34, 75, 50), (25,34, 45, 30),
 ( 8,53, 80, 68), (12,53, 60, 30),
 (10,54, 70, 58), (23,54, 55, 49),
 ( 9, 3, 85, 75), (11, 7, 60, 50), (13,11, 50, 40), (14,15, 70, 64),
 (19,19, 88, 60), (24,23, 80, 40), (15,27, 40, 22), (20,31, 65, 40),
 (21,35, 85, 50), ( 4,37, 50, 38), ( 6,43, 75, 55), (17,47, 40, 15),
 ( 5,51, 35, 22),
 -- currently out, not yet due
 ( 1, 1,  3, NULL), ( 1, 5,  5, NULL), ( 1,33, 10, NULL),
 (16,53, 12, NULL), (16,21, 20, NULL), (17, 9, 25, NULL),
 (22,25,  2, NULL), ( 5,13,  6, NULL), ( 8,41,  1, NULL), (10,45,  9, NULL),
 -- currently out and OVERDUE
 ( 4, 2, 20, NULL), ( 6, 6, 30, NULL), ( 7,34, 18, NULL), (18,54, 40, NULL),
 (23,26, 15, NULL), (12,17, 45, NULL), (19,29, 50, NULL), ( 9,49, 16, NULL);

INSERT INTO issues (copy_id, member_id, issue_date, due_date, return_date, renew_count, status)
SELECT s.copy_id,
       s.member_id,
       CURDATE() - INTERVAL s.issue_ago DAY                                  AS issue_date,
       DATE_ADD(CURDATE() - INTERVAL s.issue_ago DAY, INTERVAL t.loan_days DAY) AS due_date,
       IF(s.return_ago IS NULL, NULL, CURDATE() - INTERVAL s.return_ago DAY) AS return_date,
       0,
       -- Open loans start as ISSUED; the nightly job sp_mark_overdue()
       -- flags the overdue ones (see the demo script).
       IF(s.return_ago IS NULL, 'ISSUED', 'RETURNED')                        AS status
FROM seed_issues s
JOIN members          m ON m.member_id = s.member_id
JOIN membership_types t ON t.type_id   = m.type_id
ORDER BY s.issue_ago DESC, s.copy_id;

DROP TEMPORARY TABLE seed_issues;

-- ---------------------------------------------------------------------
-- Copy status: copies on loan are ISSUED; one copy damaged, one lost
-- ---------------------------------------------------------------------
UPDATE book_copies
SET    status = 'ISSUED'
WHERE  copy_id IN (SELECT copy_id FROM issues WHERE return_date IS NULL);

UPDATE book_copies SET status = 'DAMAGED' WHERE copy_id = 58;
UPDATE book_copies SET status = 'LOST'    WHERE copy_id = 60;

-- ---------------------------------------------------------------------
-- Fines for every late return:  LEAST(days_late * rate, cap)
-- (the same rule the trigger applies to new returns)
-- ---------------------------------------------------------------------
INSERT INTO fines (issue_id, member_id, days_late, amount, fine_date, status)
SELECT i.issue_id,
       i.member_id,
       DATEDIFF(i.return_date, i.due_date)                                        AS days_late,
       LEAST(DATEDIFF(i.return_date, i.due_date) * t.fine_per_day, t.max_fine)    AS amount,
       i.return_date,
       'UNPAID'
FROM issues i
JOIN members          m ON m.member_id = i.member_id
JOIN membership_types t ON t.type_id   = m.type_id
WHERE i.return_date > i.due_date
ORDER BY i.issue_id;

-- ---------------------------------------------------------------------
-- Payments: 6 fines paid in full, 2 paid in part, 4 left unpaid
-- ---------------------------------------------------------------------
INSERT INTO payments (fine_id, amount_paid, payment_date, mode)
SELECT f.fine_id,
       CASE
            WHEN i.member_id = 22 AND i.copy_id = 33 THEN 50.00   -- partial
            WHEN i.member_id =  6 AND i.copy_id = 43 THEN 10.00   -- partial
            ELSE f.amount                                         -- full
       END,
       TIMESTAMP(f.fine_date + INTERVAL 2 DAY, '11:30:00'),
       ELT(1 + f.fine_id % 3, 'CASH', 'UPI', 'CARD')
FROM fines f
JOIN issues i ON i.issue_id = f.issue_id
WHERE (i.member_id, i.copy_id) IN ((15,5),(21,5),(5,6),(22,33),(12,53),(15,27),(21,35),(6,43))
ORDER BY f.fine_id;

UPDATE fines f
JOIN  (SELECT fine_id, SUM(amount_paid) AS paid FROM payments GROUP BY fine_id) p
      ON p.fine_id = f.fine_id
SET   f.status = IF(p.paid >= f.amount, 'PAID', 'PARTIAL');

-- Bulk INSERT ... SELECT can leave gaps in AUTO_INCREMENT counters.
-- Reset them so the next new row gets MAX(id) + 1 (e.g. issue 51).
ALTER TABLE issues   AUTO_INCREMENT = 1;
ALTER TABLE fines    AUTO_INCREMENT = 1;
ALTER TABLE payments AUTO_INCREMENT = 1;

INSERT INTO audit_log (table_name, action, record_id, details)
VALUES ('*', 'SEED', NULL, 'Sample data loaded');
