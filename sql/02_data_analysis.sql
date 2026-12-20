/* ===========================================================================
   SUPERSTORE SALES ANALYSIS - BUSINESS QUESTIONS (MySQL)
   Database: sales_transaction | Table: sales_clean (18,000 rows)

   NET SALES DEFINITION (used in every question unless stated otherwise):
       Return_Flag = 'No'
       AND Order_Status IN ('Completed', 'Processing', 'Shipped')

   EXCEPTIONS TO THE NET SALES FILTER:
       Q1 (1.0, 1.4)  : gross sales, to compare against net sales
       Q11            : all rows, no filter (inventory)
       Q14, Q15 (15.1): returned rows only
                        (Return_Flag = 'Yes' AND Order_Status = 'Returned')
       15.2           : net sales rows at 0% discount only

   CONTENTS
       1  How do sales change over time?
       2  Total sales per month
       3  Which products and categories perform best?
       4  Which regions generate the most revenue?
       5  How do discounts affect profit?
       6  Which sales channels perform best?
       7  What are the most profitable products?
       8  Are there seasonal sales patterns?
       9  Which products are underperforming?
       10 Which customer has the highest purchase amount?
       11 What are the inventory levels of the products?
       12 Which payment method is used most frequently?
       13 Which sales representative has the highest CSAT?
       14 Which product has the highest number of returns?
       15 How much profit is lost on returned items?
   =========================================================================== */

USE sales_transaction;


