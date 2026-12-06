-- =============================================================
-- 08_load_synthetic_data.sql
--
--  ****************************************************************
--  *  ALL TABLES IN THIS SCRIPT (prefix syn_) ARE SYNTHETIC DATA.  *
--  *  Created by notebooks/03_synthetic_procurement_data.ipynb     *
--  *  from REAL DataCo demand. DataCo has no supplier, purchase-   *
--  *  order, warehouse or stock-on-hand data.                      *
--  ****************************************************************
--
-- Final star schema:
--
--   dim_date ----+---- fact_order_items (REAL) ---- dim_product
--                |                                    |
--                +-- syn_inventory_daily -------------+
--                |        |                           |
--                |   syn_warehouses              syn_product_supplier
--                |        |                           |
--                +-- syn_purchase_orders ---- syn_suppliers
--                         |
--                    syn_deliveries
--
-- Run the notebook first, then this script.
-- =============================================================
USE supply_chain_optimization;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS syn_inventory_daily;
DROP TABLE IF EXISTS syn_deliveries;
DROP TABLE IF EXISTS syn_purchase_orders;
DROP TABLE IF EXISTS syn_product_supplier;
DROP TABLE IF EXISTS syn_suppliers;
DROP TABLE IF EXISTS syn_warehouses;
SET FOREIGN_KEY_CHECKS = 1;

-- -------------------------------------------------------------
-- 1. Create the tables (parents first, then children)
-- -------------------------------------------------------------
CREATE TABLE syn_warehouses (
    warehouse_id    INT           NOT NULL PRIMARY KEY,
    warehouse_name  VARCHAR(50)   NOT NULL,
    location        VARCHAR(100)  NOT NULL,
    customers_served VARCHAR(100) NOT NULL   -- customer states served (by real customer location)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

CREATE TABLE syn_suppliers (
    supplier_id            INT          NOT NULL PRIMARY KEY,
    supplier_name          VARCHAR(50)  NOT NULL,
    country                VARCHAR(50)  NOT NULL,
    quoted_lead_time_days  SMALLINT     NOT NULL   -- lead time the supplier promises
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4;

CREATE TABLE syn_product_supplier (
    product_card_id  INT            NOT NULL PRIMARY KEY,
    supplier_id      INT            NOT NULL,
    unit_cost        DECIMAL(10,2)  NOT NULL,
    CONSTRAINT fk_ps_product  FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id),
    CONSTRAINT fk_ps_supplier FOREIGN KEY (supplier_id)     REFERENCES syn_suppliers (supplier_id)
) ENGINE = InnoDB;

CREATE TABLE syn_purchase_orders (
    po_id            INT            NOT NULL PRIMARY KEY,
    supplier_id      INT            NOT NULL,
    product_card_id  INT            NOT NULL,
    warehouse_id     INT            NOT NULL,
    order_date       DATE           NOT NULL,
    ordered_qty      INT            NOT NULL,
    promised_date    DATE           NOT NULL,
    unit_cost        DECIMAL(10,2)  NOT NULL,
    KEY idx_po_order_date (order_date),
    CONSTRAINT fk_po_supplier  FOREIGN KEY (supplier_id)     REFERENCES syn_suppliers (supplier_id),
    CONSTRAINT fk_po_product   FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id),
    CONSTRAINT fk_po_warehouse FOREIGN KEY (warehouse_id)    REFERENCES syn_warehouses (warehouse_id),
    CONSTRAINT fk_po_date      FOREIGN KEY (order_date)      REFERENCES dim_date (date_key)
) ENGINE = InnoDB;

CREATE TABLE syn_deliveries (
    delivery_id    INT   NOT NULL PRIMARY KEY,
    po_id          INT   NOT NULL,
    delivery_date  DATE  NOT NULL,
    received_qty   INT   NOT NULL,
    UNIQUE KEY uq_delivery_po (po_id),             -- one delivery per PO
    CONSTRAINT fk_del_po   FOREIGN KEY (po_id)         REFERENCES syn_purchase_orders (po_id),
    CONSTRAINT fk_del_date FOREIGN KEY (delivery_date) REFERENCES dim_date (date_key)
) ENGINE = InnoDB;

CREATE TABLE syn_inventory_daily (
    snapshot_date    DATE  NOT NULL,
    product_card_id  INT   NOT NULL,
    warehouse_id     INT   NOT NULL,
    opening_stock    INT   NOT NULL,
    received_units   INT   NOT NULL,
    demand_units     INT   NOT NULL,   -- REAL demand routed to this warehouse
    fulfilled_units  INT   NOT NULL,
    lost_units       INT   NOT NULL,   -- demand not met because stock ran out
    closing_stock    INT   NOT NULL,
    on_order_units   INT   NOT NULL,
    PRIMARY KEY (snapshot_date, product_card_id, warehouse_id),
    KEY idx_inv_product (product_card_id, warehouse_id),
    CONSTRAINT fk_inv_date      FOREIGN KEY (snapshot_date)   REFERENCES dim_date (date_key),
    CONSTRAINT fk_inv_product   FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id),
    CONSTRAINT fk_inv_warehouse FOREIGN KEY (warehouse_id)    REFERENCES syn_warehouses (warehouse_id)
) ENGINE = InnoDB;

