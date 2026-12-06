# Findings and recommendations

Every figure below comes from the SQL scripts, the Excel model or the Power BI report in this repository. Each one is labelled:
- **REAL:** DataCo sales and demand.
- **SIMULATED:** the synthetic stock and supplier layer.
- **ESTIMATE:** policy formulas applied to simulated data.

No figure is a measured business saving.

## Summary

1. **Demand is steady and concentrated (REAL).** About 10,900 units a month with weak seasonality. 10 of 100 products make up 81.2% of annual consumption value.
2. **The current policy has no safety stock and fills 93.0% of demand (SIMULATED).** Availability is worst where it is cheapest to fix: B products 86.4% and C products 83.8%, against 94.2% for A products.
3. **A 95% service-level policy buys about 6 points of availability (ESTIMATE).** On the 239 lines with 6+ months of history, fill rate rises from 93.9% to 99.5% for 16% more average inventory ($452K -> $525K) and 8% more holding plus ordering cost ($149K -> $161K a year).
4. **The extra stock goes where availability is weakest.** A-product inventory stays flat ($351K -> $353K); B and C products get the increase.
5. **Supplier reliability is the main lever.** 71% of the required safety stock covers lead-time variability and 29% covers demand variability.
6. **Under stress** (demand +10% and suppliers 5 days later), safety-stock value rises from $239K to $277K and the number of lines needing an order from 66 to 100.

## 1. Demand (REAL)

| Finding | Evidence |
|---|---|
| Stable volume | 359,163 units over 33 months, about 10,900 a month |
| Weak seasonality | Calendar-month averages range from 10,256 (Feb) to 11,344 (Oct), -6% to +4% of the mean. Day-of-week demand is flat (50,740-52,031 units per weekday). |
| Revenue concentration by department | Fan Shop 49.9%, Apparel 21.3%, Golf 13.4%, Footwear 11.6%, Outdoors 2.9%, Fitness 0.8% of $29.46M |
| Revenue concentration by product | Top 5 products = 65% of revenue. The Field & Stream gun safe alone is $5.96M (20%). |
| ABC | A: 10 products, 81.2% of annual consumption value. B: 34 products, 13.9%. C: 56 products, 4.9%. |
| XYZ | 75 products X (CV < 0.5), 25 Y, none Z. Demand is predictable at the monthly level. |
| Product launches | 33 products first sold in Apr 2017 and 13 in Sep 2017. 15 products have fewer than 6 months of sales; their class and policy are flagged as unreliable. |
| Customer geography | Puerto Rico 38.5% of units, Northeast + Southeast US states 22.0%, the rest of the US 39.5%. Each region's monthly demand varies by only 5-8% (CV). The synthetic warehouses follow this split. |
| Data change | From Oct 2017 every order line has one unit and monthly volume drops by about 80%. Analysis stops at Sep 2017 so this is not read as a business collapse. |
| Market field | DataCo's market field rotates between regions in blocks of months while total volume stays flat. It is not used for warehouse assignment (see project documentation). |

## 2. Inventory under the current policy (SIMULATED)

The simulated current policy reorders at 90-day average demand x quoted lead time and orders 30 days of demand, with no safety stock. There are 297 product x warehouse lines across Puerto Rico DC, US East DC and US West & Central DC.

| KPI | Value |
|---|---|
| Fill rate | 93.0% (A products 94.2%, B 86.4%, C 83.8%); 25,105 of 359,163 units unfilled |
| Stockout frequency | 2.52% of product x warehouse days (4,504 of 178,677) |
| Inventory turnover / DIO | 20.8 turns a year / 17.6 days |
| Stock value on 2017-09-30 | $1.13M: US West & Central DC $0.49M, Puerto Rico DC $0.43M, US East DC $0.20M |
| Launch stock | $619K of the $1.13M sits in 13 products first sold in September 2017. The simulation stocks a new product at its first sale, so the inventory trend jumps in the last month. |
| Needing an order now | 75 lines: 12 below safety stock and 63 below reorder point. Suggested 3,671 units (about $384K). By warehouse: US East DC 32, US West & Central DC 23, Puerto Rico DC 20. |
| Above reorder point + EOQ | $387K across 22 lines |
| No demand in the last 180 days | $4K across 16 lines |
| Worst stockouts | O'Brien Men's Neoprene Life Vest in all three warehouses (2,351, 2,251 and 1,642 units lost); Nike Men's Free 5.0+ Running Shoe in Puerto Rico DC (1,262) |

## 3. Suppliers (SIMULATED: these reproduce the profiles set in notebook 03)

