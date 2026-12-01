-- =====================================================================
--  LIBRARY BOOK CIRCULATION & FINE SYSTEM
--  File 01 : SCHEMA (DDL)
--  Target  : MySQL 8.0.16+  (CHECK constraints are enforced from 8.0.16)
-- =====================================================================
--  Normal form: 3NF. Each fact is stored once:
--    * book details      -> books        (one row per title / ISBN)
--    * physical items    -> book_copies  (many copies per title)
--    * loan rules        -> membership_types (limits, loan days, fine rate)
--    * a loan            -> issues
--    * a penalty         -> fines        (max one fine per loan)
--    * money received    -> payments     (many partial payments per fine)
--  Note: fines.member_id is a deliberate, documented denormalisation
--  (it can be derived through issues) kept for fast "fines per member"
--  lookups and for the borrowing-eligibility check.
-- =====================================================================

DROP DATABASE IF EXISTS library_db;
CREATE DATABASE library_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_0900_ai_ci;
USE library_db;

-- MySQL Workbench enables "safe updates" by default, which rejects some
-- multi-row UPDATEs used in this project. Disable it for this session.
SET SQL_SAFE_UPDATES = 0;

-- ---------------------------------------------------------------------
-- 1. Lookup / master tables
-- ---------------------------------------------------------------------
CREATE TABLE categories (
  category_id  INT          AUTO_INCREMENT PRIMARY KEY,
  name         VARCHAR(60)  NOT NULL,
  CONSTRAINT uq_categories_name UNIQUE (name)
);

CREATE TABLE authors (
  author_id    INT          AUTO_INCREMENT PRIMARY KEY,
  name         VARCHAR(100) NOT NULL,
  country      VARCHAR(60)  NOT NULL DEFAULT 'India'
);

CREATE TABLE publishers (
  publisher_id INT          AUTO_INCREMENT PRIMARY KEY,
  name         VARCHAR(100) NOT NULL,
  city         VARCHAR(60)  NOT NULL,
  CONSTRAINT uq_publishers_name UNIQUE (name)
);

-- ---------------------------------------------------------------------
-- 2. Inventory: titles and their physical copies
-- ---------------------------------------------------------------------
CREATE TABLE books (
  book_id      INT           AUTO_INCREMENT PRIMARY KEY,
  isbn         CHAR(13)      NOT NULL,
  title        VARCHAR(200)  NOT NULL,
  author_id    INT           NOT NULL,
  publisher_id INT           NOT NULL,
  category_id  INT           NOT NULL,
  publish_year SMALLINT      NOT NULL,
  price        DECIMAL(8,2)  NOT NULL,
  CONSTRAINT uq_books_isbn     UNIQUE (isbn),
  CONSTRAINT chk_books_isbn    CHECK (CHAR_LENGTH(isbn) = 13),
  CONSTRAINT chk_books_year    CHECK (publish_year BETWEEN 1450 AND 2100),
  CONSTRAINT chk_books_price   CHECK (price > 0),
  CONSTRAINT fk_books_author    FOREIGN KEY (author_id)    REFERENCES authors(author_id),
  CONSTRAINT fk_books_publisher FOREIGN KEY (publisher_id) REFERENCES publishers(publisher_id),
  CONSTRAINT fk_books_category  FOREIGN KEY (category_id)  REFERENCES categories(category_id),
  INDEX idx_books_author    (author_id),
  INDEX idx_books_publisher (publisher_id),
  INDEX idx_books_category  (category_id)
);

CREATE TABLE book_copies (
  copy_id        INT          AUTO_INCREMENT PRIMARY KEY,
  book_id        INT          NOT NULL,
  shelf_location VARCHAR(20)  NOT NULL,
  status         ENUM('AVAILABLE','ISSUED','LOST','DAMAGED') NOT NULL DEFAULT 'AVAILABLE',
  CONSTRAINT fk_copies_book FOREIGN KEY (book_id) REFERENCES books(book_id),
  INDEX idx_copies_book   (book_id),
  INDEX idx_copies_status (status)
);

-- ---------------------------------------------------------------------
-- 3. Members and the rules attached to their membership type
-- ---------------------------------------------------------------------
CREATE TABLE membership_types (
  type_id      INT           AUTO_INCREMENT PRIMARY KEY,
  type_name    VARCHAR(20)   NOT NULL,
  max_books    TINYINT       NOT NULL,          -- books allowed at a time
  loan_days    TINYINT       NOT NULL,          -- loan period
  fine_per_day DECIMAL(6,2)  NOT NULL,          -- Rs per late day
  max_fine     DECIMAL(8,2)  NOT NULL,          -- cap per loan
  CONSTRAINT uq_types_name      UNIQUE (type_name),
  CONSTRAINT chk_types_books    CHECK (max_books > 0),
  CONSTRAINT chk_types_days     CHECK (loan_days > 0),
  CONSTRAINT chk_types_rate     CHECK (fine_per_day >= 0),
  CONSTRAINT chk_types_cap      CHECK (max_fine >= 0)
);

