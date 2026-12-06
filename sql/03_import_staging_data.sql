-- =============================================================
-- 03_import_staging_data.sql
-- Load the cleaned CSV (from 02_data_preprocessing.ipynb) into
-- the staging table. Safe to re-run: the table is emptied FIRST.
-- =============================================================
USE supply_chain_optimization;

-- 1. Empty the staging table so a re-run never doubles the rows
TRUNCATE TABLE stg_dataco_orders;

SELECT COUNT(*) AS rows_before_import
FROM stg_dataco_orders;

-- 2. Import the file
LOAD DATA LOCAL INFILE
'C:/Supply_Chain_Inventory_Optimization/data/processed/dataco_mysql_ready.csv'
INTO TABLE stg_dataco_orders
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
ESCAPED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES;

-- 3. Any conversion problems during the load show up here
SHOW COUNT(*) WARNINGS;

-- 4. Confirm the load (expected: 180519)
SELECT COUNT(*) AS total_rows
FROM stg_dataco_orders;
