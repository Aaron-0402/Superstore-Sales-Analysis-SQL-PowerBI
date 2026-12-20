# Superstore Sales Analysis — MySQL and Power BI

**One-line summary:** Net sales grew 22.33% in 2025 after two years of decline, but discounts cost about 475.7K, or 25.36% of full-price profit.

---

## 1. Business Problem

*Practice scenario.*

A retail company sells Electronics, Furniture, Office Supplies and Appliances across several countries and sales channels. Managers want to know how sales are changing, which products and regions drive them, and where profit is being lost.

### Questions this project answers

1. How do sales change over time?
2. What are the total sales per month?
3. Which products and categories perform best?
4. Which regions generate the most revenue?
5. How do discounts affect profit?
6. Which sales channels perform best?
7. What are the most profitable products?
8. Are there seasonal sales patterns?
9. Which products are underperforming?
10. Which customer has the highest purchase amount?
11. What are the inventory levels of the products?
12. Which payment method is used most frequently?
13. Which sales representative has the highest CSAT?
14. Which product has the highest number of returns?
15. How much profit is lost on returned items?

---

## 2. Dataset

| Item | Detail |
| --- | --- |
| Source | [Superstore Sales](https://www.kaggle.com/datasets/divyjain28/superstore-sales) |
| Description | Retail sales transactions with customer, store, product, order and return details |
| File | `Sales_transactions_2022_2025.csv` |
| Size after cleaning | 18,000 rows × 36 columns, one row per transaction |
| Period | 2022 to 2025 |
| MySQL table | `sales_clean` (schema `sales_transaction`) |

**Key columns:** `Transaction_ID`, `Order_ID`, `Customer_ID`, `Order_Date`, `Sales_Channel`, `Store_ID`, `Region`, `Product_Name`, `Product_Category`, `Quantity`, `Unit_Price`, `Discount_Percentage`, `Sales_Amount`, `Cost_Amount`, `Profit`, `Order_Status`, `Return_Flag`

### Data notes

- **Net sales** means `Sales_Amount` where `Return_Flag = 'No'` and `Order_Status` is `Completed`, `Processing` or `Shipped`.
- `Customer_Name` is not unique, so customers are grouped by `Customer_ID`.
- `Inventory_Level` is a noisy snapshot taken per transaction.

---

## 3. Tools Used

- MySQL 8.0 and MySQL Workbench (cleaning, validation, analysis)
- Power BI Desktop (Power Query, DAX measures, 5-page dashboard)
- Jira (task planning and tracking)
- AI assistance (Claude) for explanations, query review, and documentation drafting

### Setup notes

1. Import the CSV into a MySQL table named `sales_raw` and keep it untouched. Do all cleaning in `sales_raw_staging`.
2. Export `sales_clean` to CSV and load it into Power BI.
3. In Power Query, replace the text `"NULL"` with a true null and set the column types.

---

## 4. Data Cleaning

| | Rows |
| --- | --- |
| Original table `sales_raw` (as loaded) | 18,045 |
| Exact duplicates removed | 45 |
| After cleaning (`sales_clean`) | **18,000** |

### What was wrong

- Exact duplicate rows
- Dates, times and numbers stored in the wrong data types
- Empty strings instead of NULL
- Inconsistent text (for example in `Region`, `Product_Category`, `Order_Status`)
- Invalid values: a 110% discount, zero or unusual ages, quantities of 0 or less
- Amounts that did not match each other (sales, unit price, discount, profit)

**How I fixed it** (working on a staging copy of the table)

```sql

-- Deleting Duplicates
DELETE FROM sales_raw_staging
WHERE row_id IN (
    SELECT row_id
    FROM (
        SELECT row_id,
               ROW_NUMBER() OVER (
                   PARTITION BY Transaction_ID
                   ORDER BY row_id
               ) AS rn
        FROM sales_raw_staging
    ) AS numbered
    WHERE rn > 1
);

-- Modifying Data Types
ALTER TABLE sales_raw_staging
 MODIFY Transaction_ID VARCHAR(10),
 MODIFY Order_ID       VARCHAR(10),
 MODIFY Customer_ID    VARCHAR(10),
 MODIFY Store_ID       VARCHAR(10),
 MODIFY Product_ID     VARCHAR(10),
 MODIFY Order_Year     INT;

-- Convert Order Date and Order_Time (new typed columns first, then fill them)
ALTER TABLE sales_raw_staging
    ADD COLUMN Order_Date_new DATE,
    ADD COLUMN Order_Time_new TIME;

UPDATE sales_raw_staging
SET Order_Date_new = STR_TO_DATE(Order_Date, '%d/%m/%Y'),
    Order_Time_new = STR_TO_DATE(Order_Time,  '%H:%i:%s')
WHERE row_id > 0;

-- Correct the single invalid discount
UPDATE sales_raw_staging
SET Discount_Percentage = 15 
WHERE Discount_Percentage = 110;

-- Standardized missing values and inconsistent text
UPDATE sales_raw_staging
    SET Customer_Name = NULLIF(Customer_Name, ''),
    Customer_Gender =   NULLIF(Customer_Gender, ''),
    Product_Name =      NULLIF(Product_Name, ''),
    Payment_Method =    NULLIF(Payment_Method, ''),
    Customer_Rating =   NULLIF(Customer_Rating, ''),
    Return_Reason =     NULLIF(Return_Reason, ''),
    Promotion_Code =    NULLIF(Promotion_Code, '')
WHERE row_id > 0;

UPDATE sales_raw_staging
SET City = TRIM(City)
WHERE CHAR_LENGTH(City) <> CHAR_LENGTH(TRIM(City))
  AND row_id > 0;

UPDATE sales_raw_staging
SET City = CASE
        WHEN City COLLATE utf8mb4_bin = 'LOS ANGELES' THEN 'Los Angeles'
        WHEN City COLLATE utf8mb4_bin = 'munich'      THEN 'Munich'
    END
WHERE City COLLATE utf8mb4_bin IN ('LOS ANGELES', 'munich')
  AND row_id > 0;

UPDATE sales_raw_staging
SET Customer_Gender = CASE
        WHEN Customer_Gender COLLATE utf8mb4_bin = 'FEMALE'     THEN 'Female'
        WHEN Customer_Gender COLLATE utf8mb4_bin = 'male'       THEN 'Male'
        WHEN Customer_Gender COLLATE utf8mb4_bin = 'Non Binary' THEN 'Non-binary'
    END
WHERE Customer_Gender COLLATE utf8mb4_bin IN ('FEMALE', 'male', 'Non Binary')
  AND row_id > 0;

UPDATE sales_raw_staging
SET Product_Category = CASE
        WHEN Product_Category COLLATE utf8mb4_bin = 'FURNITURE'       THEN 'Furniture'
        WHEN Product_Category COLLATE utf8mb4_bin = 'Office supplies' THEN 'Office Supplies'
        WHEN Product_Category COLLATE utf8mb4_bin = 'electronics'     THEN 'Electronics'
    END
WHERE Product_Category COLLATE utf8mb4_bin IN ('FURNITURE', 'Office supplies', 'electronics')
  AND row_id > 0;

UPDATE sales_raw_staging
SET Order_Status = CASE
        WHEN Order_Status COLLATE utf8mb4_bin = 'SHIPPED'    THEN 'Shipped'
        WHEN Order_Status COLLATE utf8mb4_bin = 'completed'  THEN 'Completed'
        WHEN Order_Status COLLATE utf8mb4_bin = 'processing' THEN 'Processing'
    END
WHERE Order_Status COLLATE utf8mb4_bin IN ('SHIPPED', 'completed', 'processing')
  AND row_id > 0;

UPDATE sales_raw_staging
SET Region = CASE
        WHEN Region COLLATE utf8mb4_bin = 'British columbia' THEN 'British Columbia'
        WHEN Region COLLATE utf8mb4_bin = 'NRW'              THEN 'North Rhine-Westphalia'
        WHEN Region COLLATE utf8mb4_bin = 'North East'       THEN 'Northeast'
    END
WHERE Region COLLATE utf8mb4_bin IN ('British columbia', 'NRW', 'North East')
  AND row_id > 0;

UPDATE sales_raw_staging
SET Payment_Method = CASE
        WHEN Payment_Method COLLATE utf8mb4_bin = 'credit card'   THEN 'Credit Card'
        WHEN Payment_Method COLLATE utf8mb4_bin = 'DebitCard'     THEN 'Debit Card'
        WHEN Payment_Method COLLATE utf8mb4_bin = 'paypal'        THEN 'PayPal'
        WHEN Payment_Method COLLATE utf8mb4_bin = 'Bank transfer' THEN 'Bank Transfer'
    END
WHERE Payment_Method COLLATE utf8mb4_bin IN ('credit card', 'DebitCard', 'paypal', 'Bank transfer')
  AND row_id > 0;
  

-- Correct profit, sales amount values that did not match
UPDATE sales_raw_staging
SET Quantity = ROUND(Sales_Amount / ( Unit_Price * (1 - Discount_Percentage / 100)))
WHERE Transaction_ID IN ('T02001127', 'T02006553', 'T02011209', 'T02000865',
                         'T02001631', 'T02004207', 'T02016129', 'T02008683');

UPDATE sales_raw_staging
SET Sales_Amount = ROUND(Cost_Amount + Profit, 2)
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
 AND ABS(Cost_Amount + Profit - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) <= 0.05
    AND ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10
    AND row_id > 0;

UPDATE sales_raw_staging SET Unit_Price = 871.98 WHERE Transaction_ID = 'T02013939';
UPDATE sales_raw_staging SET Unit_Price = 484.28 WHERE Transaction_ID = 'T02017824';
UPDATE sales_raw_staging SET Unit_Price = 58.81  WHERE Transaction_ID = 'T02015860';
UPDATE sales_raw_staging SET Discount_Percentage = 0  WHERE Transaction_ID = 'T02014305';
UPDATE sales_raw_staging SET Discount_Percentage = 10 WHERE Transaction_ID = 'T02006726';

UPDATE sales_raw_staging
SET Profit = ROUND(Sales_Amount - Cost_Amount, 2)
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
AND row_id > 0;

```

Other fixes: filled missing ages, names and genders from the same customer's other orders (17 ages stay NULL), filled `Product_Name` from `Product_ID`, recovered blank `Delivery_Days` and `Inventory_Level` from a reference table, corrected 8 invalid quantities and 70 amount mismatches.

**Validation:** `sales_clean` has 18,000 rows with `Transaction_ID` as the primary key. Control totals were recorded in SQL and matched in Power BI.

---

## 5. Analysis

Steps in the order I did them:

1. **Net sales and growth:** yearly totals, year-over-year change, gross versus net.
2. **Monthly and seasonal patterns:** net sales per month, month-by-month change, average by month number.
3. **Products and categories:** net sales, margin, most profitable and declining products.
4. **Regions and stores:** net sales by region and year, number of stores per region.
5. **Profit leaks:** discounts and returns.
6. **Channels, customers and payments:** sales channels, top 10 customers, payment methods.
7. **Inventory and sales representatives:** average stock level per product, CSAT per representative.
8. **Dashboard:** five pages in Power BI, cross-checked against the SQL results.

![Overview](images/Page1_Overview.png)
   *Caption: KPI cards, net sales by year, and gross to net sales for 2025*

![Trends](images/Page2_Trends.png)
   *Caption: Monthly net sales and seasonality, 2022 to 2025*

![Products](images/Page3_Products.png)
   *Caption: Category and product sales, profit and margin*

![Regions](images/Page4_Regions.png)
   *Caption: Net sales by region, store, channel and payment method, plus top customers*

![Profit Leaks](images/Page5_Profit_Leaks.png)
   *Caption: Profit lost to discounts and returns*

---

## 6. SQL Queries

All 15 business questions, with insights and limitations, are in [sql/02_data_analysis.sql](sql/02_data_analysis.sql).

### Net sales by year with year-over-year change

The CTE totals each year first, then `LAG()` looks at the previous year's total. It also shows the dollar change and the percent change from the previous year.

```sql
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
```

### Category performance: net sales, net profit, margin, units, shares

Margin is total profit divided by total sales, not an average of row margins.

```sql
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
```

### Sales volume by year and discount percentage

Shows what happens to margin as the discount gets bigger.

```sql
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
```

### Profit lost to returns per product and year

Profit loss per year by product name

```sql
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
```

---

## 7. Dashboard

![Overview](images/Page1_Overview.png)

**Full dashboard (PDF):** [Superstore_PowerBI_Project.pdf](docs/Superstore_PowerBI_Project.pdf)

| Page | What is there |
| --- | --- |
| Overview | 2025 KPI cards, net sales by year, gross to net waterfall |
| Trends | Month by year heatmap, monthly trend, average net sales by month |
| Products | Category chart with margin, product bubble chart, top 10 and declining products |
| Regions | Regions, stores, channels, payment methods, top 10 customers |
| Profit Leaks | Discount and return cards, margin by discount level, top 5 product charts |

**KPI values (2025):** 1.98M net sales · 389.57K net profit · 19.68% profit margin · 9,127 units sold · +22.33% year over year

---

## 8. Key Insights

- **Sales recovered in 2025.** Net sales fell 2.86% in 2023 and 4.06% in 2024, then grew 22.33% in 2025. Across all years they total 7.02M.
- **Q4 is the peak.** It brings about 32% of net sales, and November grew every year.
- **Electronics sells the most but has the lowest margin.** It is 59.60% of net sales at 19.30% margin, close to Office Supplies at 19.36%.
- **England leads, but not per store.** It has about 16% of net sales from two stores; West and Northeast sell more per store.
- **Sales do not depend on a few customers.** The top 10 account for 2.53% of net sales.
- **Discounts cut deep into profit.** They cost about 475.7K, and margin falls from about 25% at full price to about 0% at 25% off.
- **Returns matter by value, not only count.** 1,597 returns cost 142.6K in profit. Copy Paper Box is returned most (91), but AeroBook 14 Laptop loses the most profit (25.3K).
- **Online is the top sales channel.** It has 2.63M net sales and 529.9K net profit, about 37.5% of all net sales. Phone Order is the smallest at 475.6K (6.8%).
- **ProBook 16 Laptop is the most profitable product** at 219.3K (15.7% of all profit) and ranked first in every year. AeroBook 14 Laptop is second at 195.6K.
- **Credit Card is the most-used payment method** with 5,818 transactions, then Debit Card (3,342) and PayPal (2,370). 125 transactions have no payment method recorded.
- **Sales representatives perform about the same.** CSAT runs from 3.90 to 4.05 on a 5-point scale, and the top representative changes from year to year.
- **Monthly sales have no steady trend within a year.** The largest monthly drop was January 2024 (-49.35%).
- **Inventory looks flat.** The average is about 70 units for all 28 products, but it is a snapshot per transaction, so it cannot guide stock decisions.

### Limitations

- The same product is sold at different unit prices even at 0% discount, so discount level alone cannot explain every difference.
- The 30% discount level has only 7 transactions.
- `Inventory_Level` is too noisy to support firm stock conclusions.
- 125 net sales transactions have no payment method recorded.
- Backup Drive 2TB and Security Camera had no sales in 2022 (first sale in January 2023), so their 2022 values are 0 or empty.
- CSAT differences between representatives are small (3.90 to 4.05), so the ranking should not be over-read.

---

## 9. Business Recommendations

1. **Review discounts of 20% and higher,** where little margin is left.
2. **Plan stock and staffing for Q4,** especially November.
3. **Check why high-value laptops are returned,** since each return costs more profit.
4. **Compare regions per store,** not only by total sales.
5. **Watch declining products** such as Air Purifier (-33.0%) and Meeting Table (-22.4%, 2022 to 2025).
6. **Promote ProBook 16 Laptop at full price,** because discounts cut its profit by about 28%.
7. **Look into why Ontario keeps declining,** since it is the only region that fell every year.

---

## Repository structure (suggested)

```text
├── README.md
├── sql/      # 01_data_cleaning.sql, 02_data_analysis.sql
├── images/   # Page1_Overview.png to Page5_Profit_Leaks.png
├── docs/     # Final Project Documentation.pdf, Superstore_PowerBI_Project.pdf
└── data/     # optional: only if the dataset's license allows sharing
```

---

**Author:** Aaron Briones · [LinkedIn](http://www.linkedin.com/in/aaron-briones)
