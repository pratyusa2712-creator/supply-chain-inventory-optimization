-- =============================================================
-- 06_create_dimensions.sql
-- Dimension tables for the star schema (used by SQL and Power BI):
--
--     dim_product ---- fact_order_items ---- dim_date
--
-- Warehouse and supplier dimensions are added in
-- 08_load_synthetic_data.sql.
--
-- Run 05_create_clean_table.sql first. To re-run this script,
-- re-run 05 first (it rebuilds the fact table without the keys
-- this script adds).
-- =============================================================
USE supply_chain_optimization;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS dim_product;
DROP TABLE IF EXISTS dim_date;
-- removed from the model (not needed for the brief)
DROP TABLE IF EXISTS dim_customer;
DROP TABLE IF EXISTS dim_geography;
SET FOREIGN_KEY_CHECKS = 1;

-- -------------------------------------------------------------
-- 1. dim_product: one row per product
-- -------------------------------------------------------------
-- Check first: does any product appear under more than one
-- name / category / department / price? (expected: 0 rows)
SELECT product_card_id,
       COUNT(DISTINCT product_name)  AS names,
       COUNT(DISTINCT category_id)   AS categories,
       COUNT(DISTINCT department_id) AS departments,
       COUNT(DISTINCT unit_price)    AS prices
FROM fact_order_items
GROUP BY product_card_id
HAVING names > 1 OR categories > 1 OR departments > 1 OR prices > 1;

CREATE TABLE dim_product (
    product_card_id      INT           NOT NULL PRIMARY KEY,
    product_name         VARCHAR(255)  NOT NULL,
    category_id          INT           NOT NULL,
    category_name        VARCHAR(100)  NOT NULL,
    department_id        INT           NOT NULL,
    department_name      VARCHAR(100)  NOT NULL,
    selling_price        DECIMAL(10,2) NOT NULL,
    estimated_unit_cost  DECIMAL(10,2),             -- ESTIMATE, see note below
    first_sold           DATETIME      NOT NULL,
    last_sold            DATETIME      NOT NULL
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

-- DataCo has no cost column. Unit cost is ESTIMATED from real
-- figures over valid orders: (net sales - profit) / units sold.
-- The same formula is used in notebook 03 for the synthetic POs.
INSERT INTO dim_product
SELECT f.product_card_id,
       MAX(f.product_name),
       MAX(f.category_id),
       MAX(f.category_name),
       MAX(f.department_id),
       MAX(f.department_name),
       MAX(f.unit_price),
       c.estimated_unit_cost,
       MIN(f.order_date),
       MAX(f.order_date)
FROM fact_order_items f
LEFT JOIN (
    SELECT product_card_id,
           ROUND(SUM(net_sales - profit) / SUM(quantity), 2) AS estimated_unit_cost
    FROM fact_order_items
    WHERE order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD')
    GROUP BY product_card_id
) c ON c.product_card_id = f.product_card_id
GROUP BY f.product_card_id, c.estimated_unit_cost;

-- Cost should sit below the selling price (expected: 0 rows)
SELECT product_card_id, product_name, selling_price, estimated_unit_cost
FROM dim_product
WHERE estimated_unit_cost IS NULL
   OR estimated_unit_cost <= 0
   OR estimated_unit_cost >= selling_price;

-- -------------------------------------------------------------
-- 2. dim_date: one row per calendar day, covering order AND
--    shipping dates
-- -------------------------------------------------------------
CREATE TABLE dim_date (
    date_key        DATE         NOT NULL PRIMARY KEY,
    year            SMALLINT     NOT NULL,
    quarter         TINYINT      NOT NULL,
    month           TINYINT      NOT NULL,
    month_name      VARCHAR(10)  NOT NULL,
    month_label     CHAR(7)      NOT NULL,   -- e.g. 2017-03
    week_of_year    TINYINT      NOT NULL,
    day_of_month    TINYINT      NOT NULL,
    day_of_week     TINYINT      NOT NULL,   -- 1 = Sunday ... 7 = Saturday
    day_name        VARCHAR(10)  NOT NULL,
    is_weekend      TINYINT      NOT NULL
) ENGINE = InnoDB;

-- The date range is ~3 years (> 1000 days), so allow deeper recursion
SET SESSION cte_max_recursion_depth = 5000;

INSERT INTO dim_date
WITH RECURSIVE calendar (d) AS (
    SELECT DATE(MIN(order_date)) FROM fact_order_items
    UNION ALL
    SELECT d + INTERVAL 1 DAY
    FROM calendar
    WHERE d < (SELECT DATE(MAX(shipping_date)) FROM fact_order_items)
)
SELECT d,
       YEAR(d),
       QUARTER(d),
       MONTH(d),
       MONTHNAME(d),
       DATE_FORMAT(d, '%Y-%m'),
       WEEK(d, 3),
       DAY(d),
       DAYOFWEEK(d),
       DAYNAME(d),
       DAYOFWEEK(d) IN (1, 7)
FROM calendar;

-- Date-only key on the fact table, so it can join to dim_date
ALTER TABLE fact_order_items
    ADD COLUMN order_date_key DATE
        GENERATED ALWAYS AS (DATE(order_date)) STORED AFTER order_date,
    ADD KEY idx_order_date_key (order_date_key);

-- -------------------------------------------------------------
-- 3. Foreign keys: every fact row must point to a real product
--    and a real calendar day
-- -------------------------------------------------------------
ALTER TABLE fact_order_items
    ADD CONSTRAINT fk_fact_product FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id),
    ADD CONSTRAINT fk_fact_date    FOREIGN KEY (order_date_key)  REFERENCES dim_date (date_key);

-- -------------------------------------------------------------
-- 4. Summary
-- -------------------------------------------------------------
SELECT 'fact_order_items' AS table_name, COUNT(*) AS row_count FROM fact_order_items
UNION ALL SELECT 'dim_product', COUNT(*) FROM dim_product
UNION ALL SELECT 'dim_date',    COUNT(*) FROM dim_date;
