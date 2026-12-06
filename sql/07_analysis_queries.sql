-- =============================================================
-- 07_analysis_queries.sql
-- Exploratory demand analysis on the REAL DataCo sales data
-- (brief, Phase 3). Run each query on its own in Workbench
-- (Ctrl+Enter) and screenshot / export the result grid.
--
-- Demand = units sold (quantity). Revenue = net_sales.
-- =============================================================
USE supply_chain_optimization;

-- -------------------------------------------------------------
-- VIEWS
-- -------------------------------------------------------------
-- Cancelled and suspected-fraud orders never shipped, so they
-- are not real demand.
CREATE OR REPLACE VIEW vw_valid_order_items AS
SELECT *
FROM fact_order_items
WHERE order_status NOT IN ('CANCELED', 'SUSPECTED_FRAUD');

-- Analysis window: Jan 2015 - Sep 2017.
-- From Oct 2017 the data changes (every order has exactly one
-- item, most products stop selling, new products appear for
-- 3-4 months), so inventory analysis uses this consistent period.
CREATE OR REPLACE VIEW vw_demand_window AS
SELECT *
FROM vw_valid_order_items
WHERE order_date < '2017-10-01';

-- How much did each filter remove?
SELECT
    (SELECT COUNT(*) FROM fact_order_items)     AS all_lines,
    (SELECT COUNT(*) FROM vw_valid_order_items) AS valid_lines,
    (SELECT COUNT(*) FROM vw_demand_window)     AS lines_in_window;

-- -------------------------------------------------------------
-- Q1. Demand overview (analysis window)
-- -------------------------------------------------------------
SELECT
    MIN(order_date_key)                                     AS first_day,
    MAX(order_date_key)                                     AS last_day,
    COUNT(DISTINCT order_id)                                AS orders,
    COUNT(*)                                                AS order_lines,
    SUM(quantity)                                           AS units_sold,
    COUNT(DISTINCT product_card_id)                         AS products,
    SUM(net_sales)                                          AS revenue,
    ROUND(SUM(quantity) / COUNT(DISTINCT order_date_key), 1) AS avg_units_per_day
FROM vw_demand_window;

-- -------------------------------------------------------------
-- Q2. Daily demand with a 7-day rolling average
--     (rolling average = window function with a frame)
-- -------------------------------------------------------------
WITH daily AS (
    SELECT order_date_key   AS day,
           SUM(quantity)    AS units
    FROM vw_demand_window
    GROUP BY order_date_key
)
SELECT
    day,
    units,
    ROUND(AVG(units) OVER (ORDER BY day
                           ROWS BETWEEN 6 PRECEDING AND CURRENT ROW), 1) AS rolling_7_day_avg
FROM daily
ORDER BY day;

-- -------------------------------------------------------------
-- Q3. Weekly demand with week-over-week change (LAG)
-- -------------------------------------------------------------
WITH weekly AS (
    SELECT
        YEARWEEK(order_date, 3)                  AS iso_week,
        MIN(order_date_key)                      AS week_start,
        SUM(quantity)                            AS units
    FROM vw_demand_window
    GROUP BY iso_week
)
SELECT
    iso_week,
    week_start,
    units,
    LAG(units) OVER (ORDER BY iso_week)                       AS previous_week_units,
    units - LAG(units) OVER (ORDER BY iso_week)               AS change_units,
    ROUND(100 * (units - LAG(units) OVER (ORDER BY iso_week))
          / LAG(units) OVER (ORDER BY iso_week), 1)           AS change_pct
FROM weekly
ORDER BY iso_week;

