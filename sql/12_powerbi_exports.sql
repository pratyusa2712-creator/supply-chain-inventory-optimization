-- =============================================================
-- 12_powerbi_exports.sql
-- Star-schema tables for powerbi/Supply_Chain_Dashboard.pbip.
-- Each view = one CSV in powerbi/data/ (Power Query loads them).
-- To refresh a CSV: SELECT * FROM <view>; -> "Export recordset"
-- -> save over powerbi/data/<view name without vw_>.csv
--
--   dim_product, dim_date               REAL
--   fact_sales                          REAL (valid orders, Jan 2015 - Sep 2017)
--   dim_warehouse, dim_supplier,
--   fact_inventory_daily,
--   fact_purchase_orders, fact_policy   SYNTHETIC (see notebook 03)
--
-- Run 10_inventory_optimization.sql first.
-- =============================================================
USE supply_chain_optimization;

-- Products sold in the analysis window, with ABC/XYZ and demand class
CREATE OR REPLACE VIEW vw_dim_product AS
WITH velocity AS (
    SELECT product_card_id,
           PERIOD_DIFF(DATE_FORMAT(MAX(order_date), '%Y%m'),
                       DATE_FORMAT(MIN(order_date), '%Y%m')) + 1 AS months_on_sale,
           SUM(quantity) AS units
    FROM vw_demand_window
    GROUP BY product_card_id
),
ranked AS (
    SELECT *,
           CASE WHEN months_on_sale >= 6
                THEN NTILE(4) OVER (PARTITION BY months_on_sale >= 6
                                    ORDER BY units / months_on_sale DESC)
           END AS velocity_quartile
    FROM velocity
)
SELECT
    p.product_card_id,
    p.product_name,
    p.department_name,
    p.category_name,
    p.selling_price,
    p.estimated_unit_cost                    AS unit_cost,
    ps.supplier_id,
    s.supplier_name,
    a.abc_class,
    a.xyz_class,
    a.abc_xyz,
    CASE WHEN a.reliable_history = 1 THEN 'Yes' ELSE 'No' END AS reliable_history,
    a.months_active,
    a.annual_consumption_value,
    a.demand_cv,
    CASE r.velocity_quartile
        WHEN 1 THEN '1 - High demand (fast-moving)'
        WHEN 2 THEN '2 - Medium demand'
        WHEN 3 THEN '3 - Low demand'
        WHEN 4 THEN '4 - Slow-moving'
        ELSE        '5 - New product (< 6 months)'
    END                                      AS demand_class
FROM dim_product p
INNER JOIN inv_abc_xyz a           ON a.product_card_id  = p.product_card_id
INNER JOIN syn_product_supplier ps ON ps.product_card_id = p.product_card_id
INNER JOIN syn_suppliers s         ON s.supplier_id      = ps.supplier_id
INNER JOIN ranked r                ON r.product_card_id  = p.product_card_id;

-- Calendar for the analysis window
CREATE OR REPLACE VIEW vw_dim_date AS
SELECT
    date_key                         AS `date`,
    year,
    quarter,
    CONCAT('Q', quarter)             AS quarter_label,
    month                            AS month_number,
    LEFT(month_name, 3)              AS month_short,
    month_label                      AS month_label,
    year * 100 + month               AS month_sort,
    day_of_week,
    LEFT(day_name, 3)                AS day_short
FROM dim_date
WHERE date_key BETWEEN '2015-01-01' AND '2017-09-30';

CREATE OR REPLACE VIEW vw_dim_warehouse AS
SELECT warehouse_id, warehouse_name, location, customers_served
FROM syn_warehouses;

CREATE OR REPLACE VIEW vw_dim_supplier AS
SELECT supplier_id, supplier_name, country, quoted_lead_time_days
FROM syn_suppliers;