/* ===========================================================================
   1. HOW DO SALES CHANGE OVER TIME?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 1.0 Checks used to decide the definition of sales
-- Structure: SUM / COUNT + GROUP BY (no net sales filter)
-- ---------------------------------------------------------------------------

-- 1.0a Total sales per year (all rows)
SELECT Order_Year, SUM(Sales_Amount) AS total_sales
FROM sales_clean
GROUP BY Order_Year
ORDER BY Order_Year ASC;

-- 1.0b Sales per year excluding cancelled orders
SELECT Order_Year, SUM(Sales_Amount) AS sales_excl_cancelled
FROM sales_clean
WHERE NOT Order_Status = 'Cancelled'
GROUP BY Order_Year
ORDER BY Order_Year ASC;

-- 1.0c Total sales, all years
SELECT SUM(Sales_Amount) AS total_sales
FROM sales_clean;

-- 1.0d Total sales excluding cancelled orders, all years
SELECT SUM(Sales_Amount) AS sales_excl_cancelled
FROM sales_clean
WHERE NOT Order_Status = 'Cancelled';

-- 1.0e How many rows each Order_Status has, by Return_Flag (Yes / No)
SELECT Order_Status, Return_Flag, COUNT(*) AS row_count
FROM sales_clean
GROUP BY Order_Status, Return_Flag;

-- 1.0f Do those Order_Status / Return_Flag groups have sales?
SELECT Order_Status, Return_Flag, COUNT(*) AS row_count,
       SUM(Sales_Amount) AS total_sales
FROM sales_clean
GROUP BY Order_Status, Return_Flag;

-- 1.0g How many of those 9 groups have a filled Return_Reason?
SELECT Order_Status, Return_Flag, Return_Reason, COUNT(*) AS row_count
FROM sales_clean
GROUP BY Order_Status, Return_Flag, Return_Reason;

-- ---------------------------------------------------------------------------
-- 1.1 Net sales total (one number)
-- Structure: SUM + WHERE (net sales filter)
-- ---------------------------------------------------------------------------
SELECT SUM(Sales_Amount) AS net_sales
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped');

-- ---------------------------------------------------------------------------
-- 1.2 Net sales per year
-- Structure: SUM + WHERE + GROUP BY year + ORDER BY year
-- ---------------------------------------------------------------------------
SELECT Order_Year, SUM(Sales_Amount) AS net_sales
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Order_Year
ORDER BY Order_Year ASC;

-- INSIGHTS 1.2
--   * Year 2025 has the highest net sales (1.98M), followed by 2022 (1.74M).
--   * Year 2024 has the lowest net sales (1.62M).

-- ---------------------------------------------------------------------------
-- 1.3 Year-over-year change
-- Structure: CTE (yearly net sales) + LAG() window function + NULLIF guard
-- ---------------------------------------------------------------------------
WITH yearly AS (
    SELECT Order_Year, SUM(Sales_Amount) AS net_sales
    FROM sales_clean
    WHERE Return_Flag = 'No'
      AND Order_Status IN ('Completed', 'Processing', 'Shipped')
    GROUP BY Order_Year
)
SELECT Order_Year,
       net_sales,
       LAG(net_sales) OVER (ORDER BY Order_Year) AS previous_year_sales,
       net_sales - LAG(net_sales) OVER (ORDER BY Order_Year) AS dollar_change,
       ROUND(
           (net_sales - LAG(net_sales) OVER (ORDER BY Order_Year))
           / NULLIF(LAG(net_sales) OVER (ORDER BY Order_Year), 0) * 100, 2
       ) AS percentage_change
FROM yearly;

-- INSIGHTS 1.3
--   * Net sales dropped 2.86% in 2023 compared with 2022.
--   * The decline became bigger in 2024 (-4.06%).
--   * In 2025 net sales increased strongly by 22.33%.

-- ---------------------------------------------------------------------------
-- 1.4 How much is lost to cancellations and returns each year?
-- Structure: CTE + CASE inside SUM (gross vs net side by side)
-- ---------------------------------------------------------------------------
WITH yearly AS (
    SELECT Order_Year,
           SUM(Sales_Amount) AS gross_sales,
           SUM(CASE WHEN Return_Flag = 'No'
                     AND Order_Status IN ('Completed', 'Processing', 'Shipped')
                    THEN Sales_Amount ELSE 0 END) AS net_sales
    FROM sales_clean
    GROUP BY Order_Year
)
SELECT Order_Year, gross_sales, net_sales,
       (gross_sales - net_sales) AS lost_sales,
       ROUND((gross_sales - net_sales) / gross_sales * 100, 2) AS percentage_lost
FROM yearly
ORDER BY Order_Year;

-- INSIGHTS 1.4
--   * 2023 has the highest lost sales (334.95K, 16.57% of gross sales).
--   * 2025 is second (319.56K, 13.90%) and 2024 is third (287.22K, 15.07%).
--   * 2022 has the lowest lost sales (272.87K, 13.58%).
--   * 2025 has the highest gross sales (2,298,994.06) even though it lost the second-most.

-- LIMITATIONS (Q1)
--   not provided

-- RECOMMENDATIONS (Q1)
--   * Review the sales of the products in 2023 and 2024.


/* ===========================================================================
   2. TOTAL SALES PER MONTH
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 2.0 Net sales per month (year-month label)
-- Structure: DATE_FORMAT + SUM + GROUP BY month label
-- ---------------------------------------------------------------------------
SELECT DATE_FORMAT(Order_Date, '%Y-%m') AS order_month,
       SUM(Sales_Amount) AS net_sales
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY order_month
ORDER BY order_month;

-- ---------------------------------------------------------------------------
-- 2.1 Net sales per month, grouped by month number across all years
-- Structure: MONTH() / MONTHNAME() / YEAR() + SUM + GROUP BY month, then year
-- ---------------------------------------------------------------------------
SELECT MONTH(Order_Date)     AS month_number,
       MONTHNAME(Order_Date) AS month_name,
       YEAR(Order_Date)      AS sales_year,
       SUM(Sales_Amount)     AS net_sales
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY month_number, month_name, sales_year
ORDER BY month_number, sales_year;

-- INSIGHTS 2.1
--   * December has the highest net sales in 2023 (213K) and 2025 (225K).
--   * October has the highest in 2022 (202K) and November in 2024 (198K).
--   * There is no steady month-to-month trend within a year: sales rise in one
--     month and fall in the next (the year-end peak is shown in Q8).
--   * November net sales increased every year from 2022 to 2025.

-- ---------------------------------------------------------------------------
-- 2.2 Month-by-month change
-- Structure: CTE (monthly net sales) + LAG() + NULLIF guard
-- ---------------------------------------------------------------------------
WITH monthly AS (
    SELECT DATE_FORMAT(Order_Date, '%Y-%m') AS order_month,
           SUM(Sales_Amount) AS net_sales
    FROM sales_clean
    WHERE Return_Flag = 'No'
      AND Order_Status IN ('Completed', 'Processing', 'Shipped')
    GROUP BY order_month
)
SELECT order_month,
       net_sales,
       LAG(net_sales) OVER (ORDER BY order_month) AS previous_month_sales,
       net_sales - LAG(net_sales) OVER (ORDER BY order_month) AS dollar_change,
       ROUND(
           (net_sales - LAG(net_sales) OVER (ORDER BY order_month))
           / NULLIF(LAG(net_sales) OVER (ORDER BY order_month), 0) * 100, 2
       ) AS percentage_change
FROM monthly;

-- INSIGHTS 2.2
--   * The largest drop in net sales is January 2024 (-105,372.74, or -49.35%).
--   * The highest rise is October (+77,624.89, or +62.33%).
--   * Sales increase through October, November and December. Year-end peaks:
--     October 2022 (202K), December 2023 (213.5K), November 2024 (198K),
--     December 2025 (225K).

-- LIMITATIONS (Q2)
--   not provided

-- RECOMMENDATIONS (Q2)
--   not provided


/* ===========================================================================
   3. WHICH PRODUCTS AND CATEGORIES PERFORM BEST?
   Measures:
     net sales     - which category brings in the most money
     net profit    - which category leaves the most money after costs
     profit margin - which category keeps the most from each dollar of sales
     units sold    - which category sells the most items
     sales share   - each category's share of total net sales
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 3.1 Category performance: net sales, net profit, margin, units, shares
-- Structure: SUM + GROUP BY category + SUM(SUM()) OVER () for shares of total
-- ---------------------------------------------------------------------------
SELECT Product_Category,
       SUM(Sales_Amount) AS net_sales,
       SUM(Profit) AS net_profit,
       ROUND(SUM(Profit) / SUM(Sales_Amount) * 100, 2) AS profit_margin_pct,
       SUM(Quantity) AS units_sold,
       ROUND((SUM(Sales_Amount) / SUM(SUM(Sales_Amount)) OVER ()) * 100, 2) AS net_sales_share_pct,
       ROUND((SUM(Profit) / SUM(SUM(Profit)) OVER ()) * 100, 2) AS total_profit_pct
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Product_Category
ORDER BY net_sales DESC;

-- INSIGHTS 3.1
--   1. Electronics is the main revenue driver. It has the highest net sales
--      (4,184,208.97), net profit (807,657.00) and units sold (15,326), and
--      brings in 59.60% of all net sales.
--   2. Appliances keeps the most from each dollar (22.06% margin). Electronics
--      and Office Supplies are almost tied at the bottom (19.30% and 19.36%).
--   3. Electronics brings in 59.60% of sales but only 57.69% of profit.
--      Furniture (25.65% of profit vs 24.22% of sales) and Appliances (7.76% vs
--      7.01%) earn a larger share of profit than of sales, so they are more
--      efficient per dollar sold.
--   4. Office Supplies is third in net sales but second in units sold. It sells
--      many items at a low value (about 74 net sales per unit, compared with
--      about 273 for Electronics).
--   Business meaning: the business depends heavily on Electronics, so a drop in
--   Electronics sales would hit total sales and profit more than a drop in any
--   other category.

-- ---------------------------------------------------------------------------
-- 3.2 Top 3 products per category by net sales, with their profit rank
-- Structure: CTE + RANK() OVER (PARTITION BY category) x2 + filter on rank
-- ---------------------------------------------------------------------------
WITH RankedProducts AS (
    SELECT Product_ID, Product_Category, Product_Name,
           SUM(Sales_Amount) AS net_sales,
           SUM(Profit) AS net_profit,
           ROUND(SUM(Profit) / SUM(Sales_Amount) * 100, 2) AS profit_margin_pct,
           SUM(Quantity) AS units_sold,
           RANK() OVER (PARTITION BY Product_Category ORDER BY SUM(Sales_Amount) DESC) AS sales_rank,
           RANK() OVER (PARTITION BY Product_Category ORDER BY SUM(Profit) DESC) AS profit_rank
    FROM sales_clean
    WHERE Return_Flag = 'No'
      AND Order_Status IN ('Completed', 'Processing', 'Shipped')
    GROUP BY Product_Category, Product_Name, Product_ID
)
SELECT Product_ID, Product_Category, Product_Name,
       net_sales, net_profit, profit_margin_pct, units_sold,
       sales_rank, profit_rank
FROM RankedProducts
WHERE sales_rank <= 3
ORDER BY Product_Category, sales_rank;

-- INSIGHTS 3.2
--   1. Electronics is led by two laptops. ProBook 16 Laptop (1,177,098.67) and
--      AeroBook 14 Laptop (1,157,657.14) are almost tied in sales, and together
--      they make up about 33.26% of all net sales. ProBook earns the better
--      margin (18.63% vs 16.90%), so it is the stronger of the two.
--   2. In Appliances, Air Purifier leads with 206,093.11, about 1.5 times
--      Coffee Machine (140,229.13). In Furniture, Standing Desk (497,860.30)
--      leads Meeting Table (466,226.61) by a smaller gap.
--   3. Sales rank and profit rank do not always match, and margin explains why.
--      Office Chair Pro is third in Furniture sales but second in profit,
--      because its margin (21.89%) is higher than Meeting Table's (15.51%).
--      Meeting Table is second in sales but third in profit.
--   4. High margin does not guarantee a high rank. Presentation Kit has the
--      highest margin of all 12 products (28.46%), but its sales (85,691.26)
--      are small, so it only ranks third in Office Supplies. Portable Heater
--      (23.46% margin) is third in Appliances sales but fourth in profit.

-- ---------------------------------------------------------------------------
-- 3.3 Appliances only: units, average inventory, net sales, profit, margin,
--     profit per unit for each product
-- Structure: WHERE category + net filter, SUM / AVG + GROUP BY product
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       SUM(Quantity)                                   AS total_units_sold,
       ROUND(AVG(Inventory_Level), 1)                  AS avg_inventory_level,
       SUM(Sales_Amount)                               AS net_sales,
       SUM(Profit)                                     AS net_profit,
       ROUND(SUM(Profit) / SUM(Sales_Amount) * 100, 2) AS profit_margin_pct,
       ROUND(SUM(Profit) / SUM(Quantity), 2)           AS profit_per_unit
FROM sales_clean
WHERE Product_Category = 'Appliances'
  AND Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Product_Name
ORDER BY total_units_sold DESC;

-- INSIGHTS 3.3
--   1. Desk Fan is the volume leader in Appliances. It sells the most units
--      (1,110, about 34% of all Appliances units) and has the best profit
--      margin (27.15%).
--   2. Even so, Desk Fan has the lowest net sales (71,276.53) and only the
--      third-highest net profit (19,350.20). It is a low-priced item, so each
--      unit earns only about 17.43 in profit.
--   3. Air Purifier is the main money maker. It sells fewer units (684) but
--      brings in 206,093.11 in net sales (about 42% of Appliances) and
--      44,404.02 in profit (about 41%). Each unit earns about 64.92 in profit.
--   4. Average inventory level is about 69 to 72 for every product, so there is
--      no clear difference in stock between the products.

-- LIMITATIONS (Q3)
--   * 3.2 shows only the top 3 by sales per category. Portable Heater's profit
--     rank of 4 means a product not shown here earns more profit than it does.
--   * Inventory_Level is a snapshot taken with each transaction, not the
--     current stock, so it cannot be used to decide on stock levels.

-- RECOMMENDATIONS (Q3)
--   a. Promote Desk Fan online to grow volume. It has the best margin, but
--      expect a modest profit gain, because each sale earns little. Idea to
--      test: pair it with a higher-value Appliances item.
--   b. Protect the Air Purifier, because it drives most of Appliances profit.
--   c. Do not change stock levels based on this data. Use real current
--      inventory data for that decision.


/* ===========================================================================
   4. WHICH REGIONS GENERATE THE MOST REVENUE?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 4.1 Net sales of each region per year (2022 to 2025) and in total
-- Structure: CASE inside SUM (one column per year) + GROUP BY region
-- ---------------------------------------------------------------------------
SELECT Region,
       ROUND(SUM(CASE WHEN YEAR(Order_Date) = 2022 THEN Sales_Amount END), 2) AS net_sales_2022,
       ROUND(SUM(CASE WHEN YEAR(Order_Date) = 2023 THEN Sales_Amount END), 2) AS net_sales_2023,
       ROUND(SUM(CASE WHEN YEAR(Order_Date) = 2024 THEN Sales_Amount END), 2) AS net_sales_2024,
       ROUND(SUM(CASE WHEN YEAR(Order_Date) = 2025 THEN Sales_Amount END), 2) AS net_sales_2025,
       ROUND(SUM(Sales_Amount), 2) AS total_net_sales
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Region
ORDER BY total_net_sales DESC;

-- INSIGHTS 4.1
--   1. England generates the most net sales (1,130,690.98, about 16% of the
--      total) and ranks first in every year. West (855,492.75) and Northeast
--      (841,425.81) follow. The top 3 regions make up about 40% of all net sales.
--   2. England's lead needs context: it is the only region with two stores
--      (London City and Manchester North). Per store, England averages about
--      565,345, which is lower than West and Northeast, which each have one store.
--   3. Ile-de-France grew the most from 2022 to 2025 (+49.5%), followed by
--      Bavaria (+35.6%) and Midwest (+32.9%). Ontario is the only region that
--      fell every year, from 161,913.28 to 131,485.27 (-18.8%).
--   4. 2025 was the best year for 9 of the 11 regions. The exceptions are
--      England and Ontario, whose best year was 2022.
--   5. 2024 was the lowest year for most regions.
--   6. North Rhine-Westphalia has the lowest net sales (317,998.26, about 4.5%
--      of the total).

-- ---------------------------------------------------------------------------
-- 4.2 Number of stores per region, to compare revenue fairly
-- Structure: COUNT(DISTINCT) + SUM + GROUP BY region
-- ---------------------------------------------------------------------------
SELECT Region,
       COUNT(DISTINCT Store_ID) AS region_store_id,
       SUM(Sales_Amount) AS region_revenue
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Region
ORDER BY region_store_id, region_revenue DESC;

-- INSIGHTS 4.2
--   * England has the highest net sales from 2022 to 2025, but it has two
--     stores and every other region has one. When its total is divided by two,
--     England is no longer the highest.
--   * North Rhine-Westphalia has the lowest revenue from 2022 to 2025.

-- LIMITATIONS (Q4)
--   * Region totals are not a fair comparison, because England has two stores
--     and every other region has one.

-- RECOMMENDATIONS (Q4)
--   * Look into why Ontario keeps declining.
--   * Compare stores fairly by net sales per store, not by region total.


/* ===========================================================================
   5. HOW DO DISCOUNTS AFFECT PROFIT?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 5.1 How much profit is lost on a single item when it is discounted?
-- Problem: for each product, how much less profit do we make on one item when
--          it is sold with a discount?
-- Structure: SUM(Unit_Price * Quantity) = full-price revenue; compare "full-price
--            profit per item" with "actual profit per item"; GROUP BY product
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       SUM(Quantity) AS units_sold,
       ROUND((SUM(Unit_Price * Quantity) - SUM(Cost_Amount)) / SUM(Quantity), 2)
           AS full_price_profit_per_item,
       ROUND(SUM(Profit) / SUM(Quantity), 2)
           AS discounted_profit_per_item,
       ROUND((SUM(Unit_Price * Quantity) - SUM(Cost_Amount)) / SUM(Quantity)
             - SUM(Profit) / SUM(Quantity), 2)
           AS profit_lost_per_item,
       ROUND(100.0 * (SUM(Unit_Price * Quantity) - SUM(Cost_Amount) - SUM(Profit))
             / (SUM(Unit_Price * Quantity) - SUM(Cost_Amount)), 2)
           AS profit_lost_percentage
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Product_Name
ORDER BY profit_lost_per_item DESC;

-- INSIGHTS 5.1
--   * Discounts cost the business about 475.7K in profit, or 25.4% of the profit
--     it would have earned at full price (net sales only).
--   * ProBook 16 Laptop loses the most per item: 87.48 per item, which is 27.94%
--     of its full-price profit of 313.10. Meeting Table (57.92) and AeroBook 14
--     Laptop (55.75) follow.
--   * By percentage, the biggest loser is Copy Paper Box (37.21%), even though it
--     loses only 2.96 per item. A cheap product can lose a large share of its profit.
--   * Premium Pens lose the smallest share (15.22%).
--   * Expensive products lose the most money per item. Cheap products can lose
--     the most in percentage.

-- ---------------------------------------------------------------------------
-- 5.2 Full-price sales vs discounted sales for the same product
-- Problem: for each product, split its sales into sales at full price (no
--          discount) and sales with a discount, then compare them.
-- Structure: CASE inside SUM / ROUND (conditional aggregation), GROUP BY product
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       SUM(CASE WHEN Discount_Percentage = 0 THEN 1 ELSE 0 END) AS full_price_orders,
       SUM(CASE WHEN Discount_Percentage > 0 THEN 1 ELSE 0 END) AS discounted_orders,
       ROUND(SUM(CASE WHEN Discount_Percentage = 0 THEN Sales_Amount ELSE 0 END), 2) AS full_price_sales,
       ROUND(SUM(CASE WHEN Discount_Percentage > 0 THEN Sales_Amount ELSE 0 END), 2) AS discounted_sales,
       ROUND(100.0 * SUM(CASE WHEN Discount_Percentage = 0 THEN Profit ELSE 0 END)
             / SUM(CASE WHEN Discount_Percentage = 0 THEN Sales_Amount ELSE 0 END), 2)
           AS full_price_margin_percentage,
       ROUND(100.0 * SUM(CASE WHEN Discount_Percentage > 0 THEN Profit ELSE 0 END)
             / SUM(CASE WHEN Discount_Percentage > 0 THEN Sales_Amount ELSE 0 END), 2)
           AS discount_margin_percentage
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Product_Name
ORDER BY SUM(Sales_Amount) DESC;

-- INSIGHTS 5.2
--   * 57.6% of the transactions (8,790 of 15,260) carry a discount, and they
--     bring 55.4% of net sales.
--   * But the discounted sales give only 43.9% of the profit, while full-price
--     sales (44.6% of sales) give 56.1% of the profit.
--   * All 28 products earn a lower margin when discounted, by 6.9 to 11.0
--     percentage points. Example: ProBook 16 Laptop has a margin of 24.10% at
--     full price and 14.38% when discounted.
--   * Cost is about 75% of the full price in both groups, so the lower margin
--     comes from the price cut itself and not from higher costs.
--   * Discounts are very common, and each discounted sale earns less profit
--     per dollar.

-- ---------------------------------------------------------------------------
-- 5.3 Sales volume by year and discount percentage
-- Problem: how many items do we sell at each discount level, year by year? Do
--          bigger discounts bring bigger orders, and what do they do to profit?
-- Structure: GROUP BY year + discount; COUNT / SUM / AVG + margin per group
-- ---------------------------------------------------------------------------
SELECT Order_Year,
       Discount_Percentage,
       COUNT(*)                                          AS Transactions,
       SUM(Quantity)                                     AS total_units,
       ROUND(AVG(Quantity), 2)                           AS avg_units_per_transaction,
       ROUND(SUM(Sales_Amount), 2)                       AS net_sales,
       ROUND(100.0 * SUM(Profit) / SUM(Sales_Amount), 2) AS margin_percentage
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Order_Year, Discount_Percentage
ORDER BY Order_Year, Discount_Percentage;

-- INSIGHTS 5.3
--   * Units per transaction do not rise as the discount rises. Across the four
--     years they stay between about 2.0 and 2.2 units (levels 0% to 25%), and
--     the direction changes from year to year. For example, 2022 shows 2.06
--     units at 5% and 2.22 at 20%, while 2025 shows 2.19 at 5% and 2.07 at 20%.
--   * With all years combined, the average stays flat: 2.13 units at 0% and
--     2.11 at 25%.
--   * The 30% discount has only 7 transactions in total, so it is too small to
--     draw a conclusion from.
--   * The margin, on the other hand, falls steadily as the discount rises, in
--     every year: about 25% at 0%, 17% at 10%, 6% at 20%, and about 0% at 25%.
--   * Discounts give a clear loss of profit per sale but no clear gain in order size.

-- LIMITATIONS (Q5)
--   * This data shows order size only. It cannot show whether discounts bring
--     in more customers or orders.
--   * The same product is sold at different unit prices even at 0% discount
--     (see 15.2), so differences between discount levels cannot be explained
--     by discounts alone.

-- RECOMMENDATIONS (Q5)
--   1. Review discounts of 20% and above first. At 20% the margin is about 6%,
--      and at 25% it is about 0%, so each sale earns almost no profit.
--   2. A discount needs to bring extra volume to pay for itself. For example, a
--      10% discount needs about 65% more units to earn the same total profit as
--      full price, and a 20% discount needs about 5 times the units. The data
--      shows no such increase in units per transaction.
--   3. Keep small discounts (5% to 10%) only if the business can show they bring
--      in more customers.
--   4. Track the margin per discount level (monthly) and set a minimum margin
--      that a discount must not go below.
--   5. Further analysis (not tested here): whether big discounts to top
--      customers pay off. This would need customer-level data.
--   6. From 5.2: give a discount only when there is a clear reason for it.


/* ===========================================================================
   6. WHICH SALES CHANNELS PERFORM BEST?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 6.1 Net sales and net profit per sales channel
-- Structure: SUM x2 + GROUP BY channel + ORDER BY net sales
-- ---------------------------------------------------------------------------
SELECT Sales_Channel,
       SUM(Sales_Amount) AS net_sales,
       SUM(Profit) AS net_profit
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Sales_Channel
ORDER BY net_sales DESC;

-- INSIGHTS 6.1
--   * Online performs best, with the highest net sales (2.63M) and net profit
--     (529.9K). It brings about 37.5% of all net sales.
--   * Retail Store is second with 2.08M.
--   * Phone Order is the smallest channel, with 475.6K (about 6.8% of net sales).

-- LIMITATIONS (Q6)
--   not provided

-- RECOMMENDATIONS (Q6)
--   not provided


/* ===========================================================================
   7. WHAT ARE THE MOST PROFITABLE PRODUCTS?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 7.1 Total profit of each product, per year and in total
-- Structure: CASE inside SUM (one column per year) + COALESCE + GROUP BY product
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2022 THEN Profit END), 0), 2) AS profit_2022,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2023 THEN Profit END), 0), 2) AS profit_2023,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2024 THEN Profit END), 0), 2) AS profit_2024,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2025 THEN Profit END), 0), 2) AS profit_2025,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) BETWEEN 2022 AND 2025 THEN Profit END), 0), 2) AS total_profit
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Product_Name
ORDER BY total_profit DESC;

-- INSIGHTS 7.1
--   * ProBook 16 Laptop is the most profitable product, with 219.3K in total
--     (15.7% of all profit), and it ranks first in every year (2022 to 2025).
--   * AeroBook 14 Laptop is second with 195.6K.
--   * Copy Paper Box has the lowest profit (9.2K).

-- LIMITATIONS (Q7)
--   * Backup Drive 2TB and Security Camera show 0 in 2022 because they had no
--     sales that year (first sale in January 2023), not because they were
--     unprofitable.

-- RECOMMENDATIONS (Q7)
--   * Promote ProBook 16 Laptop with a banner, preferably at full price, because
--     discounts reduce its profit by about 28% (see Q5).


/* ===========================================================================
   8. ARE THERE SEASONAL SALES PATTERNS?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 8.1 Average, minimum and maximum monthly net sales by month number (2022-2025)
-- Structure: CTE (net sales per year + month) -> AVG / MIN / MAX per month number
-- ---------------------------------------------------------------------------
WITH monthly_seasonal AS (
    SELECT Order_Year,
           MONTH(Order_Date) AS month_number,
           SUM(Sales_Amount) AS net_sales
    FROM sales_clean
    WHERE Return_Flag = 'No'
      AND Order_Status IN ('Completed', 'Processing', 'Shipped')
    GROUP BY Order_Year, month_number
)
SELECT month_number,
       ROUND(AVG(net_sales), 2) AS avg_monthly_net_sales,
       ROUND(MIN(net_sales), 2) AS min_monthly_net_sales,
       ROUND(MAX(net_sales), 2) AS max_monthly_net_sales
FROM monthly_seasonal
GROUP BY month_number
ORDER BY month_number;

-- INSIGHTS 8.1
--   * Yes, there is a seasonal pattern. Net sales are highest at the end of the
--     year: November (199.4K) and December (198.2K) are the strongest months,
--     followed by October (171.8K).
--   * October to December together bring about 32% of yearly net sales, and the
--     average November is about 85% higher than the average January.
--   * January (107.6K) and February (111.0K) are the weakest months.
--   * Smaller peaks appear in March (152.1K) and May (148.4K), and sales dip in
--     June (123.3K).

-- LIMITATIONS (Q8)
--   * This is based on only 4 years of data, so it shows a repeating pattern but
--     not its cause.

-- RECOMMENDATIONS (Q8)
--   not provided


/* ===========================================================================
   9. WHICH PRODUCTS ARE UNDERPERFORMING?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 9.1 Total sales of each product per year and for all 4 years
-- Structure: CASE inside SUM (one column per year) + COALESCE; ORDER BY ASC so the
--            lowest sellers appear first
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2022 THEN Sales_Amount END), 0), 2) AS sales_2022,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2023 THEN Sales_Amount END), 0), 2) AS sales_2023,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2024 THEN Sales_Amount END), 0), 2) AS sales_2024,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) = 2025 THEN Sales_Amount END), 0), 2) AS sales_2025,
       ROUND(COALESCE(SUM(CASE WHEN YEAR(Order_Date) BETWEEN 2022 AND 2025 THEN Sales_Amount END), 0), 2) AS total_sales
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Product_Name
ORDER BY total_sales ASC;

-- INSIGHTS 9.1
--   * The products with the lowest total sales are Premium Pens (37.1K),
--     Notebook Pack (47.0K) and Precision Mouse (64.3K). They are low-priced
--     items with high margins (33% to 38%), so low sales do not mean low
--     performance. The five lowest products make up only 4.2% of net sales.
--   * The products that decline are the real concern. Net sales overall grew
--     about 14% from 2022 to 2025, but Air Purifier fell 33.0% (68.2K to 45.7K),
--     Meeting Table fell 22.4% (146.2K to 113.4K), and Printer Plus fell 18.6%.

-- LIMITATIONS (Q9)
--   * Backup Drive 2TB and Security Camera show 0 in 2022 because they had no
--     sales that year (first sale in January 2023).

-- RECOMMENDATIONS (Q9)
--   * Review pricing, stock and promotion for Air Purifier and Meeting Table first.


/* ===========================================================================
   10. WHICH CUSTOMER HAS THE HIGHEST PURCHASE AMOUNT?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 10.1 Top 10 customers by purchase amount
-- Structure: GROUP BY Customer_ID + Customer_Name, SUM, ORDER BY DESC, LIMIT 10
-- ---------------------------------------------------------------------------
SELECT Customer_ID,
       Customer_Name,
       SUM(Sales_Amount) AS purchase_amount,
       SUM(Quantity) AS items
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Customer_ID, Customer_Name
ORDER BY purchase_amount DESC
LIMIT 10;

-- INSIGHTS 10.1
--   * Customer C00661 (Olivia Hall) is the top customer, with net sales of
--     25,495.36 from 33 items.
--   * Lucas Allen (C01479) is second with 20,060.19, which is 5,435.17 less than
--     the top customer.
--   * The top 10 customers spend between 15,193.34 and 25,495.36 each.

-- ---------------------------------------------------------------------------
-- 10.2 Share of total net sales from the top 10 customers
-- Structure: CTE (top 10) + scalar subqueries for the total + percentage
-- ---------------------------------------------------------------------------
WITH top_customers AS (
    SELECT Customer_ID,
           Customer_Name,
           SUM(Sales_Amount) AS purchase_amount,
           SUM(Quantity) AS items
    FROM sales_clean
    WHERE Return_Flag = 'No'
      AND Order_Status IN ('Completed', 'Processing', 'Shipped')
    GROUP BY Customer_ID, Customer_Name
    ORDER BY purchase_amount DESC
    LIMIT 10
)
SELECT SUM(purchase_amount) AS top10_sales,
       (SELECT SUM(Sales_Amount)
        FROM sales_clean
        WHERE Return_Flag = 'No'
          AND Order_Status IN ('Completed', 'Processing', 'Shipped')) AS total_net_sales,
       ROUND(SUM(purchase_amount) /
             (SELECT SUM(Sales_Amount) AS total_net_sales
              FROM sales_clean
              WHERE Return_Flag = 'No'
                AND Order_Status IN ('Completed', 'Processing', 'Shipped')) * 100, 2) AS top10_share_pct
FROM top_customers;

-- INSIGHTS 10.2
--   * The top 10 customers together spent 177,810.06, which is 2.53% of total
--     net sales (7,020,401.82).
--   * Sales are spread across many customers, so the store does not depend on a
--     small group of big buyers.
--   * Losing one top customer would have very little effect on total sales.

-- LIMITATIONS (Q10)
--   * Customer_Name is not unique (the same name belongs to several different
--     customers), so I grouped by Customer_ID to identify each customer correctly.

-- RECOMMENDATIONS (Q10)
--   not provided


/* ===========================================================================
   11. WHAT ARE THE INVENTORY LEVELS OF THE PRODUCTS?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 11.1 Average stock level of each product per year (2022 to 2025)
-- Structure: AVG with CASE (one column per year) + GROUP BY product
-- Note: no net sales filter, all rows are used
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       ROUND(AVG(CASE WHEN YEAR(Order_Date) = 2022 THEN Inventory_Level END), 1) AS avg_stock_2022,
       ROUND(AVG(CASE WHEN YEAR(Order_Date) = 2023 THEN Inventory_Level END), 1) AS avg_stock_2023,
       ROUND(AVG(CASE WHEN YEAR(Order_Date) = 2024 THEN Inventory_Level END), 1) AS avg_stock_2024,
       ROUND(AVG(CASE WHEN YEAR(Order_Date) = 2025 THEN Inventory_Level END), 1) AS avg_stock_2025
FROM sales_clean
GROUP BY Product_Name
ORDER BY Product_Name;

-- INSIGHTS 11.1
--   * The average inventory level is steady at around 70 units per transaction
--     for all 28 products.
--   * The yearly averages stay between about 66 and 75, so no product has
--     noticeably higher or lower stock.

-- LIMITATIONS (Q11)
--   * Inventory is a snapshot on each order line, so I used the average instead
--     of the maximum (the maximum would only show one extreme value).
--   * Backup Drive 2TB and Security Camera have no data for 2022 (no
--     transactions that year), so their 2022 value is NULL.

-- RECOMMENDATIONS (Q11)
--   not provided


/* ===========================================================================
   12. WHICH PAYMENT METHOD IS USED MOST FREQUENTLY?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 12.1 Number of transactions per payment method
-- Structure: COALESCE (NULL -> 'Unknown') + COUNT(*) + GROUP BY + ORDER BY DESC
-- ---------------------------------------------------------------------------
SELECT COALESCE(Payment_Method, 'Unknown') AS payment_method,
       COUNT(*) AS transactions
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY COALESCE(Payment_Method, 'Unknown')
ORDER BY transactions DESC;

-- INSIGHTS 12.1
--   * Credit Card is the most frequently used payment method (5,818
--     transactions), followed by Debit Card (3,342) and PayPal (2,370).
--   * Apple Pay (916) and Cash (873) are the least used.

-- LIMITATIONS (Q12)
--   * 125 transactions have no recorded payment method, shown as 'Unknown'.
--   * I counted transactions (rows), not distinct customers, and used the net
--     sales filter for consistency with the rest of the project.

-- RECOMMENDATIONS (Q12)
--   not provided


/* ===========================================================================
   13. WHICH SALES REPRESENTATIVE HAS THE HIGHEST CSAT?
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 13.1 Average CSAT of each sales representative per year and overall
-- Structure: AVG with CASE (one column per year) + overall AVG + ORDER BY overall
-- ---------------------------------------------------------------------------
SELECT Sales_Representative,
       ROUND(COALESCE(AVG(CASE WHEN YEAR(Order_Date) = 2022 THEN Customer_Rating END), 0), 2) AS csat_2022,
       ROUND(COALESCE(AVG(CASE WHEN YEAR(Order_Date) = 2023 THEN Customer_Rating END), 0), 2) AS csat_2023,
       ROUND(COALESCE(AVG(CASE WHEN YEAR(Order_Date) = 2024 THEN Customer_Rating END), 0), 2) AS csat_2024,
       ROUND(COALESCE(AVG(CASE WHEN YEAR(Order_Date) = 2025 THEN Customer_Rating END), 0), 2) AS csat_2025,
       ROUND(AVG(CASE WHEN YEAR(Order_Date) BETWEEN 2022 AND 2025 THEN Customer_Rating END), 2) AS overall_csat
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Sales_Representative
ORDER BY overall_csat DESC;

-- Encountered problem: the CSAT showed the same average (4) for every sales
--   representative in every year.
-- Solution: removed the double parentheses. Changed ROUND((AVG(...), 0, 2)) to
--   ROUND(..., 2).

-- INSIGHTS 13.1
--   * Emma Carter has the highest overall CSAT (4.05), followed by Lucas Moore
--     (4.04) and Ella Lewis and Michael Clark (4.03). David Walker has the
--     lowest (3.90).
--   * The gap between highest and lowest is only 0.15 points on a 5-point scale,
--     so all sales representatives perform similarly, with CSAT around 4.0.
--   * The top representative changes from year to year, so no one leads consistently.

-- LIMITATIONS (Q13)
--   not provided

-- RECOMMENDATIONS (Q13)
--   not provided


/* ===========================================================================
   14. WHICH PRODUCT HAS THE HIGHEST NUMBER OF RETURNS?
   Definition: a return is a row with Order_Status = 'Returned' and
   Return_Flag = 'Yes'
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 14.1 Number of returns per product per year (2022 to 2025) and in total
-- Structure: COUNT(CASE ... THEN 1 END) per year + COUNT(*) total + GROUP BY product
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       COUNT(CASE WHEN YEAR(Order_Date) = 2022 THEN 1 END) AS return_2022,
       COUNT(CASE WHEN YEAR(Order_Date) = 2023 THEN 1 END) AS return_2023,
       COUNT(CASE WHEN YEAR(Order_Date) = 2024 THEN 1 END) AS return_2024,
       COUNT(CASE WHEN YEAR(Order_Date) = 2025 THEN 1 END) AS return_2025,
       COUNT(*) AS total_return
FROM sales_clean
WHERE Return_Flag = 'Yes'
  AND Order_Status = 'Returned'
GROUP BY Product_Name
ORDER BY total_return DESC, Product_Name;

-- INSIGHTS 14.1
--   * Copy Paper Box has the highest number of returns (91), followed by
--     Precision Mouse (80) and USB Power Hub (79). Meeting Table has the fewest (27).
--   * There are 1,597 returned rows in total.

-- LIMITATIONS (Q14)
--   * Only rows with Order_Status = 'Returned' and Return_Flag = 'Yes' count as
--     returns.
--   * Backup Drive 2TB and Security Camera show 0 returns in 2022 because they
--     had no sales that year.

-- RECOMMENDATIONS (Q14)
--   not provided


/* ===========================================================================
   15. HOW MUCH PROFIT IS LOST ON RETURNED ITEMS?
   Definition: profit lost = sum of Profit on rows with
   Order_Status = 'Returned' and Return_Flag = 'Yes'
   =========================================================================== */

