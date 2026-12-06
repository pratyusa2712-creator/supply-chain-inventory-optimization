-- =============================================================
-- 09_supplier_inventory_kpis.sql
-- Supplier, procurement and inventory KPIs (brief, Phases 2-3).
--
--  ** Every result in this script comes from the SYNTHETIC syn_ **
--  ** tables. Report them as SIMULATED, not as real findings.   **
--
-- Period: Jan 2015 - Sep 2017 (the analysis window).
-- Inventory is valued at dim_product.estimated_unit_cost.
-- Run 08_load_synthetic_data.sql first.
-- =============================================================
USE supply_chain_optimization;

-- -------------------------------------------------------------
-- VIEW 1. One row per purchase order with its delivery result
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_po_performance AS
SELECT
    po.po_id,
    po.supplier_id,
    s.supplier_name,
    po.product_card_id,
    po.warehouse_id,
    po.order_date,
    po.promised_date,
    d.delivery_date,
    po.ordered_qty,
    d.received_qty,
    po.ordered_qty * po.unit_cost                          AS po_value,
    CASE WHEN d.po_id IS NULL THEN 'Open' ELSE 'Delivered' END AS po_status,
    DATEDIFF(po.promised_date, po.order_date)              AS promised_lead_time_days,
    DATEDIFF(d.delivery_date, po.order_date)               AS actual_lead_time_days,
    DATEDIFF(d.delivery_date, po.promised_date)            AS delay_days,      -- < 0 = early
    CASE WHEN d.po_id IS NULL THEN NULL
         WHEN d.delivery_date <= po.promised_date THEN 1 ELSE 0 END AS is_on_time,
    CASE WHEN d.po_id IS NULL THEN NULL
         WHEN d.received_qty < po.ordered_qty THEN 1 ELSE 0 END     AS is_short_shipped
FROM syn_purchase_orders po
INNER JOIN syn_suppliers s ON s.supplier_id = po.supplier_id
LEFT  JOIN syn_deliveries d ON d.po_id = po.po_id;

-- -------------------------------------------------------------
-- VIEW 2. Daily inventory valued at estimated unit cost
-- -------------------------------------------------------------
CREATE OR REPLACE VIEW vw_inventory_value_daily AS
SELECT
    i.snapshot_date,
    i.product_card_id,
    i.warehouse_id,
    i.closing_stock,
    i.demand_units,
    i.fulfilled_units,
    i.lost_units,
    i.on_order_units,
    p.estimated_unit_cost,
    i.closing_stock   * p.estimated_unit_cost  AS inventory_value,
    i.fulfilled_units * p.estimated_unit_cost  AS cogs,               -- cost of goods sold
    (i.lost_units > 0)                         AS is_stockout_day
FROM syn_inventory_daily i
INNER JOIN dim_product p ON p.product_card_id = i.product_card_id;

-- =============================================================
-- PART A. SUPPLIER & PROCUREMENT PERFORMANCE
-- =============================================================

-- A1. Supplier scorecard
SELECT
    supplier_name,
    COUNT(*)                                            AS purchase_orders,
    SUM(po_status = 'Open')                             AS open_pos,
    ROUND(AVG(promised_lead_time_days), 1)              AS promised_lead_time,
    ROUND(AVG(actual_lead_time_days), 1)                AS avg_actual_lead_time,
    ROUND(STDDEV_SAMP(actual_lead_time_days), 1)        AS lead_time_std_dev,
    ROUND(100 * AVG(is_on_time), 1)                     AS on_time_delivery_pct,
    ROUND(AVG(CASE WHEN delay_days > 0 THEN delay_days END), 1) AS avg_days_late_when_late,
    ROUND(100 * SUM(received_qty) / SUM(CASE WHEN po_status = 'Delivered'
                                             THEN ordered_qty END), 1) AS received_vs_ordered_pct,
    SUM(is_short_shipped)                               AS short_shipments,
    ROUND(SUM(po_value), 0)                             AS value_ordered,
    RANK() OVER (ORDER BY AVG(is_on_time) DESC)         AS reliability_rank
FROM vw_po_performance
GROUP BY supplier_id, supplier_name
ORDER BY reliability_rank;