CREATE TABLE members (
  member_id    INT           AUTO_INCREMENT PRIMARY KEY,
  name         VARCHAR(100)  NOT NULL,
  email        VARCHAR(120)  NOT NULL,
  phone        VARCHAR(15)   NOT NULL,
  type_id      INT           NOT NULL,
  join_date    DATE          NOT NULL,
  expiry_date  DATE          NOT NULL,
  status       ENUM('ACTIVE','SUSPENDED','EXPIRED') NOT NULL DEFAULT 'ACTIVE',
  CONSTRAINT uq_members_email   UNIQUE (email),
  CONSTRAINT chk_members_dates  CHECK (expiry_date > join_date),
  CONSTRAINT chk_members_email  CHECK (email LIKE '%_@_%._%'),
  CONSTRAINT fk_members_type FOREIGN KEY (type_id) REFERENCES membership_types(type_id),
  INDEX idx_members_type   (type_id),
  INDEX idx_members_expiry (expiry_date)
);

-- ---------------------------------------------------------------------
-- 4. Circulation: loans, fines, payments
-- ---------------------------------------------------------------------
CREATE TABLE issues (
  issue_id     INT      AUTO_INCREMENT PRIMARY KEY,
  copy_id      INT      NOT NULL,
  member_id    INT      NOT NULL,
  issue_date   DATE     NOT NULL,
  due_date     DATE     NOT NULL,
  return_date  DATE     NULL,                   -- NULL = still out
  renew_count  TINYINT  NOT NULL DEFAULT 0,
  status       ENUM('ISSUED','RETURNED','OVERDUE','LOST') NOT NULL DEFAULT 'ISSUED',
  CONSTRAINT chk_issues_due     CHECK (due_date >= issue_date),
  CONSTRAINT chk_issues_return  CHECK (return_date IS NULL OR return_date >= issue_date),
  CONSTRAINT chk_issues_renew   CHECK (renew_count BETWEEN 0 AND 2),
  CONSTRAINT fk_issues_copy   FOREIGN KEY (copy_id)   REFERENCES book_copies(copy_id),
  CONSTRAINT fk_issues_member FOREIGN KEY (member_id) REFERENCES members(member_id),
  INDEX idx_issues_copy       (copy_id),
  INDEX idx_issues_member     (member_id),
  INDEX idx_issues_due_status (due_date, status)
);

CREATE TABLE fines (
  fine_id      INT           AUTO_INCREMENT PRIMARY KEY,
  issue_id     INT           NOT NULL,
  member_id    INT           NOT NULL,
  days_late    INT           NOT NULL,
  amount       DECIMAL(8,2)  NOT NULL,
  fine_date    DATE          NOT NULL,
  status       ENUM('UNPAID','PARTIAL','PAID') NOT NULL DEFAULT 'UNPAID',
  CONSTRAINT uq_fines_issue      UNIQUE (issue_id),       -- one fine per loan
  CONSTRAINT chk_fines_days      CHECK (days_late > 0),
  CONSTRAINT chk_fines_amount    CHECK (amount >= 0),
  CONSTRAINT fk_fines_issue  FOREIGN KEY (issue_id)  REFERENCES issues(issue_id),
  CONSTRAINT fk_fines_member FOREIGN KEY (member_id) REFERENCES members(member_id),
  INDEX idx_fines_member_status (member_id, status)
);

CREATE TABLE payments (
  payment_id   INT           AUTO_INCREMENT PRIMARY KEY,
  fine_id      INT           NOT NULL,
  amount_paid  DECIMAL(8,2)  NOT NULL,
  payment_date DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  mode         ENUM('CASH','UPI','CARD') NOT NULL DEFAULT 'CASH',
  CONSTRAINT chk_payments_amount CHECK (amount_paid > 0),
  CONSTRAINT fk_payments_fine FOREIGN KEY (fine_id) REFERENCES fines(fine_id),
  INDEX idx_payments_fine (fine_id),
  INDEX idx_payments_date (payment_date)
);

-- ---------------------------------------------------------------------
-- 5. Audit trail, written by triggers and procedures
-- ---------------------------------------------------------------------
CREATE TABLE audit_log (
  log_id       BIGINT        AUTO_INCREMENT PRIMARY KEY,
  table_name   VARCHAR(30)   NOT NULL,
  action       VARCHAR(20)   NOT NULL,
  record_id    INT           NULL,
  details      VARCHAR(255)  NULL,
  logged_at    DATETIME      NOT NULL DEFAULT CURRENT_TIMESTAMP,
  INDEX idx_audit_table_action (table_name, action)
);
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
