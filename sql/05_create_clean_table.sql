-- =============================================================
-- 05_create_clean_table.sql
-- Build the typed, analysis-ready fact table from staging.
--   * TEXT  -> INT / DECIMAL / DATETIME / VARCHAR
--   * ''    -> NULL
--   * redundant duplicate columns removed
-- Run time on the full dataset: well under a minute.
-- =============================================================
USE supply_chain_optimization;

-- -------------------------------------------------------------
-- STEP 1. Confirm the suspected duplicate columns really are
--         copies of each other (every result should be 0).
--         If any number is not 0, keep both columns.
-- -------------------------------------------------------------
SELECT
    SUM(ABS(CAST(benefit_per_order  AS DECIMAL(12,4)) - CAST(order_profit_per_order   AS DECIMAL(12,4))) > 0.01) AS benefit_vs_order_profit,
    SUM(ABS(CAST(sales_per_customer AS DECIMAL(12,4)) - CAST(order_item_total         AS DECIMAL(12,4))) > 0.01) AS sales_per_cust_vs_item_total,
    SUM(ABS(CAST(product_price      AS DECIMAL(12,4)) - CAST(order_item_product_price AS DECIMAL(12,4))) > 0.01) AS product_price_vs_item_price,
    SUM(customer_id     <> order_customer_id)       AS customer_vs_order_customer,
    SUM(product_card_id <> order_item_cardprod_id)  AS product_vs_cardprod,
    SUM(category_id     <> product_category_id)     AS category_vs_product_category
FROM stg_dataco_orders;

-- Columns with only one value carry no information
SELECT
    COUNT(DISTINCT product_status)                    AS product_status_values,
    SUM(NULLIF(TRIM(order_zipcode), '') IS NULL)      AS empty_order_zipcodes
FROM stg_dataco_orders;

-- -------------------------------------------------------------
-- STEP 2. Create the clean fact table (one row = one order line)
-- -------------------------------------------------------------
DROP TABLE IF EXISTS fact_order_items;

CREATE TABLE fact_order_items (
    -- keys
    order_item_id               INT            NOT NULL,
    order_id                    INT            NOT NULL,
    customer_id                 INT            NOT NULL,
    product_card_id             INT            NOT NULL,
    category_id                 INT            NOT NULL,
    department_id               INT            NOT NULL,

    -- dates
    order_date                  DATETIME       NOT NULL,
    shipping_date               DATETIME       NOT NULL,

    -- order & payment
    payment_type                VARCHAR(20)    NOT NULL,   -- was "type"
    order_status                VARCHAR(30)    NOT NULL,

    -- shipping / delivery
    shipping_mode               VARCHAR(30)    NOT NULL,
    days_for_shipping_real      TINYINT        NOT NULL,
    days_for_shipment_scheduled TINYINT        NOT NULL,
    shipping_delay_days         TINYINT        NOT NULL,   -- real - scheduled
    delivery_status             VARCHAR(30)    NOT NULL,
    late_delivery_risk          TINYINT        NOT NULL,

    -- customer (where the store / customer is)
    customer_segment            VARCHAR(30)    NOT NULL,
    customer_city               VARCHAR(100),
    customer_state              VARCHAR(100),
    customer_country            VARCHAR(100),
    customer_zipcode            VARCHAR(10),
    store_latitude              DECIMAL(10,6),
    store_longitude             DECIMAL(10,6),

    -- destination of the order
    market                      VARCHAR(30)    NOT NULL,
    order_region                VARCHAR(50)    NOT NULL,
    order_country               VARCHAR(100)   NOT NULL,
    order_state                 VARCHAR(100),
    order_city                  VARCHAR(100),

    -- product
    product_name                VARCHAR(255)   NOT NULL,
    category_name               VARCHAR(100)   NOT NULL,
    department_name             VARCHAR(100)   NOT NULL,

    -- money & quantity
    quantity                    SMALLINT       NOT NULL,
    unit_price                  DECIMAL(10,2)  NOT NULL,
    gross_sales                 DECIMAL(10,2)  NOT NULL,   -- price * qty, before discount
    discount_amount             DECIMAL(10,2)  NOT NULL,
    discount_rate               DECIMAL(5,4)   NOT NULL,
    net_sales                   DECIMAL(10,2)  NOT NULL,   -- after discount (= order_item_total)
    profit                      DECIMAL(10,2)  NOT NULL,
    profit_ratio                DECIMAL(7,4)   NOT NULL,

    PRIMARY KEY (order_item_id),
    KEY idx_order      (order_id),
    KEY idx_customer   (customer_id),
    KEY idx_product    (product_card_id),
    KEY idx_order_date (order_date),
    KEY idx_status     (order_status)
) ENGINE = InnoDB
  DEFAULT CHARSET = utf8mb4
  COLLATE = utf8mb4_0900_ai_ci;

