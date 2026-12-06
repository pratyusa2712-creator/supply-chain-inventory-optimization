# Supply Chain & Inventory Optimization | SQL, Excel, Power BI

End-to-end inventory analytics project: a MySQL database built from **real DataCo sales data (180,519 order lines)**, an Excel replenishment and what-if model, and a four-page interactive Power BI dashboard that sets safety stock, reorder points and order quantities for **297 product x warehouse lines**.

> **Data disclosure.** Sales and demand are **real** (DataCo Smart Supply Chain dataset, Jan 2015 - Sep 2017).
> DataCo has no stock, supplier, purchase-order or warehouse data, so that layer is **synthetic**: it was simulated from the real daily demand (`notebooks/03_synthetic_procurement_data.ipynb`, fixed random seed) and is labelled SIMULATED everywhere it appears. Policy results are **estimates**, not measured results.

![Executive overview](documentation/screenshots/01_executive_overview.png)

## Key results

| | Result | Data |
|---|---|---|
| Demand analysed | 164,572 valid order lines, 54,854 orders, 100 products, 359,163 units, $29.46M revenue (Jan 2015 - Sep 2017) | Real |
| Revenue concentration | 10 "A" products = 81.2% of annual consumption value; Fan Shop = 49.9% of revenue | Real |
| Demand variability | 75 products X (CV < 0.5), 25 Y, 0 Z; weak seasonality (calendar-month averages within -6% / +4% of the mean) | Real |
| Current policy (no safety stock) | 93.0% fill rate, stockouts on 2.52% of product x warehouse days. Availability is weakest on the cheaper products: A 94.2%, B 86.4%, C 83.8%. | Simulated |
| Proposed policy (95% service, SS + ROP + EOQ), 239 lines with 6+ months of history | Fill rate 93.9% -> 99.5% for 16% more average inventory ($452K -> $525K) and 8% more holding + ordering cost ($149K -> $161K) a year. A-product inventory stays flat; the extra stock goes to B and C products. | Estimate |
| What drives safety stock | 71% covers supplier lead-time variability, 29% demand variability | Estimate |
| Stress test (demand +10%, supplier delay +5 days) | Safety stock value $239K -> $277K; lines needing an order 66 -> 100 | Estimate |
| Needs action on 2017-09-30 | 75 lines at or below reorder point (12 below safety stock), 3,671 units to order; $387K above reorder point + EOQ | Simulated |

Full write-up: [Findings and recommendations](documentation/findings_and_recommendations.md) · [Methodology, KPIs, assumptions and limitations](documentation/project_documentation.md)

## Workflow

```
DataCo CSV (real) ──> notebooks 01-02 (inspect, clean) ──> MySQL 00-07 (staging, typed fact table, dimensions, EDA views)
                                     │
                                     └──> notebook 03 (synthetic suppliers, POs, deliveries, daily stock) ──> MySQL 08-10 (KPIs, ABC/XYZ, SS / ROP / EOQ policy)
                                                                                                              │
                                                       MySQL 11 ──> Excel model           MySQL 12 ──> Power BI star schema
```

| Layer | What it does |
|---|---|
| **SQL (MySQL 8)** | Schema with primary and foreign keys, staging import, data-quality checks and reconciliation, views, CTEs, subqueries, window functions (LAG, LEAD, RANK, NTILE, rolling averages), CASE, date logic. ABC/XYZ classification and the full SS / ROP / EOQ policy are calculated in SQL. |
| **Excel (2019)** | Assumptions sheet with input cells, demand summary, ABC/XYZ, supplier scorecard, safety stock and reorder point per line, replenishment priority tracker, what-if scenarios (demand growth and supplier delay), PivotTables and a PivotChart. SUMIFS, COUNTIFS, INDEX/MATCH, IFERROR, RANK, NORMSDIST, named ranges, conditional formatting, data validation. |
| **Power BI** | Star schema (4 dimensions, 4 facts, 14 relationships), Power Query loads, 77 DAX measures (CALCULATE, SUMX, DIVIDE, TOTALYTD, SAMEPERIODLASTYEAR, DATESINPERIOD, USERELATIONSHIP), what-if parameters, drillthrough page, report-page tooltip, conditional formatting. |

## Dashboard

