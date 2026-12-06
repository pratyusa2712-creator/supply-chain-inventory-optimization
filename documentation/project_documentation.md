# Project documentation

Supply Chain & Inventory Optimization | SQL, Excel, Power BI

## 1. Problem statement

A retailer selling sports, outdoor and apparel products to customers across the US and Puerto Rico needs to know:

- which products are at risk of stockouts, and which hold excess or slow-moving stock;
- which suppliers deliver late or short;
- how efficiently inventory moves (turnover, days of inventory);
- what safety stock and reorder point each product should have at each warehouse, and what to order now;
- whether inventory cost can be cut without raising stockout risk, and how sensitive that answer is to demand growth and supplier delays.

## 2. Data

### 2.1 Real data: DataCo Smart Supply Chain

Constante, F., Silva, F., Pereira, A. (2019). *DataCo SMART SUPPLY CHAIN FOR BIG DATA ANALYSIS*. Mendeley Data, V5, https://doi.org/10.17632/8gx2fvg2k6.5 (CC BY 4.0).

| Item | Value |
|---|---|
| Raw file | `DataCoSupplyChainDataset.csv`, 180,519 order lines, 53 columns, 65,752 orders, Jan 2015 - Jan 2018 |
| Valid orders | CANCELED (3,692 lines) and SUSPECTED_FRAUD (4,062 lines) excluded: they never shipped, so they are not demand |
| Analysis window | Jan 2015 - Sep 2017 (33 months) |
| In the window | 164,572 order lines, 54,854 orders, 12,296 customers, 100 products, 359,163 units, $29,463,744 net sales |

**Why the window ends in September 2017.** From October 2017 the data changes character. Every order line has exactly one unit (units per line fall from about 2.0 to 1.0), monthly units drop from about 10,000 to about 2,000, and the product range shrinks to 8-20 products that sold little before. Including those months would make demand look like it collapsed. The window keeps the period where the data behaves consistently.

**Unit cost.** DataCo has no cost column. Unit cost is estimated as (net sales - profit) / units sold over all valid orders, per product. The same formula is used in SQL, the notebooks, Excel and Power BI.

### 2.2 Synthetic data: procurement and stock layer

DataCo has no stock levels, suppliers, purchase orders, deliveries or warehouses. The brief allows a clearly labelled synthetic layer, so `notebooks/03_synthetic_procurement_data.ipynb` simulates one from the real demand (random seed 42, so the output is reproducible).

| Synthetic table | How it is built |
|---|---|
| `syn_warehouses` (3) | Puerto Rico DC (customers in Puerto Rico), US East DC (New England, Middle Atlantic, South Atlantic and East South Central states) and US West & Central DC (all other states). Each real order line goes to the warehouse serving its real customer's state, which gives 138,235 / 78,975 / 141,953 units. |
| `syn_suppliers` (6) | One per product department, each with a set reliability profile: quoted lead time, on-time probability, average delay when late, short-shipment probability. |
| `syn_purchase_orders` (4,269), `syn_deliveries` (4,245) | Created by the simulated current policy; 24 POs were still open on 2017-09-30. |
| `syn_inventory_daily` (178,677 rows) | One row per product x warehouse x day: opening stock, receipts, real demand, units filled, units lost, closing stock, units on order. |

**Why warehouses follow the customer's state, not DataCo's market field.** DataCo's `market` field rotates between regions in blocks of months while total volume stays flat. A warehouse assigned by market would therefore see its demand switch on and off, and any safety stock or turnover figure for it would describe that rotation, not inventory policy. The customer's state is stable: Puerto Rico takes 38.5% of units, the eastern states 22.0% and the rest of the US 39.5%, and each region's monthly demand varies by only 5-8% (CV). The same state rule is used in notebook 03 and in `vw_fact_sales` (`sql/12`).

**Simulated current policy (the baseline).**
- Reorder point = average daily demand of the last 90 days x quoted lead time, with no safety stock.
- Order quantity = 30 days of that demand.
- Each day the simulation receives deliveries, fills real demand from stock (demand that cannot be filled is lost, which counts as a stockout), then reorders if the inventory position is at or below the reorder point.

**Built-in checks (all pass).**
- Stock balances on every row: opening + received - filled = closing.
- Closing stock is never negative.
- Filled + lost = demand.
- Simulated demand equals real demand (359,163 units).
- No delivery exceeds its order or arrives before it.

**What this means for the results.** Everything built on this layer is labelled SIMULATED or ESTIMATE in SQL, Excel and Power BI. That covers stock, turnover, stockouts and supplier KPIs. Supplier results in particular reproduce the profiles set in the notebook: for example, Supplier 04 was given a 60% on-time probability and measures 60.7%. That shows the pipeline measures correctly; it is not evidence about any real supplier.

## 3. Architecture

### 3.1 SQL (MySQL 8)