-- ---------------------------------------------------------------------------
-- 15.1 Profit lost to returns per product and year
-- Structure: SUM with CASE (one column per year) + SUM total + GROUP BY product
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       SUM(CASE WHEN YEAR(Order_Date) = 2022 THEN Profit END) AS return_loss_profit_2022,
       SUM(CASE WHEN YEAR(Order_Date) = 2023 THEN Profit END) AS return_loss_profit_2023,
       SUM(CASE WHEN YEAR(Order_Date) = 2024 THEN Profit END) AS return_loss_profit_2024,
       SUM(CASE WHEN YEAR(Order_Date) = 2025 THEN Profit END) AS return_loss_profit_2025,
       SUM(Profit) AS total_loss_profit
FROM sales_clean
WHERE Return_Flag = 'Yes'
  AND Order_Status = 'Returned'
GROUP BY Product_Name
ORDER BY total_loss_profit DESC, Product_Name;

-- INSIGHTS 15.1
--   * AeroBook 14 Laptop has the highest profit lost to returns in total
--     (25,311.28), and in 2022, 2024 and 2025. In 2023, ProBook 16 Laptop is
--     highest (8,958.01).
--   * AeroBook is not the product with the most returns (76), but each return
--     costs about 333 in profit, while Copy Paper Box has the most returns (91)
--     and the lowest loss (1,201.43).