-- A2. Monthly on-time delivery rate (all suppliers) with the
--     change from last month (LAG) and a 3-month rolling average
WITH monthly AS (
    SELECT
        DATE_FORMAT(delivery_date, '%Y-%m')   AS delivery_month,
        COUNT(*)                              AS deliveries,
        SUM(is_on_time = 0)                   AS late_deliveries,
        100 * AVG(is_on_time)                 AS on_time_pct
    FROM vw_po_performance
    WHERE po_status = 'Delivered'
    GROUP BY delivery_month
)
SELECT
    delivery_month,
    deliveries,
    late_deliveries,
    ROUND(on_time_pct, 1)                                         AS on_time_pct,
    ROUND(on_time_pct - LAG(on_time_pct) OVER (ORDER BY delivery_month), 1) AS change_vs_last_month,
    ROUND(AVG(on_time_pct) OVER (ORDER BY delivery_month
                                 ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1) AS rolling_3_month_on_time_pct
FROM monthly
ORDER BY delivery_month;

-- A3. The 20 latest purchase orders (largest delays)
SELECT
    po_id,
    supplier_name,
    p.product_name,
    w.warehouse_name,
    order_date,
    promised_date,
    delivery_date,
    delay_days,
    ordered_qty,
    received_qty
FROM vw_po_performance v
INNER JOIN dim_product    p ON p.product_card_id = v.product_card_id
INNER JOIN syn_warehouses w ON w.warehouse_id    = v.warehouse_id
WHERE is_on_time = 0
ORDER BY delay_days DESC, po_id
LIMIT 20;

-- A4. Suppliers whose average delay is above the overall average
--     (subquery in HAVING)
SELECT
    supplier_name,
    ROUND(AVG(delay_days), 2) AS avg_delay_days
FROM vw_po_performance
WHERE po_status = 'Delivered'
GROUP BY supplier_id, supplier_name
HAVING AVG(delay_days) > (SELECT AVG(delay_days)
                          FROM vw_po_performance
                          WHERE po_status = 'Delivered')
ORDER BY avg_delay_days DESC;

-- =============================================================
-- PART B. INVENTORY KPIs
--   Inventory turnover = COGS / average inventory value (annualised)
--   Days inventory outstanding (DIO) = 365 / turnover
--   Stockout frequency = % of product-warehouse days with lost demand
--   Fill rate = fulfilled units / demand units
-- =============================================================

-- B1. Company-wide and per-warehouse inventory KPIs
WITH daily_totals AS (
    SELECT snapshot_date,
           warehouse_id,
           SUM(inventory_value) AS inventory_value,
           SUM(cogs)            AS cogs
    FROM vw_inventory_value_daily
    GROUP BY snapshot_date, warehouse_id
),
per_warehouse AS (
    SELECT warehouse_id,
           AVG(inventory_value)                       AS avg_inventory_value,
           SUM(cogs)                                  AS total_cogs,
           COUNT(DISTINCT snapshot_date) / 365.0      AS years
    FROM daily_totals
    GROUP BY warehouse_id
),
service AS (
    SELECT warehouse_id,
           100 * AVG(is_stockout_day)                 AS stockout_frequency_pct,
           100 * SUM(fulfilled_units) / SUM(demand_units) AS fill_rate_pct
    FROM vw_inventory_value_daily
    GROUP BY warehouse_id
)
SELECT
    w.warehouse_name,
    ROUND(pw.avg_inventory_value, 0)                             AS avg_inventory_value,
    ROUND(pw.total_cogs / pw.years, 0)                           AS annual_cogs,
    ROUND((pw.total_cogs / pw.years) / pw.avg_inventory_value, 2) AS inventory_turnover,
    ROUND(365 / ((pw.total_cogs / pw.years) / pw.avg_inventory_value), 1) AS days_inventory_outstanding,
    ROUND(s.stockout_frequency_pct, 2)                           AS stockout_frequency_pct,
    ROUND(s.fill_rate_pct, 1)                                    AS fill_rate_pct
FROM per_warehouse pw
INNER JOIN service s        ON s.warehouse_id = pw.warehouse_id
INNER JOIN syn_warehouses w ON w.warehouse_id = pw.warehouse_id
UNION ALL
SELECT
    'ALL WAREHOUSES',
    ROUND(SUM(pw.avg_inventory_value), 0),
    ROUND(SUM(pw.total_cogs / pw.years), 0),
    ROUND(SUM(pw.total_cogs / pw.years) / SUM(pw.avg_inventory_value), 2),
    ROUND(365 / (SUM(pw.total_cogs / pw.years) / SUM(pw.avg_inventory_value)), 1),
    (SELECT ROUND(100 * AVG(is_stockout_day), 2) FROM vw_inventory_value_daily),
    (SELECT ROUND(100 * SUM(fulfilled_units) / SUM(demand_units), 1) FROM vw_inventory_value_daily)
FROM per_warehouse pw;

-- B2. Product-level turnover, DIO and stockouts
WITH product_daily AS (
    SELECT product_card_id,
           snapshot_date,
           SUM(inventory_value) AS inventory_value,
           SUM(cogs)            AS cogs,
           SUM(demand_units)    AS demand_units,
           SUM(fulfilled_units) AS fulfilled_units,
           SUM(lost_units)      AS lost_units,
           MAX(is_stockout_day) AS any_stockout
    FROM vw_inventory_value_daily
    GROUP BY product_card_id, snapshot_date
),
product_kpis AS (
    SELECT product_card_id,
           AVG(inventory_value)                        AS avg_inventory_value,
           SUM(cogs) / (COUNT(*) / 365.0)              AS annual_cogs,
           SUM(any_stockout)                           AS stockout_days,
           100 * SUM(fulfilled_units) / NULLIF(SUM(demand_units), 0) AS fill_rate_pct,
           SUM(lost_units)                             AS lost_units
    FROM product_daily
    GROUP BY product_card_id
)
SELECT
    k.product_card_id,
    p.product_name,
    ROUND(k.avg_inventory_value, 0)                                AS avg_inventory_value,
    ROUND(k.annual_cogs / NULLIF(k.avg_inventory_value, 0), 2)     AS inventory_turnover,
    ROUND(365 * k.avg_inventory_value / NULLIF(k.annual_cogs, 0), 1) AS days_inventory_outstanding,
    k.stockout_days,
    k.lost_units,
    ROUND(k.fill_rate_pct, 1)                                      AS fill_rate_pct,
    RANK() OVER (ORDER BY k.stockout_days DESC)                    AS stockout_rank
FROM product_kpis k
INNER JOIN dim_product p ON p.product_card_id = k.product_card_id
ORDER BY stockout_rank, k.lost_units DESC;

-- B3. Products most frequently at risk of stockout (top 15)
SELECT
    p.product_name,
    w.warehouse_name,
    SUM(v.is_stockout_day)                          AS stockout_days,
    ROUND(100 * AVG(v.is_stockout_day), 1)          AS stockout_frequency_pct,
    SUM(v.lost_units)                               AS lost_units,
    ROUND(SUM(v.lost_units * v.estimated_unit_cost), 0) AS lost_units_at_cost
FROM vw_inventory_value_daily v
INNER JOIN dim_product    p ON p.product_card_id = v.product_card_id
INNER JOIN syn_warehouses w ON w.warehouse_id    = v.warehouse_id
GROUP BY p.product_name, w.warehouse_name
HAVING stockout_days > 0
ORDER BY stockout_days DESC
LIMIT 15;

-- B4. Stockout pattern by month with LAG
WITH monthly AS (
    SELECT DATE_FORMAT(snapshot_date, '%Y-%m') AS month_label,
           SUM(is_stockout_day)                AS stockout_days,
           SUM(lost_units)                     AS lost_units,
           100 * SUM(fulfilled_units) / SUM(demand_units) AS fill_rate_pct
    FROM vw_inventory_value_daily
    GROUP BY month_label
)
SELECT month_label,
       stockout_days,
       lost_units,
       ROUND(fill_rate_pct, 1)                                       AS fill_rate_pct,
       stockout_days - LAG(stockout_days) OVER (ORDER BY month_label) AS change_vs_last_month
FROM monthly
ORDER BY month_label;

-- B5. Warehouse-level stock position at the end of the window
SELECT
    w.warehouse_name,
    COUNT(DISTINCT v.product_card_id)               AS products_tracked,
    SUM(v.closing_stock)                            AS units_on_hand,
    ROUND(SUM(v.inventory_value), 0)                AS inventory_value,
    ROUND(100 * SUM(v.inventory_value)
          / SUM(SUM(v.inventory_value)) OVER (), 1) AS pct_of_total_value,
    SUM(v.on_order_units)                           AS units_on_order
FROM vw_inventory_value_daily v
INNER JOIN syn_warehouses w ON w.warehouse_id = v.warehouse_id
WHERE v.snapshot_date = (SELECT MAX(snapshot_date) FROM syn_inventory_daily)
GROUP BY w.warehouse_name
ORDER BY inventory_value DESC;

-- B6. Slow-moving and excess inventory at the end of the window
--     Days of cover = stock on hand / average daily demand of the
--     last 180 days (same period as the policy in script 10).
WITH last_day AS (
    SELECT MAX(snapshot_date) AS d FROM syn_inventory_daily
),
recent AS (
    SELECT i.product_card_id,
           i.warehouse_id,
           SUM(i.demand_units) / 180.0 AS avg_daily_demand_180d
    FROM syn_inventory_daily i, last_day
    WHERE i.snapshot_date > last_day.d - INTERVAL 180 DAY
    GROUP BY i.product_card_id, i.warehouse_id
),
position AS (
    SELECT v.product_card_id,
           v.warehouse_id,
           v.closing_stock,
           v.inventory_value,
           r.avg_daily_demand_180d,
           v.closing_stock / NULLIF(r.avg_daily_demand_180d, 0) AS days_of_cover
    FROM vw_inventory_value_daily v
    INNER JOIN last_day ON v.snapshot_date = last_day.d
    LEFT  JOIN recent r ON r.product_card_id = v.product_card_id
                       AND r.warehouse_id    = v.warehouse_id
    WHERE v.closing_stock > 0
)
SELECT
    CASE
        WHEN COALESCE(avg_daily_demand_180d, 0) = 0 THEN '1 - Dead stock (no sales in 180 days)'
        WHEN days_of_cover > 180                   THEN '2 - Excess (> 180 days of cover)'
        WHEN days_of_cover > 90                    THEN '3 - Slow-moving (90-180 days of cover)'
        ELSE                                            '4 - Healthy (<= 90 days of cover)'
    END                              AS stock_status,
    COUNT(*)                         AS product_warehouse_lines,
    SUM(closing_stock)               AS units,
    ROUND(SUM(inventory_value), 0)   AS inventory_value,
    ROUND(100 * SUM(inventory_value) / SUM(SUM(inventory_value)) OVER (), 1) AS pct_of_inventory_value
FROM position
GROUP BY stock_status
ORDER BY stock_status;
