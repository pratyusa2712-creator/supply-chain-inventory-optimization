-- =============================================================
-- 10_inventory_optimization.sql
-- Inventory optimisation (brief, Phase 4):
--   ABC + XYZ classification       -> REAL demand
--   Safety stock, reorder point,
--   EOQ, replenishment priority,
--   current vs proposed comparison -> SYNTHETIC stock & supplier
--                                     data (results are SIMULATED
--                                     / ESTIMATES, not measured)
--
-- Outputs (tables for Excel and Power BI):
--   inv_monthly_demand   product x month demand (zero-filled)
--   inv_abc_xyz          ABC/XYZ class per product
--   inv_policy           safety stock, reorder point, EOQ and
--                        replenishment priority per product x warehouse
--
-- Run 09_supplier_inventory_kpis.sql first (it creates vw_po_performance).
-- =============================================================
USE supply_chain_optimization;

-- -------------------------------------------------------------
-- Assumptions: change these and re-run to test scenarios
-- -------------------------------------------------------------
SET @service_level_z    = 1.65;    -- 95% cycle service level (1.28 = 90%, 2.33 = 99%)
SET @unit_normal_loss   = 0.0206;  -- standard normal loss G(z) for z = 1.65
                                   -- (z 1.28 -> 0.0475, z 2.33 -> 0.0027)
SET @order_cost         = 50.00;   -- cost to place one purchase order ($)
SET @holding_cost_rate  = 0.20;    -- yearly holding cost = 20% of unit cost
SET @recent_days        = 180;     -- demand period used to set the policy
SET @min_history_months = 6;       -- less sales history = not reliable yet

-- =============================================================
-- PART 1. ABC / XYZ CLASSIFICATION (REAL demand, analysis window)
-- =============================================================

-- Table from an earlier version of this project (no longer used)
DROP TABLE IF EXISTS inv_product_metrics;

-- 1a. Monthly demand per product, zero months included (leaving
--     them out would understate demand variability). Each product
--     counts only between its first and last month of sales.
DROP TABLE IF EXISTS inv_monthly_demand;

CREATE TABLE inv_monthly_demand (
    product_card_id  INT            NOT NULL,
    demand_month     DATE           NOT NULL,   -- first day of month
    units            INT            NOT NULL,
    revenue          DECIMAL(14,2)  NOT NULL,
    PRIMARY KEY (product_card_id, demand_month),
    CONSTRAINT fk_imd_product FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id)
) ENGINE = InnoDB;

INSERT INTO inv_monthly_demand
WITH RECURSIVE
months (m) AS (
    SELECT CAST(DATE_FORMAT(MIN(order_date), '%Y-%m-01') AS DATE) FROM vw_demand_window
    UNION ALL
    SELECT m + INTERVAL 1 MONTH
    FROM months
    WHERE m < (SELECT CAST(DATE_FORMAT(MAX(order_date), '%Y-%m-01') AS DATE) FROM vw_demand_window)
),
sales AS (
    SELECT product_card_id,
           CAST(DATE_FORMAT(order_date, '%Y-%m-01') AS DATE) AS m,
           SUM(quantity)  AS units,
           SUM(net_sales) AS revenue
    FROM vw_demand_window
    GROUP BY product_card_id, m
),
active AS (
    SELECT product_card_id, MIN(m) AS first_m, MAX(m) AS last_m
    FROM sales
    GROUP BY product_card_id
)
SELECT a.product_card_id,
       mo.m,
       COALESCE(s.units, 0),
       COALESCE(s.revenue, 0)
FROM active a
INNER JOIN months mo ON mo.m BETWEEN a.first_m AND a.last_m
LEFT  JOIN sales s   ON s.product_card_id = a.product_card_id
                    AND s.m = mo.m;

-- 1b. ABC by ANNUAL CONSUMPTION VALUE
--       = average monthly units x 12 x estimated unit cost
--     A = top 80% of value, B = next 15%, C = last 5%
--     Products with < @min_history_months of sales are annualised
--     from a short period: check reliable_history before using
--     their class.
--     XYZ by coefficient of variation (CV) of monthly demand
--       X: CV < 0.5 (steady), Y: 0.5-1.0 (variable), Z: >= 1.0 (erratic)
DROP TABLE IF EXISTS inv_abc_xyz;