-- REAL sales. warehouse_id uses the same customer-location rule as
-- notebook 03: Puerto Rico -> 1; Northeast and Southeast states (US Census
-- New England, Middle Atlantic, South Atlantic, East South Central) -> 2;
-- every other state -> 3. DataCo's market field is not used: it rotates
-- between regions in blocks of months, which would switch warehouses on and off.
CREATE OR REPLACE VIEW vw_fact_sales AS
SELECT
    order_item_id,
    order_id,
    order_date_key                   AS order_date,
    product_card_id,
    CASE
        WHEN customer_state = 'PR' THEN 1
        WHEN customer_state IN ('CT','ME','MA','NH','RI','VT', 'NJ','NY','PA',
                                'DE','MD','DC','VA','WV','NC','SC','GA','FL',
                                'KY','TN','AL','MS') THEN 2
        ELSE 3
    END                              AS warehouse_id,
    market,
    quantity,
    net_sales,
    net_sales - profit               AS cost_of_sales,
    profit
FROM vw_demand_window;

CREATE OR REPLACE VIEW vw_fact_inventory_daily AS
SELECT snapshot_date, product_card_id, warehouse_id, opening_stock, received_units,
       demand_units, fulfilled_units, lost_units, closing_stock, on_order_units
FROM syn_inventory_daily;

CREATE OR REPLACE VIEW vw_fact_purchase_orders AS
SELECT
    v.po_id, v.supplier_id, v.product_card_id, v.warehouse_id,
    v.order_date, v.promised_date, v.delivery_date,
    v.ordered_qty, v.received_qty, po.unit_cost,
    v.po_status, v.promised_lead_time_days, v.actual_lead_time_days, v.delay_days,
    v.is_on_time, v.is_short_shipped
FROM vw_po_performance v
INNER JOIN syn_purchase_orders po ON po.po_id = v.po_id;

-- Policy per product x warehouse on the as-of date. The base inputs
-- (avg/std daily demand, lead time) are kept at full precision so the
-- what-if DAX measures can recalculate safety stock and reorder points.
CREATE OR REPLACE VIEW vw_fact_policy AS
WITH lt AS (
    SELECT supplier_id,
           AVG(actual_lead_time_days)         AS avg_lead_time_days,
           STDDEV_SAMP(actual_lead_time_days) AS std_lead_time_days
    FROM vw_po_performance
    WHERE po_status = 'Delivered'
    GROUP BY supplier_id
)
SELECT
    pol.product_card_id,
    pol.warehouse_id,
    pol.supplier_id,
    sp.avg_daily_demand,
    sp.std_daily_demand,
    lt.avg_lead_time_days,
    lt.std_lead_time_days,
    pol.safety_stock,
    pol.reorder_point,
    pol.eoq,
    pol.stock_on_hand,
    pol.on_order,
    pol.inventory_position,
    pol.days_of_cover,
    pol.replenishment_priority,
    pol.suggested_order_qty,
    sp.current_avg_inventory,
    pol.proposed_avg_inventory,
    pol.current_fill_rate_pct / 100  AS current_fill_rate,
    pol.proposed_fill_rate_pct / 100 AS proposed_fill_rate,
    pol.current_annual_cost,
    pol.proposed_annual_cost,
    sp.demand_units                  AS demand_units_180d,
    sp.fulfilled_units               AS fulfilled_units_180d
FROM inv_policy pol
INNER JOIN vw_excel_stock_position sp ON sp.product_card_id = pol.product_card_id
                                     AND sp.warehouse_id    = pol.warehouse_id
INNER JOIN lt                         ON lt.supplier_id     = pol.supplier_id;

-- Row counts and reconciliation (expected: totals equal)
SELECT 'vw_dim_product' AS view_name, COUNT(*) AS row_count FROM vw_dim_product
UNION ALL SELECT 'vw_dim_date',             COUNT(*) FROM vw_dim_date
UNION ALL SELECT 'vw_dim_warehouse',        COUNT(*) FROM vw_dim_warehouse
UNION ALL SELECT 'vw_dim_supplier',         COUNT(*) FROM vw_dim_supplier
UNION ALL SELECT 'vw_fact_sales',           COUNT(*) FROM vw_fact_sales
UNION ALL SELECT 'vw_fact_inventory_daily', COUNT(*) FROM vw_fact_inventory_daily
UNION ALL SELECT 'vw_fact_purchase_orders', COUNT(*) FROM vw_fact_purchase_orders
UNION ALL SELECT 'vw_fact_policy',          COUNT(*) FROM vw_fact_policy;

SELECT
    (SELECT SUM(quantity)     FROM vw_fact_sales)           AS sales_units,
    (SELECT SUM(demand_units) FROM vw_fact_inventory_daily) AS inventory_demand_units;