-- -------------------------------------------------------------
-- Q4. Monthly demand: previous month (LAG), next month (LEAD)
--     and a 3-month rolling average.
--     Full valid period shown on purpose: the drop from Oct 2017
--     is the data change described above, NOT a business decline.
-- -------------------------------------------------------------
WITH monthly AS (
    SELECT
        DATE_FORMAT(order_date, '%Y-%m')  AS order_month,
        SUM(quantity)                     AS units,
        SUM(net_sales)                    AS revenue
    FROM vw_valid_order_items
    GROUP BY order_month
)
SELECT
    order_month,
    units,
    revenue,
    LAG(units)  OVER (ORDER BY order_month)                    AS prev_month_units,
    LEAD(units) OVER (ORDER BY order_month)                    AS next_month_units,
    ROUND(100 * (units - LAG(units) OVER (ORDER BY order_month))
          / LAG(units) OVER (ORDER BY order_month), 1)         AS mom_change_pct,
    ROUND(AVG(units) OVER (ORDER BY order_month
                           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 0) AS rolling_3_month_avg
FROM monthly
ORDER BY order_month;

-- -------------------------------------------------------------
-- Q5. Seasonality: average demand per calendar month
--     (seasonal index 100 = an average month)
-- -------------------------------------------------------------
WITH monthly AS (
    SELECT YEAR(order_date)  AS yr,
           MONTH(order_date) AS mo,
           SUM(quantity)     AS units
    FROM vw_demand_window
    GROUP BY yr, mo
)
SELECT
    mo                                                    AS month_number,
    MONTHNAME(STR_TO_DATE(CONCAT('2000-', mo, '-01'), '%Y-%m-%d')) AS month_name,
    COUNT(*)                                              AS years_of_data,
    ROUND(AVG(units), 0)                                  AS avg_units,
    ROUND(100 * AVG(units) / (SELECT AVG(units) FROM monthly), 1) AS seasonal_index
FROM monthly
GROUP BY mo
ORDER BY mo;

-- Day-of-week pattern
SELECT
    d.day_of_week,
    d.day_name,
    ROUND(SUM(v.quantity) / COUNT(DISTINCT v.order_date_key), 1) AS avg_units_per_day
FROM vw_demand_window v
JOIN dim_date d ON d.date_key = v.order_date_key
GROUP BY d.day_of_week, d.day_name
ORDER BY d.day_of_week;

-- -------------------------------------------------------------
-- Q6. Category-level sales performance (ranked)
-- -------------------------------------------------------------
SELECT
    department_name,
    category_name,
    COUNT(DISTINCT product_card_id)                 AS products,
    SUM(quantity)                                   AS units,
    SUM(net_sales)                                  AS revenue,
    ROUND(100 * SUM(net_sales)
          / SUM(SUM(net_sales)) OVER (), 2)         AS revenue_share_pct,
    RANK() OVER (ORDER BY SUM(quantity) DESC)       AS units_rank,
    RANK() OVER (ORDER BY SUM(net_sales) DESC)      AS revenue_rank
FROM vw_demand_window
GROUP BY department_name, category_name
ORDER BY revenue DESC;

-- -------------------------------------------------------------
-- Q7. High-demand, low-demand and slow-moving products
--     Sales velocity = average units per month while the
--     product was on sale. Products with at least 6 months of
--     sales are split into 4 equal groups (NTILE) by velocity.
--     Newer products are labelled separately: a rate based on
--     1-5 months is not reliable enough to call them fast or slow.
-- -------------------------------------------------------------
WITH product_velocity AS (
    SELECT
        v.product_card_id,
        p.product_name,
        p.category_name,
        SUM(v.quantity)                                    AS units,
        SUM(v.net_sales)                                   AS revenue,
        PERIOD_DIFF(DATE_FORMAT(MAX(v.order_date), '%Y%m'),
                    DATE_FORMAT(MIN(v.order_date), '%Y%m')) + 1 AS months_on_sale,  -- calendar months
        MAX(v.order_date_key)                              AS last_sale_day
    FROM vw_demand_window v
    INNER JOIN dim_product p ON p.product_card_id = v.product_card_id
    GROUP BY v.product_card_id, p.product_name, p.category_name
    HAVING units > 0
),
ranked AS (
    SELECT *,
           ROUND(units / months_on_sale, 1) AS units_per_month,
           CASE WHEN months_on_sale >= 6
                THEN NTILE(4) OVER (PARTITION BY months_on_sale >= 6
                                    ORDER BY units / months_on_sale DESC)
           END                              AS velocity_quartile
    FROM product_velocity
)
SELECT
    product_card_id,
    product_name,
    category_name,
    units,
    months_on_sale,
    units_per_month,
    CASE velocity_quartile
        WHEN 1 THEN '1 - High demand (fast-moving)'
        WHEN 2 THEN '2 - Medium demand'
        WHEN 3 THEN '3 - Low demand'
        WHEN 4 THEN '4 - Slow-moving'
        ELSE        '5 - New product (< 6 months of sales)'
    END                                     AS demand_class,
    last_sale_day
FROM ranked
ORDER BY demand_class, units_per_month DESC;

-- Summary of the demand classes
WITH product_velocity AS (
    SELECT product_card_id,
           SUM(quantity)  AS units,
           SUM(net_sales) AS revenue,
           PERIOD_DIFF(DATE_FORMAT(MAX(order_date), '%Y%m'),
                       DATE_FORMAT(MIN(order_date), '%Y%m')) + 1 AS months_on_sale
    FROM vw_demand_window
    GROUP BY product_card_id
),
ranked AS (
    SELECT *,
           CASE WHEN months_on_sale >= 6
                THEN NTILE(4) OVER (PARTITION BY months_on_sale >= 6
                                    ORDER BY units / months_on_sale DESC)
           END AS velocity_quartile
    FROM product_velocity
)
SELECT
    CASE velocity_quartile
        WHEN 1 THEN '1 - High demand (fast-moving)'
        WHEN 2 THEN '2 - Medium demand'
        WHEN 3 THEN '3 - Low demand'
        WHEN 4 THEN '4 - Slow-moving'
        ELSE        '5 - New product (< 6 months of sales)'
    END                                                      AS demand_class,
    COUNT(*)                                                 AS products,
    SUM(units)                                               AS units,
    ROUND(100 * SUM(units)   / SUM(SUM(units))   OVER (), 1) AS pct_of_units,
    ROUND(100 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1) AS pct_of_revenue
FROM ranked
GROUP BY demand_class
ORDER BY demand_class;