| Script | Purpose |
|---|---|
| `00`-`03` | Create the database and a staging table (all text), check `local_infile`, import the CSV |
| `04` | Validate staging: row and order counts, distinct order-item IDs, missing IDs |
| `05` | Typed fact table `fact_order_items`. Duplicate and constant columns are checked, then dropped. Empty strings become NULL. Staging and clean table are reconciled on row count, net sales, profit and units, plus date checks. |
| `06` | `dim_product` (consistency checks, estimated unit cost, cost below price) and `dim_date` (recursive CTE); foreign keys |
| `07` | Views `vw_valid_order_items` and `vw_demand_window`; daily demand with a 7-day rolling average, weekly change with LAG, monthly LAG / LEAD with a 3-month rolling average, seasonal index, day of week, category ranking (RANK), demand classes (NTILE) |
| `08` | Load the synthetic tables with primary and foreign keys and reconciliation checks |
| `09` | `vw_po_performance` and `vw_inventory_value_daily`; supplier scorecard, monthly on-time trend, suppliers above the average delay (subquery in HAVING), turnover, DIO, stockouts, warehouse stock, slow-moving and excess stock |
| `10` | `inv_monthly_demand`, `inv_abc_xyz`, `inv_policy`: ABC/XYZ, safety stock, reorder point, EOQ, replenishment priority, and current vs proposed comparison |
| `11`, `12` | Views exported as CSV for Excel (`excel/source_data`) and Power BI (`powerbi/data`) |

### 3.2 Excel model (Excel 2019)

`excel/Supply_Chain_Inventory_Model.xlsx`. Its README sheet lists every sheet. The main sheets:
- **Assumptions:** service level, order cost, holding rate, and the what-if levers.
- **Demand_Summary:** units, revenue, CV and monthly trend per product.
- **ABC_XYZ:** classes and the ABC x XYZ matrix.
- **Supplier_Performance:** the supplier scorecard.
- **Safety_Stock_ROP:** the policy calculated per product x warehouse.
- **Replenishment_Tracker:** the same lines sorted by urgency.
- **Scenarios:** current policy vs five proposed scenarios.
- **Pivot_Analysis:** two PivotTables and a PivotChart.

Lookups use INDEX/MATCH because XLOOKUP is not available in Excel 2019. The workbook was checked against SQL with 19 automated comparisons, all matching.

### 3.3 Power BI

- **Star schema.** Dimensions: `dim_product`, `dim_date`, `dim_warehouse`, `dim_supplier`. Facts: `fact_sales` (real), `fact_inventory_daily`, `fact_purchase_orders` and `fact_policy` (synthetic / estimates). There are 14 relationships, including an inactive one on PO delivery date, used with USERELATIONSHIP for the on-time trend by delivery month.
- **What-if tables.** Demand growth (0-50%), supplier delay (0-15 days), service level (90 / 95 / 98 / 99%), and a comparison-metric table.
- **77 DAX measures** in display folders. They use CALCULATE, SUMX, AVERAGEX, DIVIDE, RELATED, SELECTEDVALUE, SWITCH, TOTALYTD, SAMEPERIODLASTYEAR and DATESINPERIOD.
- **Number formats.** Measures use dynamic format strings, so numbers show Western grouping (1,234,567) whatever the Windows locale.
- **Pages.** Four main pages, a Product Detail drillthrough and a Product Tooltip page. Conditional formatting covers priority colours, on-time colours and the matrix heat map.

## 4. Methods

### 4.1 ABC / XYZ (real demand)

- **Annual consumption value** = average monthly units x 12 x estimated unit cost. Products are ranked by value: A = the first 80% of cumulative value, B = the next 15%, C = the last 5%.
- **XYZ** uses the coefficient of variation of monthly demand, counting zero-sale months between a product's first and last sale: X < 0.5, Y 0.5-1.0, Z >= 1.0.
- Products with fewer than 6 months of sales are flagged as not having reliable history (15 products). Their class rests on a short period.

### 4.2 Replenishment policy (per product x warehouse, as of 2017-09-30)

| Symbol | Definition |
|---|---|
| d, sd_d | Average and standard deviation of daily demand over the last 180 days |
| LT, sd_LT | Supplier's average actual lead time and its standard deviation, from delivered POs |
| Safety stock | SS = z x sqrt(LT x sd_d² + d² x sd_LT²), z = 1.65 (95% cycle service level) |
| Reorder point | ROP = d x LT + SS |
| EOQ | sqrt(2 x annual demand x order cost / (holding rate x unit cost)); order cost $50, holding rate 20% a year |
| Inventory position | Stock on hand + units on order |
| Suggested order | Up to ROP + EOQ when the inventory position is at or below ROP |
| Priority | 1 Urgent (position at or below SS), 2 Reorder now (at or below ROP), 3 OK, 4 Above max (stock on hand above ROP + EOQ), 5 No recent demand with stock, 6 No recent demand, no stock |

