# Resume bullets and talking points

## Project title

**Supply Chain & Inventory Optimization | SQL, Excel, Power BI**

## Resume bullets (pick 3-4)

- Built a MySQL star-schema database from **180,519 real DataCo order lines**, with staging-to-clean reconciliation, primary/foreign keys, views, CTEs and window functions (LAG, LEAD, RANK, NTILE, rolling averages) to analyse 33 months of demand across 100 products.
- Classified products with **ABC/XYZ analysis**: 10 products drove 81.2% of annual consumption value, and 75% of products had steady demand (CV < 0.5).
- Designed a clearly labelled **synthetic procurement layer** (6 suppliers, 3 warehouses assigned by real customer state, 4,269 purchase orders, 179K daily stock records) simulated from real demand. Used it to measure fill rate (93.0%), stockout frequency (2.52%), inventory turnover (20.8) and supplier on-time delivery (61-96%).
- Calculated **safety stock, reorder point and EOQ for 297 product x warehouse lines** in SQL and Excel. Estimated that a 95% service-level policy would raise fill rate from 93.9% to 99.5% for 16% more inventory on the 239 lines with reliable history, and showed that 71% of safety stock is driven by supplier lead-time variability (an estimate on simulated data, not a measured result).
- Developed a **4-page interactive Power BI dashboard** with 77 DAX measures (CALCULATE, SUMX, DIVIDE, time intelligence), what-if parameters for demand growth, supplier delay and service level, drillthrough, report-page tooltips and conditional formatting.
- Built an **Excel replenishment model** with a scenario sheet (demand +10/20%, supplier delay +5 days), a priority tracker, PivotTables and a PivotChart, cross-checked against SQL (19 automated checks, 0 mismatches).

## Short version (one line)

Built an end-to-end inventory optimization project (MySQL, Excel, Power BI) on 180K real order lines: ABC/XYZ classification, safety stock / reorder point / EOQ for 297 product-warehouse lines, and a 4-page Power BI dashboard with what-if analysis.

## Keywords

SQL, MySQL, CTEs, window functions, views, data validation, data modelling, star schema, Excel, SUMIFS, INDEX/MATCH, PivotTables, scenario analysis, Power BI, Power Query, DAX, time intelligence, drillthrough, inventory optimization, ABC analysis, XYZ analysis, safety stock, reorder point, EOQ, inventory turnover, fill rate, supplier performance, KPI reporting

## Interview talking points

- **Why a synthetic layer?** DataCo has real sales but no stock, supplier or PO data. Rather than invent "findings", I simulated a procurement layer from the real daily demand, labelled it everywhere, and validated it (stock balances, demand totals). Supplier results reproduce the profiles I set, which proves the KPI logic is correct.
- **Why stop at September 2017?** From October 2017 every order has one unit and volume falls by about 80%, so it is a data change, not a business collapse.
- **What would you do with real data?** Replace the synthetic layer, simulate the proposed policy on the same demand to confirm the estimate, and compare service levels against the cost of lost sales.
- **Something unexpected?** DataCo's market field rotates between regions in blocks of months while total volume stays flat. My first version assigned warehouses by market, so each warehouse's demand switched on and off and its stock results described the rotation, not the policy. I rebuilt the synthetic layer to assign warehouses by the real customer's state, whose demand is steady (5-8% monthly CV), and re-ran SQL, Excel and Power BI.
- **Is the proposed policy a saving?** Not in total: it buys about 6 points of availability for about 16% more inventory. A-product stock stays flat because EOQ orders them in smaller lots than the current 30-day orders; the extra stock goes to B and C products, which fail most often today (86% and 84% fill). I left 15 short-history products out of the comparison because one to five months of data would have produced a misleading saving.
- **Hardest technical problem?** Making number formats locale-proof: Windows regional settings showed Indian digit grouping. I fixed it with conditional formats in Excel and dynamic format strings in DAX, without changing system settings.