CREATE TABLE inv_abc_xyz (
    product_card_id            INT            NOT NULL PRIMARY KEY,
    months_active              INT            NOT NULL,
    total_units                INT            NOT NULL,
    avg_monthly_demand         DECIMAL(12,2)  NOT NULL,
    std_monthly_demand         DECIMAL(12,2)  NOT NULL,
    demand_cv                  DECIMAL(8,3),
    annual_consumption_value   DECIMAL(14,2)  NOT NULL,
    value_share_pct            DECIMAL(7,3)   NOT NULL,
    cumulative_share_pct       DECIMAL(7,3)   NOT NULL,
    abc_class                  CHAR(1)        NOT NULL,
    xyz_class                  CHAR(1)        NOT NULL,
    abc_xyz                    CHAR(2)        NOT NULL,
    reliable_history           TINYINT        NOT NULL,   -- 1 = at least @min_history_months
    CONSTRAINT fk_abc_product FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id)
) ENGINE = InnoDB;

INSERT INTO inv_abc_xyz
WITH demand AS (
    SELECT m.product_card_id,
           COUNT(*)                          AS months_active,
           SUM(m.units)                      AS total_units,
           AVG(m.units)                      AS avg_m,
           COALESCE(STDDEV_SAMP(m.units), 0) AS std_m,
           AVG(m.units) * 12 * p.estimated_unit_cost AS acv
    FROM inv_monthly_demand m
    INNER JOIN dim_product p ON p.product_card_id = m.product_card_id
    GROUP BY m.product_card_id, p.estimated_unit_cost
),
ranked AS (
    SELECT d.*,
           100 * acv / SUM(acv) OVER ()                                    AS share_pct,
           100 * SUM(acv) OVER (ORDER BY acv DESC, product_card_id
                                ROWS UNBOUNDED PRECEDING) / SUM(acv) OVER () AS cum_pct
    FROM demand d
)
SELECT
    product_card_id,
    months_active,
    total_units,
    ROUND(avg_m, 2),
    ROUND(std_m, 2),
    ROUND(std_m / NULLIF(avg_m, 0), 3),
    ROUND(acv, 2),
    ROUND(share_pct, 3),
    ROUND(cum_pct, 3),
    -- based on the share BEFORE this product, so the product that
    -- crosses the 80% line still counts as A
    CASE WHEN cum_pct - share_pct < 80 THEN 'A'
         WHEN cum_pct - share_pct < 95 THEN 'B'
         ELSE 'C' END,
    CASE WHEN avg_m = 0 OR std_m / avg_m >= 1.0 THEN 'Z'
         WHEN std_m / avg_m >= 0.5 THEN 'Y'
         ELSE 'X' END,
    CONCAT(CASE WHEN cum_pct - share_pct < 80 THEN 'A'
                WHEN cum_pct - share_pct < 95 THEN 'B'
                ELSE 'C' END,
           CASE WHEN avg_m = 0 OR std_m / avg_m >= 1.0 THEN 'Z'
                WHEN std_m / avg_m >= 0.5 THEN 'Y'
                ELSE 'X' END),
    months_active >= @min_history_months
FROM ranked;

-- =============================================================
-- PART 2. REPLENISHMENT POLICY PER PRODUCT x WAREHOUSE
--         (SYNTHETIC stock and supplier data)
--
--   d     = average daily demand over the last @recent_days days
--   sd_d  = standard deviation of daily demand
--   LT    = supplier's average ACTUAL lead time (from delivered POs)
--   sd_LT = standard deviation of that lead time
--
--   Safety stock  SS  = z * sqrt( LT * sd_d^2 + d^2 * sd_LT^2 )
--   Reorder point ROP = d * LT + SS
--   EOQ               = sqrt( 2 * annual demand * order cost
--                             / (holding rate * unit cost) )
-- =============================================================
DROP TABLE IF EXISTS inv_policy;