**Current vs proposed comparison (239 of the 297 lines: demand in the last 180 days and 6+ months of sales history).** The 42 lines of the 15 short-history products are calculated and shown, but left out of the totals, because their estimate rests on one to five months of data. SQL (`10`, section 3e), the Excel Scenarios sheet and the Power BI page 4 cards all use this same scope.

| | Current (simulated) | Proposed (estimate) |
|---|---|---|
| Average inventory | Measured from the simulation, last 180 days | SS + EOQ / 2 |
| Fill rate | Measured: filled / demand units, last 180 days | 1 - (annual demand / EOQ) x sd of lead-time demand x G(z) / annual demand, with G(1.65) = 0.0206 (unit normal loss) |
| Annual cost | Holding (20% x average inventory value) + $50 x POs a year | Holding on SS + EOQ / 2 + $50 x annual demand / EOQ |

The proposed figures are formula estimates that assume normally distributed demand and lead time. They come from a model, not from a simulation of the new policy, so the current and proposed columns are measured in different ways.

### 4.3 What-if scenarios

Demand growth scales d and sd_d. Supplier delay adds days to LT. Service level changes z and G(z). Excel (Scenarios sheet) and Power BI (page 4 slicers) recalculate the policy for every line. Both give the same results for the scenarios that were cross-checked (for example base case: safety stock $239,253, proposed average inventory $525,461, 66 lines to order).

## 5. KPI definitions

| KPI | Formula | Data |
|---|---|---|
| Revenue, units sold | SUM(net sales), SUM(quantity) over valid orders in the window | Real |
| Inventory value | Closing stock x estimated unit cost on the last day in context | Simulated |
| Inventory turnover | Annualised COGS (filled units x unit cost x 365 / days) / average daily inventory value | Simulated |
| Days inventory outstanding | 365 / turnover | Simulated |
| Fill rate (availability) | Filled units / demand units | Simulated |
| Stockout frequency | Product x warehouse days with lost demand / all product x warehouse days | Simulated |
| Average supplier lead time | Average (delivery date - order date) of delivered POs | Simulated |
| On-time delivery rate | Delivered on or before the promised date / delivered POs | Simulated |
| Received vs ordered | Received units / ordered units of delivered POs | Simulated |
| Demand variability | Coefficient of variation of monthly demand | Real |
| Safety stock, reorder point, EOQ | Section 4.2 | Estimate |
| Slow-moving / dead stock | Stock value of lines with no demand in the last 180 days | Simulated |
| Excess stock | Stock value of lines with stock on hand above ROP + EOQ | Simulated |

## 6. Assumptions

- Valid demand = all order statuses except CANCELED and SUSPECTED_FRAUD.
- Unit cost = (net sales - profit) / units, per product, over all valid orders.
- Service level 95% (z = 1.65). Order cost $50 per PO. Holding cost 20% of unit cost a year. Policy demand period: the last 180 days.
- Warehouses are assigned by the real customer's state (section 2.2); suppliers by department (one each).
- Synthetic supplier profiles are listed in notebook 03 (quoted lead times of 7-28 days, on-time probabilities of 60-95%).

## 7. Limitations

- **The stock and supplier layer is synthetic.** Supplier rankings, stockouts, turnover and the current-policy baseline describe the simulation, not DataCo's operations. They show the method, not real performance.
- **Savings are estimates.** The proposed policy's inventory, cost and fill rate come from standard formulas, not from running the new policy. The next step would be to simulate the proposed policy with the same engine and the same demand.
- **Cost is approximated.** Estimated unit cost is derived from DataCo's profit field, whose cost basis is not documented, so absolute dollar values are indicative.
- **Product labels.** DataCo's department and category labels do not always match the product name (for example "Field & Stream Sportsman 16 Gun Fire Safe" sits under Fan Shop / Fishing, and "Perfect Fitness Perfect Rip Deck" under Apparel / Cleats). The labels are used as given.
- **Short history.** 15 products (42 lines) have fewer than 6 months of sales; their ABC/XYZ class and policy rest on little data, are flagged, and are left out of the current-vs-proposed comparison.
- **Launch stock.** The simulation stocks a new product at its first sale, so the 13 products launched in September 2017 hold $619K of the $1.13M closing stock, and the inventory trend jumps in the last month.
- **Data change after September 2017.** Analysis stops at 2017-09-30 for the reason given in 2.1.

## 8. Validation

- SQL reconciliation: staging vs clean table (rows and totals), date sanity checks, product consistency, foreign keys, synthetic-layer balance checks.
- Notebook 03 re-runs reproduce the synthetic CSVs byte for byte.
- Exported views match the CSVs used by Excel and Power BI row for row.
- Excel vs SQL: 19 automated checks, 0 mismatches; 0 formula errors.
- Power BI headline cards (revenue, units, inventory value, turnover, fill rate, stockouts, alerts, and the page 4 policy cards) match the SQL and Excel figures after the rebuild.