-- ---------------------------------------------------------------------------
-- 15.2 Data check: do identical products have different unit prices at 0% discount?
-- Structure: MIN / AVG / MAX of Unit_Price + price spread %, WHERE discount = 0
-- ---------------------------------------------------------------------------
SELECT Product_Name,
       COUNT(*) AS transactions,
       MIN(Unit_Price) AS min_price,
       ROUND(AVG(Unit_Price), 2) AS avg_price,
       MAX(Unit_Price) AS max_price,
       ROUND((MAX(Unit_Price) - MIN(Unit_Price)) / AVG(Unit_Price) * 100, 1) AS price_spread_pct
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
  AND Discount_Percentage = 0
GROUP BY Product_Name
ORDER BY avg_price DESC;

-- LIMITATIONS (Q15 and the whole project)
--   * In the dataset, the same product is sold at different unit prices even
--     when the discount is 0%. For every product, the gap between the cheapest
--     and the most expensive sale is about 17% to 23% of the average price.
--     Differences in sales and profit between discount levels therefore cannot
--     be explained by discounts alone (see Q5).
--   * Profit on returned rows is counted as lost profit (see the definition above).

-- RECOMMENDATIONS (Q15)
--   * Analyze Return_Reason for AeroBook 14 Laptop and ProBook 16 Laptop first.sales_clean

SELECT
    Order_Year,
    ROUND(SUM(Sales_Amount), 2) AS net_sales,
    ROUND(SUM(Profit), 2) AS net_profit,
    ROUND(SUM(Profit) * 100.0 / SUM(Sales_Amount), 2) AS profit_margin_pct
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped')
GROUP BY Order_Year
ORDER BY Order_Year;
SELECT * FROM sales_clean;


SELECT
    SUM(Sales_Amount) AS net_sales,
    SUM(Profit)       AS net_profit,
    SUM(Quantity)     AS units_sold,
    COUNT(*)          AS transactions
FROM sales_clean
WHERE Return_Flag = 'No'
  AND Order_Status IN ('Completed', 'Processing', 'Shipped');