CREATE TABLE inv_policy (
    product_card_id            INT            NOT NULL,
    warehouse_id               INT            NOT NULL,
    supplier_id                INT            NOT NULL,
    as_of_date                 DATE           NOT NULL,
    unit_cost                  DECIMAL(10,2)  NOT NULL,
    -- inputs
    avg_daily_demand           DECIMAL(12,3)  NOT NULL,
    std_daily_demand           DECIMAL(12,3)  NOT NULL,
    avg_lead_time_days         DECIMAL(6,2)   NOT NULL,
    std_lead_time_days         DECIMAL(6,2)   NOT NULL,
    -- proposed policy (units)
    safety_stock               INT            NOT NULL,
    reorder_point              INT            NOT NULL,
    eoq                        INT            NOT NULL,
    -- position on the as-of date
    stock_on_hand              INT            NOT NULL,
    on_order                   INT            NOT NULL,
    inventory_position         INT            NOT NULL,   -- on hand + on order
    days_of_cover              DECIMAL(10,1),
    replenishment_priority     VARCHAR(60)    NOT NULL,
    suggested_order_qty        INT            NOT NULL,
    -- current (simulated) vs proposed (estimated), per year
    current_avg_inventory      DECIMAL(12,1)  NOT NULL,   -- units, simulated
    proposed_avg_inventory     DECIMAL(12,1)  NOT NULL,   -- units, estimate = SS + EOQ/2
    current_fill_rate_pct      DECIMAL(6,2),
    proposed_fill_rate_pct     DECIMAL(6,2),              -- estimate
    current_annual_cost        DECIMAL(14,2)  NOT NULL,   -- holding + ordering
    proposed_annual_cost       DECIMAL(14,2)  NOT NULL,   -- holding + ordering, estimate
    PRIMARY KEY (product_card_id, warehouse_id),
    CONSTRAINT fk_pol_product   FOREIGN KEY (product_card_id) REFERENCES dim_product (product_card_id),
    CONSTRAINT fk_pol_warehouse FOREIGN KEY (warehouse_id)    REFERENCES syn_warehouses (warehouse_id),
    CONSTRAINT fk_pol_supplier  FOREIGN KEY (supplier_id)     REFERENCES syn_suppliers (supplier_id)
) ENGINE = InnoDB;

SET @as_of = (SELECT MAX(snapshot_date) FROM syn_inventory_daily);