-- -------------------------------------------------------------
-- STEP 3. Load it from staging with explicit conversions
-- -------------------------------------------------------------
INSERT INTO fact_order_items
SELECT
    CAST(order_item_id   AS UNSIGNED),
    CAST(order_id        AS UNSIGNED),
    CAST(customer_id     AS UNSIGNED),
    CAST(product_card_id AS UNSIGNED),
    CAST(category_id     AS UNSIGNED),
    CAST(department_id   AS UNSIGNED),

    STR_TO_DATE(order_date_dateorders,    '%Y-%m-%d %H:%i:%s'),
    STR_TO_DATE(shipping_date_dateorders, '%Y-%m-%d %H:%i:%s'),

    TRIM(type),
    TRIM(order_status),

    -- last column of the CSV: strip a stray carriage return just in case
    TRIM(TRAILING '\r' FROM TRIM(shipping_mode)),
    CAST(days_for_shipping_real      AS SIGNED),
    CAST(days_for_shipment_scheduled AS SIGNED),
    CAST(days_for_shipping_real AS SIGNED) - CAST(days_for_shipment_scheduled AS SIGNED),
    TRIM(delivery_status),
    CAST(late_delivery_risk AS UNSIGNED),

    TRIM(customer_segment),
    NULLIF(TRIM(customer_city), ''),
    NULLIF(TRIM(customer_state), ''),
    NULLIF(TRIM(customer_country), ''),
    NULLIF(TRIM(customer_zipcode), ''),
    CAST(NULLIF(TRIM(latitude),  '') AS DECIMAL(10,6)),
    CAST(NULLIF(TRIM(longitude), '') AS DECIMAL(10,6)),

    TRIM(market),
    TRIM(order_region),
    TRIM(order_country),
    NULLIF(TRIM(order_state), ''),
    NULLIF(TRIM(order_city), ''),

    TRIM(product_name),
    TRIM(category_name),
    TRIM(department_name),

    CAST(order_item_quantity      AS UNSIGNED),
    CAST(order_item_product_price AS DECIMAL(10,2)),
    CAST(sales                    AS DECIMAL(10,2)),
    CAST(order_item_discount      AS DECIMAL(10,2)),
    CAST(order_item_discount_rate AS DECIMAL(5,4)),
    CAST(order_item_total         AS DECIMAL(10,2)),
    CAST(order_profit_per_order   AS DECIMAL(10,2)),
    CAST(order_item_profit_ratio  AS DECIMAL(7,4))
FROM stg_dataco_orders;

-- -------------------------------------------------------------
-- STEP 4. Reconcile clean table vs staging
-- -------------------------------------------------------------
-- Row counts must match (expected 180519 for both)
SELECT
    (SELECT COUNT(*) FROM stg_dataco_orders) AS staging_rows,
    (SELECT COUNT(*) FROM fact_order_items)  AS clean_rows;

-- Totals must match (tiny differences = rounding to 2 decimals)
SELECT
    'staging' AS source,
    ROUND(SUM(CAST(order_item_total       AS DECIMAL(14,4))), 2) AS net_sales,
    ROUND(SUM(CAST(order_profit_per_order AS DECIMAL(14,4))), 2) AS profit,
    SUM(CAST(order_item_quantity AS UNSIGNED))                   AS units
FROM stg_dataco_orders
UNION ALL
SELECT 'clean', SUM(net_sales), SUM(profit), SUM(quantity)
FROM fact_order_items;

-- No NULL dates, no shipments before the order
SELECT
    SUM(order_date IS NULL)              AS null_order_dates,
    SUM(shipping_date IS NULL)           AS null_shipping_dates,
    SUM(shipping_date < order_date)      AS shipped_before_ordered,
    MIN(order_date)                      AS first_order,
    MAX(order_date)                      AS last_order
FROM fact_order_items;

-- Quick look at the result
SELECT * FROM fact_order_items LIMIT 10;