| Page | Shows |
|---|---|
| 1 Executive Overview | Revenue, units, inventory value, turnover, fill rate, stockout frequency, demand trend with 3-month rolling average, replenishment alerts |
| 2 Inventory Performance | ABC x XYZ matrix, value vs demand variability, fast- and slow-moving products, stock by warehouse, excess and dead stock |
| 3 Supplier & Procurement | On-time delivery, lead time and its variability, late POs, received vs ordered, supplier scorecard |
| 4 Optimization & Recommendations | Safety stock, reorder point, EOQ, stock cover, replenishment priority; what-if slicers for demand growth, supplier delay and service level |
| Product Detail (drillthrough) | One product's demand, stock by warehouse and policy |

| | |
|---|---|
| ![Inventory performance](documentation/screenshots/02_inventory_performance.png) | ![Supplier and procurement](documentation/screenshots/03_supplier_procurement.png) |
| ![Optimization and recommendations](documentation/screenshots/04_optimization_recommendations.png) | ![Product detail drillthrough](documentation/screenshots/05_product_detail_drillthrough.png) |

## Repository structure

```
data/
  raw/                     DataCo files (not in the repo: download, see below)
  processed/               data_quality_report.csv (+ dataco_mysql_ready.csv, created by notebook 02)
  synthetic/               syn_*.csv  SYNTHETIC suppliers, warehouses, POs, deliveries, daily stock
notebooks/
  01_data_inspection.ipynb             profile the raw file
  02_data_preprocessing.ipynb          clean column names, write the MySQL-ready CSV
  03_synthetic_procurement_data.ipynb  simulate the procurement and stock layer
sql/
  00-04  database, staging table, import, staging validation
  05-07  typed fact table, dimensions, exploratory analysis views and queries
  08-10  synthetic layer load, supplier and inventory KPIs, ABC/XYZ and SS/ROP/EOQ policy
  11-12  views exported for Excel and Power BI
excel/
  Supply_Chain_Inventory_Model.xlsx   the model (README sheet inside)
  source_data/                        CSV exports used by the Data_ sheets
powerbi/
  Supply_Chain_Dashboard.pbix         dashboard (single file)
  Supply_Chain_Dashboard.pbip + .Report/ + .SemanticModel/   same report as a Power BI Project (text files, diff-friendly)
  data/                               CSV exports loaded by Power Query
documentation/
  project_documentation.md, findings_and_recommendations.md, resume_bullets.md, screenshots/
```

## How to run it

1. **Data.** Download the dataset from Mendeley Data (link below) and put `DataCoSupplyChainDataset.csv` in `data/raw/`.
2. **Notebooks.** Run `01` and `02` (creates `data/processed/dataco_mysql_ready.csv`), then `03` (re-creates `data/synthetic/`; the seed makes the output identical).
3. **SQL.** In MySQL 8, run `sql/00` to `sql/12` in order. `01` enables `local_infile`; in MySQL Workbench also add `OPT_LOCAL_INFILE=1` to the connection's advanced options. Scripts `03` and `08` load files from `C:/Supply_Chain_Inventory_Optimization/...`; change that path if the project lives elsewhere.
4. **Excel.** Open `excel/Supply_Chain_Inventory_Model.xlsx` (Excel 2019 or later). Inputs are the yellow cells on the Assumptions sheet.
5. **Power BI.** Open `powerbi/Supply_Chain_Dashboard.pbix` in Power BI Desktop. If the project folder is not `C:\Supply_Chain_Inventory_Optimization`, change the `DataFolder` parameter (Transform data > Manage parameters) and refresh.

To refresh the Excel or Power BI CSVs after changing SQL, run the matching view in `sql/11` or `sql/12` and export the result over the CSV of the same name.

## Limitations

- Stock, supplier, PO and warehouse data are synthetic. Supplier results reproduce the profiles set in notebook 03 and show the method, not real suppliers.
- Proposed-policy results are formula estimates (normal demand and lead time), not results of running the new policy.
- 15 products sold for fewer than 6 months. Their policy is calculated but left out of the current-vs-proposed comparison, because it rests on too little data.
- Analysis stops at Sep 2017: from Oct 2017 every order line has one unit and volume drops by about 80% (a data change).

## Data source and licence

Constante, F., Silva, F., Pereira, A. (2019). *DataCo SMART SUPPLY CHAIN FOR BIG DATA ANALYSIS*. Mendeley Data, V5. https://doi.org/10.17632/8gx2fvg2k6.5 · Licence: CC BY 4.0.

All supplier, warehouse, purchase-order, delivery and stock-level data in this repository is synthetic and was generated for this project. Supplier names are placeholders (Supplier 01-06), not real companies.