| Supplier | Country | Quoted LT | POs | On time | Avg LT | LT std dev | Avg delay when late | Short shipments | Share of PO value |
|---|---|---|---|---|---|---|---|---|---|
| Supplier 01 | USA | 14 | 197 | 91.7% | 13.4 | 1.46 | 3.2 | 7 | 22.8% |
| Supplier 02 | Mexico | 21 | 602 | 71.3% | 22.1 | 3.52 | 6.2 | 44 | 11.4% |
| Supplier 03 | China | 10 | 561 | 87.1% | 9.6 | 1.92 | 3.9 | 32 | 14.2% |
| Supplier 04 | Vietnam | 28 | 441 | 60.7% | 31.0 | 5.43 | 9.3 | 59 | 48.4% |
| Supplier 05 | India | 7 | 489 | 95.5% | 6.1 | 1.07 | 2.2 | 0 | 0.6% |
| Supplier 06 | Germany | 18 | 1,979 | 80.6% | 18.2 | 2.69 | 5.2 | 164 | 2.4% |

In total: 4,269 POs, 80.4% on time, 833 late, average lead time 17.3 days, 98.4% of ordered units received.

The measured on-time rates match the probabilities set in the simulation (for example Supplier 04: set 60%, measured 60.7%). This validates the KPI logic; it is not a finding about real suppliers. The pattern it demonstrates is the one a buyer would look for first: the least reliable supplier (Supplier 04) carries the most spend (48.4%) and the longest, most variable lead time.

## 4. Proposed policy (ESTIMATE)

Safety stock = z x sqrt(LT x sd_d² + d² x sd_LT²), reorder point = d x LT + SS, order quantity = EOQ. Settings: 95% service, $50 per order, 20% holding cost a year. The comparison covers the **239 lines with demand in the last 180 days and 6+ months of sales history**.

| Scenario | Safety stock value | Avg inventory value | Holding + ordering cost / yr | Est. fill rate | Lines to order now |
|---|---|---|---|---|---|
| Current policy (simulated) | - | $451,788 | $148,691 | 93.9% | - |
| Proposed, base | $239,253 | $525,461 | $160,767 | 99.5% | 66 |
| Demand +10% | $263,209 | $563,031 | $171,064 | 99.5% | 75 |
| Demand +20% | $285,003 | $598,074 | $180,688 | 99.4% | 87 |
| Supplier delay +5 days | $252,749 | $538,957 | $163,467 | 99.5% | 84 |
| Demand +10% and delay +5 days | $276,782 | $576,603 | $173,779 | 99.4% | 100 |

| ABC class | Lines | Current avg inventory | Proposed avg inventory | Current cost / yr | Proposed cost / yr |
|---|---|---|---|---|---|
| A | 27 | about $351K | $353K | about $85K | $104K |
| B | 66 | about $57K | $107K | about $36K | $35K |
| C | 146 | about $44K | $66K | about $28K | $22K |

(Current figures by class are from SQL, rounded; the totals above come from Excel and Power BI.)

- **A products.** Similar stock, higher cost: EOQ orders them in smaller, more frequent lots than the current 30-day orders.
- **B and C products.** More stock (safety stock where there was none) and lower ordering cost.
- **Safety stock drivers.** 71% of safety stock covers lead-time variability and 29% covers demand variability.

**Not compared: short-history products.** 42 lines of 15 products with fewer than 6 months of sales held an average of about $662K under the current policy, against a formula estimate of $263K. The estimate rests on one to five months of data, so it is not used as a saving. Those lines are flagged "6+ months = No" on page 4 and in Excel.

**How to read this.** The current column is measured from the simulation. The proposed column comes from standard formulas that assume normal demand and lead times. The trade-off (about 6 points of fill rate for about 16% more inventory) is an estimate until the proposed policy is simulated on the same demand.

## 5. Recommendations

| # | Recommendation | Based on |
|---|---|---|
| 1 | Add safety stock to the replenishment rule. Expect about 6 points more availability for about 16% more inventory, with most of the extra stock on B and C products, which fail most often today (86% and 84% fill). | Sections 2 and 4 (ESTIMATE) |
| 2 | Treat lead-time reliability as the first lever: it drives 71% of safety stock. Track on-time rate and lead-time variability monthly, and size safety stock with measured lead times, not quoted ones. Where the least reliable supplier carries the most spend, agree a firm lead time or qualify a second source. | Sections 3 and 4 |
| 3 | Place the 12 urgent orders first, then the 63 reorder-now lines (3,671 units in total, mostly US East DC and US West & Central DC). | Page 4 / Replenishment_Tracker |
| 4 | Hold reorders on the 22 lines above reorder point + EOQ ($387K) until they run down. | Section 2 (SIMULATED) |
| 5 | Set launch stock for new products from a forecast, not their first days of sales: 13 September launches already hold $619K. Review the 15 short-history products by hand until they have 6 months of data. | Sections 1-2 |
| 6 | Before acting for real: replace the synthetic layer with actual stock and PO data, simulate the proposed policy on the same demand, and test 90 / 98 / 99% service levels against the cost of lost sales. | Limitations |

## 6. Limitations

- Stock, supplier, PO and warehouse data are synthetic. Results show the method and its outputs, not DataCo's real operations.
- Policy gains are formula estimates, not results of running the new policy.
- Warehouses are assigned by the real customer's state; the three warehouses themselves are invented.
- Unit cost is estimated from DataCo's profit field; dollar values are indicative.