-- -------------------------------------------------------------
-- 2. Load the CSV files
-- -------------------------------------------------------------
LOAD DATA LOCAL INFILE 'C:/Supply_Chain_Inventory_Optimization/data/synthetic/syn_warehouses.csv'
INTO TABLE syn_warehouses
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES;

-- Only the supplier's promised lead time is loaded. The other CSV
-- columns are the simulation's settings: supplier performance is
-- MEASURED from the purchase orders in 09, not read from settings.
LOAD DATA LOCAL INFILE 'C:/Supply_Chain_Inventory_Optimization/data/synthetic/syn_suppliers.csv'
INTO TABLE syn_suppliers
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ',' OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES
(supplier_id, supplier_name, country, quoted_lead_time_days, @skip1, @skip2, @skip3);

LOAD DATA LOCAL INFILE 'C:/Supply_Chain_Inventory_Optimization/data/synthetic/syn_product_supplier.csv'
INTO TABLE syn_product_supplier
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Supply_Chain_Inventory_Optimization/data/synthetic/syn_purchase_orders.csv'
INTO TABLE syn_purchase_orders
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Supply_Chain_Inventory_Optimization/data/synthetic/syn_deliveries.csv'
INTO TABLE syn_deliveries
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES;

LOAD DATA LOCAL INFILE 'C:/Supply_Chain_Inventory_Optimization/data/synthetic/syn_inventory_daily.csv'
INTO TABLE syn_inventory_daily
FIELDS TERMINATED BY ','
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES;

-- -------------------------------------------------------------
-- 3. Validate and reconcile
-- -------------------------------------------------------------
-- 3a. Row counts (expected: 3 / 6 / 100 / 4269 / 4245 / 178677)
SELECT 'syn_warehouses' AS table_name, COUNT(*) AS row_count FROM syn_warehouses
UNION ALL SELECT 'syn_suppliers',        COUNT(*) FROM syn_suppliers
UNION ALL SELECT 'syn_product_supplier', COUNT(*) FROM syn_product_supplier
UNION ALL SELECT 'syn_purchase_orders',  COUNT(*) FROM syn_purchase_orders
UNION ALL SELECT 'syn_deliveries',       COUNT(*) FROM syn_deliveries
UNION ALL SELECT 'syn_inventory_daily',  COUNT(*) FROM syn_inventory_daily;

-- 3b. Synthetic demand must equal REAL demand in the analysis
--     window, in total and for every product (expected: equal, 0)
SELECT
    (SELECT SUM(quantity)     FROM vw_demand_window)    AS real_units,
    (SELECT SUM(demand_units) FROM syn_inventory_daily) AS synthetic_demand_units;

SELECT COUNT(*) AS products_not_matching
FROM (
    SELECT product_card_id, SUM(quantity) AS units
    FROM vw_demand_window
    GROUP BY product_card_id
) r
LEFT JOIN (
    SELECT product_card_id, SUM(demand_units) AS units
    FROM syn_inventory_daily
    GROUP BY product_card_id
) s ON s.product_card_id = r.product_card_id
WHERE s.units IS NULL OR s.units <> r.units;

-- 3c. Unit cost must match dim_product's estimate (expected: 0)
SELECT COUNT(*) AS cost_mismatches
FROM syn_product_supplier ps
JOIN dim_product p ON p.product_card_id = ps.product_card_id
WHERE ABS(ps.unit_cost - p.estimated_unit_cost) > 0.01;

-- 3d. Stock arithmetic holds on every row (expected: all 0)
SELECT
    SUM(opening_stock + received_units - fulfilled_units <> closing_stock) AS balance_errors,
    SUM(fulfilled_units + lost_units <> demand_units)                     AS demand_errors,
    SUM(closing_stock < 0)                                                AS negative_stock
FROM syn_inventory_daily;

-- 3e. Purchase orders and deliveries make sense (expected: 0, 0, 0)
SELECT
    SUM(d.received_qty > po.ordered_qty)       AS over_deliveries,
    SUM(d.delivery_date < po.order_date)       AS delivered_before_ordered,
    SUM(po.promised_date < po.order_date)      AS promised_before_ordered
FROM syn_purchase_orders po
JOIN syn_deliveries d ON d.po_id = po.po_id;

-- 3f. Purchase orders still open at the end of the window
SELECT COUNT(*) AS open_purchase_orders
FROM syn_purchase_orders po
LEFT JOIN syn_deliveries d ON d.po_id = po.po_id
WHERE d.po_id IS NULL;