INSERT INTO inv_policy
WITH
recent AS (                       -- last @recent_days days of each product x warehouse
    SELECT product_card_id,
           warehouse_id,
           AVG(demand_units)                     AS d,
           COALESCE(STDDEV_SAMP(demand_units), 0) AS sd_d,
           AVG(closing_stock)                    AS current_avg_inv,
           100 * SUM(fulfilled_units) / NULLIF(SUM(demand_units), 0) AS current_fill,
           COUNT(*)                              AS days_observed
    FROM syn_inventory_daily
    WHERE snapshot_date > @as_of - INTERVAL @recent_days DAY
    GROUP BY product_card_id, warehouse_id
),
recent_pos AS (                   -- purchase orders placed in the same period
    SELECT product_card_id, warehouse_id, COUNT(*) AS pos
    FROM syn_purchase_orders
    WHERE order_date > @as_of - INTERVAL @recent_days DAY
    GROUP BY product_card_id, warehouse_id
),
lead_time AS (                    -- measured from delivered POs
    SELECT supplier_id,
           AVG(actual_lead_time_days)         AS lt,
           STDDEV_SAMP(actual_lead_time_days) AS sd_lt
    FROM vw_po_performance
    WHERE po_status = 'Delivered'
    GROUP BY supplier_id
),
today AS (
    SELECT product_card_id, warehouse_id, closing_stock, on_order_units
    FROM syn_inventory_daily
    WHERE snapshot_date = @as_of
),
calc AS (
    SELECT
        t.product_card_id,
        t.warehouse_id,
        ps.supplier_id,
        p.estimated_unit_cost                         AS cost,
        r.d, r.sd_d,
        lt.lt, lt.sd_lt,
        t.closing_stock,
        t.on_order_units,
        r.current_avg_inv,
        r.current_fill,
        r.days_observed,
        COALESCE(rp.pos, 0)                           AS recent_pos,
        SQRT(lt.lt * POW(r.sd_d, 2) + POW(r.d, 2) * POW(lt.sd_lt, 2)) AS sd_lead_time_demand,
        r.d * 365                                     AS annual_demand
    FROM today t
    INNER JOIN recent r                ON r.product_card_id = t.product_card_id
                                      AND r.warehouse_id    = t.warehouse_id
    INNER JOIN syn_product_supplier ps ON ps.product_card_id = t.product_card_id
    INNER JOIN dim_product p           ON p.product_card_id  = t.product_card_id
    INNER JOIN lead_time lt            ON lt.supplier_id     = ps.supplier_id
    LEFT  JOIN recent_pos rp           ON rp.product_card_id = t.product_card_id
                                      AND rp.warehouse_id    = t.warehouse_id
),
policy AS (
    SELECT c.*,
           CEILING(@service_level_z * sd_lead_time_demand)                     AS ss,
           CEILING(d * lt + @service_level_z * sd_lead_time_demand)            AS rop,
           CASE WHEN d = 0 THEN 0
                ELSE GREATEST(1, CEILING(SQRT(2 * annual_demand * @order_cost
                                              / (@holding_cost_rate * cost)))) END AS eoq
    FROM calc c
)
SELECT
    product_card_id,
    warehouse_id,
    supplier_id,
    @as_of,
    cost,
    ROUND(d, 3),
    ROUND(sd_d, 3),
    ROUND(lt, 2),
    ROUND(sd_lt, 2),
    ss,
    rop,
    eoq,
    closing_stock,
    on_order_units,
    closing_stock + on_order_units,
    ROUND(closing_stock / NULLIF(d, 0), 1),
    CASE
        WHEN d = 0 AND closing_stock > 0          THEN '5 - No recent demand: review / clear stock'
        WHEN d = 0                                THEN '6 - No recent demand, no stock'
        WHEN closing_stock + on_order_units <= ss  THEN '1 - Urgent: below safety stock'
        WHEN closing_stock + on_order_units <= rop THEN '2 - Reorder now: below reorder point'
        WHEN closing_stock > rop + eoq            THEN '4 - Above target maximum (ROP + EOQ)'
        ELSE                                           '3 - OK'
    END,
    -- order up to (ROP + EOQ) when at or below the reorder point
    CASE WHEN d > 0 AND closing_stock + on_order_units <= rop
         THEN rop + eoq - (closing_stock + on_order_units)
         ELSE 0 END,
    -- current vs proposed
    ROUND(current_avg_inv, 1),
    ROUND(ss + eoq / 2, 1),
    ROUND(current_fill, 2),
    CASE WHEN d = 0 THEN NULL
         ELSE ROUND(100 * (1 - (annual_demand / eoq) * sd_lead_time_demand * @unit_normal_loss
                               / annual_demand), 2) END,
    ROUND(current_avg_inv * cost * @holding_cost_rate
          + recent_pos * (365 / days_observed) * @order_cost, 2),
    ROUND(CASE WHEN d = 0 THEN 0
               ELSE (ss + eoq / 2) * cost * @holding_cost_rate
                    + (annual_demand / eoq) * @order_cost END, 2)
FROM policy;

-- =============================================================
-- PART 3. RESULTS
-- =============================================================

-- 3a. ABC summary: how concentrated is consumption value?
SELECT
    abc_class,
    COUNT(*)                                          AS products,
    SUM(reliable_history = 0)                         AS products_short_history,
    ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)  AS pct_of_products,
    ROUND(SUM(annual_consumption_value), 0)           AS annual_consumption_value,
    ROUND(SUM(value_share_pct), 1)                    AS pct_of_value
FROM inv_abc_xyz
GROUP BY abc_class
ORDER BY abc_class;

