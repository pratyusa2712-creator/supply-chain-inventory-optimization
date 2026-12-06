USE supply_chain_optimization;

-- Count imported records
SELECT COUNT(*) AS total_imported_rows
FROM stg_dataco_orders;

-- Count distinct order-item IDs
SELECT COUNT(DISTINCT order_item_id) AS unique_order_items
FROM stg_dataco_orders;

-- Count unique orders
SELECT COUNT(DISTINCT order_id) AS unique_orders
FROM stg_dataco_orders;

-- Check for missing order-item IDs
SELECT COUNT(*) AS missing_order_item_ids
FROM stg_dataco_orders
WHERE order_item_id IS NULL
   OR TRIM(order_item_id) = '';

-- Preview the first five rows
SELECT
    order_item_id,
    order_id,
    product_name,
    order_item_quantity,
    sales,
    order_date_dateorders
FROM stg_dataco_orders
LIMIT 5;


SHOW COUNT(*) WARNINGS;
SHOW WARNINGS LIMIT 20;

# Verify imported records and unique IDs
SELECT
    COUNT(*) AS total_rows,
    COUNT(DISTINCT order_item_id) AS unique_order_items,
    COUNT(DISTINCT order_id) AS unique_orders,
    COUNT(DISTINCT product_card_id) AS unique_products,
    COUNT(DISTINCT customer_id) AS unique_customers
FROM stg_dataco_orders;

# Check duplicates and missing identifiers
SELECT
    COUNT(*) - COUNT(DISTINCT order_item_id)
        AS duplicate_item_ids,

    SUM(
        order_item_id IS NULL
        OR TRIM(order_item_id) = ''
    ) AS missing_item_ids,

    SUM(
        order_id IS NULL
        OR TRIM(order_id) = ''
    ) AS missing_order_ids,

    SUM(
        product_card_id IS NULL
        OR TRIM(product_card_id) = ''
    ) AS missing_product_ids
FROM stg_dataco_orders;

# Validate numeric fields
SELECT
    SUM(
        order_item_quantity NOT REGEXP
        '^[0-9]+$'
    ) AS invalid_quantities,

    SUM(
        sales NOT REGEXP
        '^-?[0-9]+([.][0-9]+)?$'
    ) AS invalid_sales,

    SUM(
        order_item_product_price NOT REGEXP
        '^-?[0-9]+([.][0-9]+)?$'
    ) AS invalid_prices,

    SUM(
        order_item_total NOT REGEXP
        '^-?[0-9]+([.][0-9]+)?$'
    ) AS invalid_item_totals
FROM stg_dataco_orders;

# Validate dates and shipping chronology
SELECT
    MIN(
        STR_TO_DATE(
            order_date_dateorders,
            '%Y-%m-%d %H:%i:%s'
        )
    ) AS earliest_order,

    MAX(
        STR_TO_DATE(
            order_date_dateorders,
            '%Y-%m-%d %H:%i:%s'
        )
    ) AS latest_order,

    SUM(
        STR_TO_DATE(
            order_date_dateorders,
            '%Y-%m-%d %H:%i:%s'
        ) IS NULL
    ) AS invalid_order_dates,

    SUM(
        STR_TO_DATE(
            shipping_date_dateorders,
            '%Y-%m-%d %H:%i:%s'
        ) IS NULL
    ) AS invalid_shipping_dates
FROM stg_dataco_orders;

SELECT
    COUNT(*) AS shipping_before_order
FROM stg_dataco_orders
WHERE STR_TO_DATE(
        shipping_date_dateorders,
        '%Y-%m-%d %H:%i:%s'
      ) <
      STR_TO_DATE(
        order_date_dateorders,
        '%Y-%m-%d %H:%i:%s'
      );

# Check column alignment
SELECT
    order_item_id,
    order_id,
    product_card_id,
    product_name,
    order_item_quantity,
    sales,
    order_date_dateorders,
    shipping_date_dateorders
FROM stg_dataco_orders
LIMIT 10;
