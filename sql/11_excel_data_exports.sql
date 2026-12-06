-- =============================================================
-- 11_excel_data_exports.sql
-- Source data for excel/Supply_Chain_Inventory_Model.xlsx.
--
-- Each view below = one Data_ sheet in the workbook (and one CSV
-- in excel/source_data/ for Power Query). To refresh a CSV:
--   SELECT * FROM <view>;  ->  "Export recordset" (disk icon above
--   the result grid)  ->  save over the CSV of the same name.
--
-- The workbook does the calculations itself (ABC/XYZ, supplier
-- KPIs, safety stock, reorder point, EOQ, scenarios); these views
-- only supply the inputs.
--
-- REAL data:      vw_excel_products, vw_excel_monthly_demand
-- SYNTHETIC data: vw_excel_suppliers, vw_excel_warehouses,
--                 vw_excel_purchase_orders, vw_excel_stock_position
--
-- Run 10_inventory_optimization.sql first.
-- =============================================================
USE supply_chain_optimization;

-- Products in the analysis window (REAL), with their synthetic supplier
CREATE OR REPLACE VIEW vw_excel_products AS
SELECT
    p.product_card_id,
    p.product_name,
    p.department_name,
    p.category_name,
    p.selling_price,
    p.estimated_unit_cost,
    ps.supplier_id
FROM dim_product p
INNER JOIN inv_abc_xyz a           ON a.product_card_id  = p.product_card_id
INNER JOIN syn_product_supplier ps ON ps.product_card_id = p.product_card_id
ORDER BY p.product_card_id;

-- Monthly demand per product, zero months included (REAL)
CREATE OR REPLACE VIEW vw_excel_monthly_demand AS
SELECT product_card_id, demand_month, units, revenue
FROM inv_monthly_demand
ORDER BY product_card_id, demand_month;

-- Suppliers (SYNTHETIC)
CREATE OR REPLACE VIEW vw_excel_suppliers AS
SELECT supplier_id, supplier_name, country, quoted_lead_time_days
FROM syn_suppliers
ORDER BY supplier_id;

-- Warehouses (SYNTHETIC)
CREATE OR REPLACE VIEW vw_excel_warehouses AS
SELECT warehouse_id, warehouse_name, location, customers_served
FROM syn_warehouses
ORDER BY warehouse_id;

-- Purchase orders with their delivery, if any (SYNTHETIC)
CREATE OR REPLACE VIEW vw_excel_purchase_orders AS
SELECT
    po.po_id,
    po.supplier_id,
    po.product_card_id,
    po.warehouse_id,
    po.order_date,
    po.promised_date,
    d.delivery_date,          -- empty = still open
    po.ordered_qty,
    d.received_qty,
    po.unit_cost
FROM syn_purchase_orders po
LEFT JOIN syn_deliveries d ON d.po_id = po.po_id
ORDER BY po.po_id;

-- Stock position on the last day + demand statistics of the last
-- 180 days, per product x warehouse (SYNTHETIC stock, REAL demand).
-- Same inputs that 10_inventory_optimization.sql uses.
CREATE OR REPLACE VIEW vw_excel_stock_position AS
WITH as_of AS (
    SELECT MAX(snapshot_date) AS d FROM syn_inventory_daily
),
recent AS (
    SELECT i.product_card_id,
           i.warehouse_id,
           AVG(i.demand_units)                      AS avg_daily_demand,
           COALESCE(STDDEV_SAMP(i.demand_units), 0) AS std_daily_demand,
           AVG(i.closing_stock)                     AS current_avg_inventory,
           SUM(i.demand_units)                      AS demand_units,
           SUM(i.fulfilled_units)                   AS fulfilled_units,
           COUNT(*)                                 AS days_observed
    FROM syn_inventory_daily i
    CROSS JOIN as_of
    WHERE i.snapshot_date > as_of.d - INTERVAL 180 DAY
    GROUP BY i.product_card_id, i.warehouse_id
),
recent_pos AS (
    SELECT po.product_card_id, po.warehouse_id, COUNT(*) AS pos_placed
    FROM syn_purchase_orders po
    CROSS JOIN as_of
    WHERE po.order_date > as_of.d - INTERVAL 180 DAY
    GROUP BY po.product_card_id, po.warehouse_id
)
SELECT
    t.product_card_id,
    t.warehouse_id,
    t.snapshot_date                AS as_of_date,
    r.avg_daily_demand,
    r.std_daily_demand,
    t.closing_stock                AS stock_on_hand,
    t.on_order_units               AS on_order,
    r.current_avg_inventory,
    r.demand_units,
    r.fulfilled_units,
    COALESCE(rp.pos_placed, 0)     AS pos_placed,
    r.days_observed
FROM syn_inventory_daily t
INNER JOIN as_of           ON t.snapshot_date = as_of.d
INNER JOIN recent r        ON r.product_card_id = t.product_card_id
                          AND r.warehouse_id    = t.warehouse_id
LEFT  JOIN recent_pos rp   ON rp.product_card_id = t.product_card_id
                          AND rp.warehouse_id    = t.warehouse_id
ORDER BY t.product_card_id, t.warehouse_id;

-- Row counts (expected: 100 / 1766 / 6 / 3 / 4269 / 297)
SELECT 'vw_excel_products' AS view_name, COUNT(*) AS row_count FROM vw_excel_products
UNION ALL SELECT 'vw_excel_monthly_demand',  COUNT(*) FROM vw_excel_monthly_demand
UNION ALL SELECT 'vw_excel_suppliers',       COUNT(*) FROM vw_excel_suppliers
UNION ALL SELECT 'vw_excel_warehouses',      COUNT(*) FROM vw_excel_warehouses
UNION ALL SELECT 'vw_excel_purchase_orders', COUNT(*) FROM vw_excel_purchase_orders
UNION ALL SELECT 'vw_excel_stock_position',  COUNT(*) FROM vw_excel_stock_position;