-- 3b. ABC x XYZ matrix (products with enough history only)
SELECT
    abc_class,
    SUM(xyz_class = 'X') AS X_steady,
    SUM(xyz_class = 'Y') AS Y_variable,
    SUM(xyz_class = 'Z') AS Z_erratic,
    COUNT(*)             AS total
FROM inv_abc_xyz
WHERE reliable_history = 1
GROUP BY abc_class
ORDER BY abc_class;

-- 3c. Products that need replenishment now (simulated position).
--     Check reliable_history: for 'No' rows the policy is based
--     on less than 6 months of sales, so treat it with caution.
SELECT
    pol.replenishment_priority,
    p.product_name,
    w.warehouse_name,
    s.supplier_name,
    a.abc_xyz,
    CASE WHEN a.reliable_history = 1 THEN 'Yes'
         ELSE 'No - under 6 months of sales' END     AS reliable_history,
    pol.stock_on_hand,
    pol.on_order,
    pol.safety_stock,
    pol.reorder_point,
    pol.eoq,
    pol.suggested_order_qty,
    pol.days_of_cover
FROM inv_policy pol
INNER JOIN dim_product    p ON p.product_card_id = pol.product_card_id
INNER JOIN syn_warehouses w ON w.warehouse_id    = pol.warehouse_id
INNER JOIN syn_suppliers  s ON s.supplier_id     = pol.supplier_id
INNER JOIN inv_abc_xyz    a ON a.product_card_id = pol.product_card_id
WHERE pol.replenishment_priority LIKE '1%'
   OR pol.replenishment_priority LIKE '2%'
ORDER BY pol.replenishment_priority, a.abc_class, pol.days_of_cover;

-- 3d. How many product x warehouse lines are in each priority
SELECT
    replenishment_priority,
    COUNT(*)                                   AS line_count,
    ROUND(SUM(stock_on_hand * unit_cost), 0)   AS stock_value
FROM inv_policy
GROUP BY replenishment_priority
ORDER BY replenishment_priority;

-- 3e. Current (simulated) vs proposed (ESTIMATE) by ABC class.
--     Lines with recent demand and reliable history only.
SELECT
    a.abc_class,
    COUNT(*)                                                         AS line_count,
    ROUND(SUM(pol.current_avg_inventory  * pol.unit_cost), 0)        AS current_avg_inventory_value,
    ROUND(SUM(pol.proposed_avg_inventory * pol.unit_cost), 0)        AS proposed_avg_inventory_value,
    ROUND(SUM(pol.current_fill_rate_pct  * pol.avg_daily_demand)
          / SUM(pol.avg_daily_demand), 1)                            AS current_fill_rate_pct,
    ROUND(SUM(pol.proposed_fill_rate_pct * pol.avg_daily_demand)
          / SUM(pol.avg_daily_demand), 1)                            AS proposed_fill_rate_pct_est,
    ROUND(SUM(pol.current_annual_cost), 0)                           AS current_annual_cost,
    ROUND(SUM(pol.proposed_annual_cost), 0)                          AS proposed_annual_cost_est
FROM inv_policy pol
INNER JOIN inv_abc_xyz a ON a.product_card_id = pol.product_card_id
WHERE pol.avg_daily_demand > 0
  AND a.reliable_history = 1
GROUP BY a.abc_class WITH ROLLUP;

-- 3f. Sanity checks (expected: 100.0 / 0 / 0 / 0)
SELECT
    (SELECT ROUND(SUM(value_share_pct), 1) FROM inv_abc_xyz)   AS total_value_share_pct,
    (SELECT SUM(reorder_point < safety_stock) FROM inv_policy) AS rop_below_ss,
    (SELECT SUM(eoq = 0 AND avg_daily_demand > 0) FROM inv_policy) AS missing_eoq,
    (SELECT COUNT(*) FROM inv_policy pol
       LEFT JOIN inv_abc_xyz a ON a.product_card_id = pol.product_card_id
      WHERE a.product_card_id IS NULL)                         AS policy_without_class;
