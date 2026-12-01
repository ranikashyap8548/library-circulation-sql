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
