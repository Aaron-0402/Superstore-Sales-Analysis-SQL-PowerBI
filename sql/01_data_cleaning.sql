ALTER TABLE sales_raw_staging
ADD COLUMN row_id INT AUTO_INCREMENT PRIMARY KEY; 

SELECT * FROM sales_raw_staging;

-- ====================== DATA CLEANING =====================

-- ====================== DELETING DUPLICATES ===============

-- There are 45 rows that has 2 duplicates copies
-- Created another column for identify the different row_id
-- of the duplicated transaction

ALTER TABLE sales_raw_staging
ADD COLUMN row_id INT AUTO_INCREMENT PRIMARY KEY; 

/* How it works: We join the table to itself, so each row can be 
compared with other rows that have the same Transaction_ID. s1.row_id > s2.row_id 
means “delete the row only if another row with the same ID has a smaller row_id”. For each pair, 
that removes the later copy and keeps the first one. Rows that appear only once have nothing smaller to match, 
so they are not touched. */

DELETE s1
FROM sales_raw_staging s1
JOIN sales_raw_staging s2
	ON s1.Transaction_ID = s2.Transaction_ID
WHERE s1.row_id > s2.row_id;

SELECT COUNT(*) FROM sales_raw_staging;

-- With an index on Transaction_ID, MySQL can 
-- find matching rows right away instead of scanning the whole table.

CREATE INDEX idx_transaction_id
ON sales_raw_staging (Transaction_ID(20));

-- Comparing the total rows after duplicate deletion into unique_ids
SELECT
    COUNT(*)                       AS total_rows,
    COUNT(DISTINCT Transaction_ID) AS unique_ids
FROM sales_raw_staging;

-- ======================== Safe to use query for deleting duplicates ====================
-- 1. PREVIEW: see exactly which rows would be removed (deletes nothing)
SELECT *
FROM (
    SELECT *,
           ROW_NUMBER() OVER (
               PARTITION BY Transaction_ID
               ORDER BY row_id
           ) AS rn
    FROM sales_raw_staging
) AS numbered
WHERE rn > 1;

-- 2. DELETE, inside a transaction so you can undo it
START TRANSACTION;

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

-- 3. CHECK before making it permanent
SELECT COUNT(*) FROM sales_raw_staging;   -- is it what you expected?

-- 4. Keep it or undo it
COMMIT;      -- happy with the result
-- ROLLBACK; -- not happy: undo everything since START TRANSACTION
-- =========================================================================================

-- ===================== Standardization ===================================================

SELECT *
FROM sales_raw_staging;

DESCRIBE sales_raw_staging;

-- ===================== Checking Process ===========================

-- 1. How were the blank ages stored, and what is the age range?

SELECT COUNT(*)                  AS total_rows,
	   SUM(Customer_Age IS NULL) AS null_age,
       SUM(Customer_Age = 0)     AS zero_age,
	   MIN(Customer_Age)         AS youngest,
       MAX(Customer_Age)         AS oldest
FROM sales_raw_staging;
-- Cleaning Approach
-- Change the fake zeros back to NULL

-- Preview: how many rows will change? (expect 216)
SELECT COUNT(*) FROM sales_raw_staging 
WHERE Customer_Age = 0;

-- Fix
UPDATE sales_raw_staging
SET Customer_Age = NULL
WHERE Customer_Age = 0;

-- 2. Which discount values exist?

SELECT Discount_Percentage, COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY Discount_Percentage
ORDER BY Discount_Percentage;
-- Cleaning Approach
-- Validation
SELECT Transaction_ID, Quantity, Unit_Price, Discount_Percentage, Sales_Amount,
	   ROUND((1 - CAST(Sales_Amount AS DECIMAL(12,2))
				 / (CAST(QUANTITY AS SIGNED) * CAST(Unit_Price AS DECIMAL(12,2)))) * 100, 1)
		  AS implied_discount
FROM sales_raw_staging
WHERE Discount_Percentage = 110;

-- Fix
-- Correct the 110% discount to 15% implied discount
UPDATE sales_raw_staging
SET Discount_Percentage = 15 
WHERE Discount_Percentage = 110;

-- 3. Does the Order_Year agree with Order_Date? (Should be 0) PASSED
SELECT COUNT(*) AS mismatched_years
FROM sales_raw_staging
WHERE CAST(Order_Year AS UNSIGNED) <> YEAR(STR_TO_DATE(Order_Date, '%d/%m/%Y'));

-- 4. Will ORDER_Item convert? (should be 0) PASSED
SELECT COUNT(*) AS failed_times
FROM sales_raw_staging
WHERE STR_TO_DATE(Order_Time, '%H:%i:%s')IS NULL;

-- ======= MODIFYING DATA TYPES ====================================
-- Checking
-- 1. Make sure no ID is longer than 10 characters
SELECT MAX(LENGTH(Transaction_ID)) AS txt_len,
	   MAX(LENGTH(Order_ID)) AS txt_len,
	   MAX(LENGTH(Customer_ID)) AS txt_len,
       MAX(LENGTH(Store_ID)) AS txt_len,
	   MAX(LENGTH(Product_ID)) AS txt_len
FROM sales_raw_staging;

-- 2. Converting the types
-- Check the index name first(should show idx_transaction_id
SHOW INDEX FROM sales_raw_staging;

-- Remove the old index (it was created for a text column with a length of 20
DROP INDEX idx_transaction_id ON sales_raw_staging;

ALTER TABLE sales_raw_staging
	MODIFY Transaction_ID VARCHAR(10),
	MODIFY Order_ID       VARCHAR(10),
	MODIFY Customer_ID    VARCHAR(10),
	MODIFY Store_ID       VARCHAR(10),
	MODIFY Product_ID     VARCHAR(10),
	MODIFY Order_Year     INT;

-- Rebuild the index, this time as UNIQUE
CREATE UNIQUE INDEX idx_transaction_id
ON sales_raw_staging (Transaction_ID);
    
-- Validation
DESCRIBE sales_raw_staging;
SELECT COUNT(*) FROM sales_raw_staging;
SHOW INDEX FROM sales_raw_staging;
    
   -- =========================  Convert Order_Date and Order_Time =================================
   
  -- 1. Add new columns for Order_Date and Order_Year for comparing results
  ALTER TABLE sales_raw_staging
	ADD COLUMN Order_Date_new DATE,
    ADD COLUMN Order_Time_new TIME;
    
-- 2. Fill the new added order date and order time column
UPDATE sales_raw_staging
SET Order_Date_new = STR_TO_DATE(Order_Date, '%d/%m/%Y'),
	Order_Time_new = STR_TO_DATE(Order_Time,  '%H:%i:%s')
WHERE row_id > 0;

-- 3. Validate

-- Old and new side by side

SELECT Order_Date, Order_Date_new, Order_Time, Order_Time_new
FROM sales_raw_staging
LIMIT 10;
    
-- Any failures, and is the range right?
SELECT SUM(Order_Date_new IS NULL) AS null_dates,    -- expect 0
       SUM(Order_Time_new IS NULL) AS null_times,    -- expect 0
       MIN(Order_Date_new)         AS earliest,      -- expect 2022
       MAX(Order_Date_new)         AS latest         -- expect 2025
FROM sales_raw_staging;

-- Does the new date agree with Order_Year? (expect 0)
SELECT COUNT(*) AS mismatched_years
FROM sales_raw_staging
WHERE YEAR(Order_Date_new) <> Order_Year;

-- 4. Replace the old columns

-- Remove the old text columns (Permanent, but sales_staging_backup still has them)
ALTER TABLE sales_raw_staging
	DROP COLUMN Order_Date,
    DROP COLUMN Order_Time;
    
-- Give the new columns the original names, and put them back in their old position
ALTER TABLE sales_raw_staging
CHANGE COLUMN Order_Date_new Order_Date DATE AFTER Customer_Segment;

ALTER TABLE sales_raw_staging
CHANGE COLUMN Order_Time_new Order_Time TIME AFTER Order_Date;

-- Validation
DESCRIBE sales_raw_staging;
SELECT COUNT(*) FROM sales_raw_staging;
SELECT Order_Date, Order_Time FROM sales_raw_staging LIMIT 5;

-- ============ CONTINUATION OCTOBER 11, 2026 ===============================
-- ========================== Missing values and inconsistent text ===========

-- Check A
-- How are the other columns typed?
SELECT COLUMN_NAME, DATA_TYPE
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = 'sales_transaction'
	AND TABLE_NAME = 'sales_raw_staging'
ORDER BY ORDINAL_POSITION;

-- fix check A for Customer_Rating type
ALTER TABLE sales_raw_staging
MODIFY Customer_Rating INT;

-- Validate it
SELECT COUNT(*)  	 		  AS total_rows,
	   COUNT(Customer_Rating) AS rated_rows,
       SUM(Customer_Rating IS NULL) AS unrated_rows,
       MIN(Customer_Rating)   AS lowest,
       MAX(Customer_Rating)	  AS highest,
       ROUND(AVG(Customer_Rating), 2) AS average_rating
FROM sales_raw_staging;


-- Check B
-- B1: text columns, including Customer_Rating. NULL or empty text?
SELECT
    SUM(Customer_Name   IS NULL) AS name_null,     SUM(Customer_Name   = '') AS name_empty,
    SUM(Customer_Gender IS NULL) AS gender_null,   SUM(Customer_Gender = '') AS gender_empty,
    SUM(Product_Name    IS NULL) AS product_null,  SUM(Product_Name    = '') AS product_empty,
    SUM(Payment_Method  IS NULL) AS payment_null,  SUM(Payment_Method  = '') AS payment_empty,
    SUM(Customer_Rating IS NULL) AS rating_null,   SUM(Customer_Rating = '') AS rating_empty,
    SUM(Return_Reason   IS NULL) AS return_null,   SUM(Return_Reason   = '') AS return_empty,
    SUM(Promotion_Code  IS NULL) AS promo_null,    SUM(Promotion_Code  = '') AS promo_empty
FROM sales_raw_staging;

-- fix for B1
UPDATE sales_raw_staging
	SET Customer_Name = 	NULLIF(Customer_Name, ''),
		Customer_Gender = 	NULLIF(Customer_Gender, ''),
		Product_Name = 		NULLIF(Product_Name, ''),
		Payment_Method = 	NULLIF(Payment_Method, ''),
		Customer_Rating =	NULLIF(Customer_Rating, ''),
		Return_Reason = 	NULLIF(Return_Reason, ''),
		Promotion_Code = 	NULLIF(Promotion_Code, '')
WHERE row_id > 0;
    

    
-- B2: the two int columns. NULL or 0?
SELECT
    SUM(Delivery_Days   IS NULL) AS days_null,  SUM(Delivery_Days   = 0) AS days_zero,
    SUM(Inventory_Level IS NULL) AS inv_null,   SUM(Inventory_Level = 0) AS inv_zero
FROM sales_raw_staging;
-- Recover the real blanks in Delivery_Days and Inventory_Level
-- 1. Create the reference table (text, so blanks stay as empty strings)
		CREATE TABLE sales_csv_ref (
    Transaction_ID  VARCHAR(10),
    Delivery_Days   VARCHAR(10),
    Inventory_Level VARCHAR(10)
);                           
       
-- 2. Load only the three columns we need from the CSV
LOAD DATA LOCAL INFILE 'path/to/sales_raw.csv'
INTO TABLE sales_csv_ref
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\r\n'
IGNORE 1 LINES
(@c1, @c2, @c3, @c4, @c5, @c6, @c7, @c8, @c9, @c10, @c11, @c12,
 @c13, @c14, @c15, @c16, @c17, @c18, @c19, @c20, @c21, @c22, @c23, @c24,
 @c25, @c26, @c27, @c28, @c29, @c30, @c31, @c32, @c33, @c34, @c35, @c36)
SET Transaction_ID  = @c1,
    Delivery_Days   = @c29,
    Inventory_Level = @c35;
 
 -- Validate
 SELECT COUNT(*)                     AS total_rows,        -- 18045
       SUM(Delivery_Days   = '')    AS days_blank,        -- 162
       SUM(Inventory_Level = '')    AS inventory_blank    -- 198
FROM sales_csv_ref;    
 -- Fix
UPDATE sales_raw_staging s
JOIN sales_csv_ref r
  ON s.Transaction_ID = r.Transaction_ID
SET s.Delivery_Days   = IF(r.Delivery_Days   = '', NULL, s.Delivery_Days),
    s.Inventory_Level = IF(r.Inventory_Level = '', NULL, s.Inventory_Level)
WHERE s.row_id > 0;
-- Validate
SELECT COUNT(*)                        AS total_rows,    -- 18000
       SUM(Delivery_Days   IS NULL)    AS days_null,     -- 162
       SUM(Delivery_Days   = 0)        AS days_zero,     -- 6872
       SUM(Inventory_Level IS NULL)    AS inv_null,      -- 198
       SUM(Inventory_Level = 0)        AS inv_zero       -- 16
FROM sales_raw_staging;
    
-- 3. Index it so the match in the next step is fast
CREATE INDEX idx_ref_txn ON sales_csv_ref (Transaction_ID);

-- Check C
-- Find the inconsistent values
SELECT City COLLATE utf8mb4_bin AS city,
	   COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY City COLLATE utf8mb4_bin
ORDER BY city;

-- Fix in City
-- City, step 1: remove extra spaces
UPDATE sales_raw_staging
SET City = TRIM(City)
WHERE CHAR_LENGTH(City) <> CHAR_LENGTH(TRIM(City))
  AND row_id > 0;
  
-- City, step 2: fix spelling and capitalization
UPDATE sales_raw_staging
SET City = CASE
        WHEN City COLLATE utf8mb4_bin = 'LOS ANGELES' THEN 'Los Angeles'
        WHEN City COLLATE utf8mb4_bin = 'munich'      THEN 'Munich'
    END
WHERE City COLLATE utf8mb4_bin IN ('LOS ANGELES', 'munich')
  AND row_id > 0;

SELECT Customer_Gender COLLATE utf8mb4_bin AS gender,
	   COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY Customer_Gender COLLATE utf8mb4_bin
ORDER BY gender;

-- Fix for Customer Gender
-- Customer_Gender
UPDATE sales_raw_staging
SET Customer_Gender = CASE
        WHEN Customer_Gender COLLATE utf8mb4_bin = 'FEMALE'     THEN 'Female'
        WHEN Customer_Gender COLLATE utf8mb4_bin = 'male'       THEN 'Male'
        WHEN Customer_Gender COLLATE utf8mb4_bin = 'Non Binary' THEN 'Non-binary'
    END
WHERE Customer_Gender COLLATE utf8mb4_bin IN ('FEMALE', 'male', 'Non Binary')
  AND row_id > 0;
  


SELECT Product_Category COLLATE utf8mb4_bin AS product_category,
	   COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY Product_Category COLLATE utf8mb4_bin
ORDER BY product_category;

-- Fix for Product_Category
UPDATE sales_raw_staging
SET Product_Category = CASE
        WHEN Product_Category COLLATE utf8mb4_bin = 'FURNITURE'       THEN 'Furniture'
        WHEN Product_Category COLLATE utf8mb4_bin = 'Office supplies' THEN 'Office Supplies'
        WHEN Product_Category COLLATE utf8mb4_bin = 'electronics'     THEN 'Electronics'
    END
WHERE Product_Category COLLATE utf8mb4_bin IN ('FURNITURE', 'Office supplies', 'electronics')
  AND row_id > 0;

SELECT Order_Status COLLATE utf8mb4_bin AS order_status,
	   COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY Order_Status COLLATE utf8mb4_bin
ORDER BY order_status;

-- Fix for Order_Status
-- Order_Status
UPDATE sales_raw_staging
SET Order_Status = CASE
        WHEN Order_Status COLLATE utf8mb4_bin = 'SHIPPED'    THEN 'Shipped'
        WHEN Order_Status COLLATE utf8mb4_bin = 'completed'  THEN 'Completed'
        WHEN Order_Status COLLATE utf8mb4_bin = 'processing' THEN 'Processing'
    END
WHERE Order_Status COLLATE utf8mb4_bin IN ('SHIPPED', 'completed', 'processing')
  AND row_id > 0;

SELECT Region COLLATE utf8mb4_bin AS region,
	   COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY Region COLLATE utf8mb4_bin
ORDER BY region;

-- Fix for region
UPDATE sales_raw_staging
SET Region = CASE
        WHEN Region COLLATE utf8mb4_bin = 'British columbia' THEN 'British Columbia'
        WHEN Region COLLATE utf8mb4_bin = 'NRW'              THEN 'North Rhine-Westphalia'
        WHEN Region COLLATE utf8mb4_bin = 'North East'       THEN 'Northeast'
    END
WHERE Region COLLATE utf8mb4_bin IN ('British columbia', 'NRW', 'North East')
  AND row_id > 0;

SELECT Payment_Method COLLATE utf8mb4_bin AS payment_method,
	   COUNT(*) AS row_count
FROM sales_raw_staging
GROUP BY Payment_Method COLLATE utf8mb4_bin
ORDER BY payment_method;

-- Fix For Payment Method
UPDATE sales_raw_staging
SET Payment_Method = CASE
        WHEN Payment_Method COLLATE utf8mb4_bin = 'credit card'   THEN 'Credit Card'
        WHEN Payment_Method COLLATE utf8mb4_bin = 'DebitCard'     THEN 'Debit Card'
        WHEN Payment_Method COLLATE utf8mb4_bin = 'paypal'        THEN 'PayPal'
        WHEN Payment_Method COLLATE utf8mb4_bin = 'Bank transfer' THEN 'Bank Transfer'
    END
WHERE Payment_Method COLLATE utf8mb4_bin IN ('credit card', 'DebitCard', 'paypal', 'Bank transfer')
  AND row_id > 0;

-- Check C Validation 
SELECT
    COUNT(DISTINCT Customer_Gender  COLLATE utf8mb4_bin) AS gender_exact,   COUNT(DISTINCT Customer_Gender)  AS gender_ci,
    COUNT(DISTINCT Customer_Segment COLLATE utf8mb4_bin) AS segment_exact,  COUNT(DISTINCT Customer_Segment) AS segment_ci,
    COUNT(DISTINCT Sales_Channel    COLLATE utf8mb4_bin) AS channel_exact,  COUNT(DISTINCT Sales_Channel)    AS channel_ci,
    COUNT(DISTINCT Country          COLLATE utf8mb4_bin) AS country_exact,  COUNT(DISTINCT Country)          AS country_ci,
    COUNT(DISTINCT Region           COLLATE utf8mb4_bin) AS region_exact,   COUNT(DISTINCT Region)           AS region_ci,
    COUNT(DISTINCT City             COLLATE utf8mb4_bin) AS city_exact,     COUNT(DISTINCT City)             AS city_ci,
    COUNT(DISTINCT Product_Category COLLATE utf8mb4_bin) AS category_exact, COUNT(DISTINCT Product_Category) AS category_ci,
    COUNT(DISTINCT Payment_Method   COLLATE utf8mb4_bin) AS payment_exact,  COUNT(DISTINCT Payment_Method)   AS payment_ci,
    COUNT(DISTINCT Order_Status     COLLATE utf8mb4_bin) AS status_exact,   COUNT(DISTINCT Order_Status)     AS status_ci,
    COUNT(DISTINCT Shipping_Method  COLLATE utf8mb4_bin) AS shipping_exact, COUNT(DISTINCT Shipping_Method)  AS shipping_ci
FROM sales_raw_staging;

-- Check D
-- Extra Spaces
SELECT
    SUM(CHAR_LENGTH(Region)           <> CHAR_LENGTH(TRIM(Region)))           AS region_spaces,
    SUM(CHAR_LENGTH(Customer_Gender)  <> CHAR_LENGTH(TRIM(Customer_Gender)))  AS gender_spaces,
    SUM(CHAR_LENGTH(Product_Category) <> CHAR_LENGTH(TRIM(Product_Category))) AS category_spaces,
    SUM(CHAR_LENGTH(Payment_Method)   <> CHAR_LENGTH(TRIM(Payment_Method)))   AS payment_spaces,
    SUM(CHAR_LENGTH(Order_Status)     <> CHAR_LENGTH(TRIM(Order_Status)))     AS status_spaces,
    SUM(CHAR_LENGTH(Customer_Name)    <> CHAR_LENGTH(TRIM(Customer_Name)))    AS name_spaces,
    SUM(CHAR_LENGTH(Product_Name)     <> CHAR_LENGTH(TRIM(Product_Name)))     AS product_spaces
FROM sales_raw_staging;

-- =================================== Step 10: Do the numbers add up? =======================================

-- E1: rows with a quantity of 0 or less
SELECT Transaction_ID, Quantity, Unit_Price, Discount_Percentage, Sales_Amount 
FROM sales_raw_staging
WHERE Quantity <= 0;

-- E1 Verify
SELECT Transaction_ID, Quantity, Sales_Amount,
       ROUND(Sales_Amount / (Unit_Price * (1 - Discount_Percentage / 100)), 2) AS implied_quantity,
       Return_Flag
FROM sales_raw_staging
WHERE Quantity <= 0;

-- E1 fix
UPDATE sales_raw_staging
SET Quantity = ROUND(Sales_Amount / ( Unit_Price * (1 - Discount_Percentage / 100)))
WHERE Transaction_ID IN ('T02001127', 'T02006553', 'T02011209', 'T02000865',
                         'T02001631', 'T02004207', 'T02016129', 'T02008683')
  AND Quantity <= 0;

-- E2 how many rows break the Sales_Amount rule?
SELECT COUNT(*) AS sales_mismatch
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10;

SELECT Transaction_ID, Quantity, Unit_Price, Discount_Percentage, Sales_Amount,
       Cost_Amount, Profit,
       ROUND(Quantity * Unit_Price * (1 - Discount_Percentage / 100), 2) AS expected_sales,
       ROUND(Cost_Amount + Profit, 2) AS cost_plus_profit
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10;

-- Check E2
SELECT
    CASE
        WHEN ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
         AND ABS(Cost_Amount + Profit
                 - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) <= 0.05
            THEN 'Sales_Amount is wrong'
        WHEN ABS(Sales_Amount - Cost_Amount - Profit) <= 0.02
            THEN 'Unit_Price or Discount is wrong'
        ELSE 'Other'
    END AS diagnosis,
    COUNT(*) AS row_count
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10
GROUP BY diagnosis;

-- Preview
SELECT COUNT(*) AS rows_to_fix
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
	AND ABS(Cost_Amount + Profit - Quantity * Unit_Price * (1- Discount_Percentage / 100)) <= 0.05
    AND ABS(Sales_Amount - Quantity * Unit_Price * (1- Discount_Percentage / 100)) > 0.10;

-- E2 fix for Sales Amount is wrong
UPDATE sales_raw_staging
SET Sales_Amount = ROUND(Cost_Amount + Profit, 2)
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
	AND ABS(Cost_Amount + Profit - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) <= 0.05
    AND ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10
    AND row_id > 0;
    
-- E2 check Unit_Price or Discount is wrong
SELECT Transaction_ID, Quantity, Unit_Price, Discount_Percentage, Sales_Amount, Cost_Amount, Profit
FROM sales_raw_staging
WHERE Transaction_ID IN ('T02013939', 'T02017824', 'T02015860', 'T02014305', 'T02006726');

-- E2 Fix 
UPDATE sales_raw_staging SET Unit_Price = 871.98 WHERE Transaction_ID = 'T02013939';
UPDATE sales_raw_staging SET Unit_Price = 484.28 WHERE Transaction_ID = 'T02017824';
UPDATE sales_raw_staging SET Unit_Price = 58.81  WHERE Transaction_ID = 'T02015860';
UPDATE sales_raw_staging SET Discount_Percentage = 0  WHERE Transaction_ID = 'T02014305';
UPDATE sales_raw_staging SET Discount_Percentage = 10 WHERE Transaction_ID = 'T02006726';

UPDATE sales_raw_staging SET Unit_Price = 871.98 WHERE Transaction_ID = 'T02013939';
UPDATE sales_raw_staging SET Discount_Percentage = 0  WHERE Transaction_ID = 'T02014305';
UPDATE sales_raw_staging SET Discount_Percentage = 10 WHERE Transaction_ID = 'T02006726';
UPDATE sales_raw_staging SET Unit_Price = 58.81 WHERE Transaction_ID = 'T02015860';

UPDATE sales_raw_staging SET Unit_Price = 871.98 WHERE Transaction_ID = 'T02013939';
UPDATE sales_raw_staging SET Discount_Percentage = 0  WHERE Transaction_ID = 'T02014305';
UPDATE sales_raw_staging SET Discount_Percentage = 10 WHERE Transaction_ID = 'T02006726';

UPDATE sales_raw_staging
SET Unit_Price = CASE
        WHEN Transaction_ID = 'T02013939' THEN 871.98
        ELSE Unit_Price
    END,
    Discount_Percentage = CASE
        WHEN Transaction_ID = 'T02014305' THEN 0
        WHEN Transaction_ID = 'T02006726' THEN 10
        ELSE Discount_Percentage
    END
WHERE Transaction_ID IN ('T02013939', 'T02014305', 'T02006726');

-- E3 how many rows break the Profit rule?
SELECT COUNT(*) AS profit_mismatch
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02;

-- E3 Checking
SELECT Transaction_ID, Sales_Amount, Cost_Amount, Profit,
	ROUND(Sales_Amount - Cost_Amount, 2)            AS expected_profit,
    ROUND(Profit - (Sales_Amount - Cost_Amount), 2) AS profit_error,
    ROUND(Cost_Amount / Sales_Amount, 2)            AS cost_ratio
    FROM sales_raw_staging
    WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
    ORDER BY ABS(Profit - (Sales_Amount - Cost_Amount)) DESC; 

-- E3 Preview
SELECT COUNT(*) AS rows_to_fix
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02;

UPDATE sales_raw_staging
SET Profit = ROUND(Sales_Amount - Cost_Amount, 2)
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02
	AND row_id > 0;

-- E4 unusual customer ages
SELECT Customer_Age, COUNT(*) AS row_count
FROM sales_raw_staging
WHERE Customer_Age < 18 OR Customer_Age > 90
GROUP BY Customer_Age
ORDER BY Customer_Age;

-- E4 Check
-- Does every customer have only one age (expect 4 customers with more than one)
SELECT COUNT(*) AS customers_with_several_ages
FROM (
		SELECT Customer_ID
        FROM sales_raw_staging
        WHERE Customer_Age IS NOT NULL
        GROUP BY Customer_ID
        HAVING COUNT(DISTINCT Customer_Age) > 1
	 ) AS t;
     
     
-- What ages do these four customers have?
		SELECT Customer_ID, Customer_Age,
        COUNT(*) AS orders
        FROM sales_raw_staging
        WHERE Customer_ID IN ('C02947', 'C03959', 'C00821', 'C03672')
        GROUP BY Customer_ID, Customer_Age
        ORDER BY Customer_ID, Customer_Age;

-- E4 fix/update
UPDATE sales_raw_staging
SET Customer_Age = CASE
		WHEN Transaction_ID  = 'T02003795' THEN 35
        WHEN Transaction_ID  = 'T02004171' THEN 41
        WHEN Transaction_ID  = 'T02010919' THEN 27
        WHEN Transaction_ID  = 'T02002935' THEN 60
        END 
        WHERE Transaction_ID IN ('T02003795', 'T02004171', 'T02010919', 'T02002935');
        
-- Step 10e
-- The 216 missing ages
-- Check
-- Does every customer have only one age? (expect 0)
SELECT COUNT(*) AS
customers_with_several_ages
FROM (
	SELECT Customer_ID
	FROM sales_raw_staging
    WHERE Customer_Age IS NOT NULL
    GROUP BY Customer_ID
    HAVING COUNT(DISTINCT Customer_Age) > 1
    ) AS t;
    
-- How many missing ages could be filled (expect about 199)
SELECT COUNT(*) AS recoverable_rows
FROM sales_raw_staging s
JOIN (
		SELECT Customer_ID,
        MAX(Customer_Age) AS known_age
        FROM sales_raw_staging
        WHERE Customer_Age IS NOT NULL
        GROUP BY Customer_ID
	 ) k ON K.Customer_ID = s.Customer_ID
     WHERE s.Customer_Age IS NULL;
     
-- update recoverable ages
UPDATE sales_raw_staging s
JOIN (
		SELECT Customer_ID, 
        MAX(Customer_Age) AS known_age
        FROM sales_raw_staging
        WHERE Customer_Age IS NOT NULL
        GROUP BY Customer_ID
	) k ON k.Customer_ID = s.Customer_ID
    SET s.Customer_Age = k.known_age
    WHERE s.Customer_Age IS NULL
		AND s.row_id > 0;

SELECT COUNT(*) AS still_missing
FROM sales_raw_staging
WHERE Customer_Age IS NULL;

-- step 10f Names and genders, with the same method
-- Does each customer have only one name and one gender? (expect 0 and 0)
SELECT
    (SELECT COUNT(*) FROM (
        SELECT Customer_ID FROM sales_raw_staging
        WHERE Customer_Name IS NOT NULL
        GROUP BY Customer_ID HAVING COUNT(DISTINCT Customer_Name) > 1) a) AS customers_several_names,
    (SELECT COUNT(*) FROM (
        SELECT Customer_ID FROM sales_raw_staging
        WHERE Customer_Gender IS NOT NULL
        GROUP BY Customer_ID HAVING COUNT(DISTINCT Customer_Gender) > 1) b) AS customers_several_genders;

-- How many blanks could be filled? (expect about 102 and 156)
SELECT SUM(s.Customer_Name   IS NULL AND k.known_name   IS NOT NULL) AS names_fillable,
       SUM(s.Customer_Gender IS NULL AND k.known_gender IS NOT NULL) AS genders_fillable
FROM sales_raw_staging s
JOIN (
    SELECT Customer_ID, MAX(Customer_Name) AS known_name, MAX(Customer_Gender) AS known_gender
    FROM sales_raw_staging
    GROUP BY Customer_ID
) k ON k.Customer_ID = s.Customer_ID;

-- Update
UPDATE sales_raw_staging s
JOIN (
    SELECT Customer_ID, MAX(Customer_Name) AS known_name, MAX(Customer_Gender) AS known_gender
    FROM sales_raw_staging
    GROUP BY Customer_ID
) k ON k.Customer_ID = s.Customer_ID
SET s.Customer_Name   = COALESCE(s.Customer_Name,   k.known_name),
    s.Customer_Gender = COALESCE(s.Customer_Gender, k.known_gender)
WHERE (s.Customer_Name IS NULL OR s.Customer_Gender IS NULL)
  AND s.row_id > 0;
  
  SELECT SUM(Customer_Name IS NULL)   AS names_missing,
       SUM(Customer_Gender IS NULL) AS genders_missing
FROM sales_raw_staging;

-- Step 11: Convert the money columns to DECIMAL(10,2)
-- Create backup table
CREATE TABLE sales_staging_checkpoint AS
SELECT * FROM sales_raw_staging;

-- Step 1: Check that nothing has more than 2 decimals
SELECT COUNT(*) AS values_over_2_decimals
FROM sales_raw_staging
WHERE Unit_Price   <> ROUND(Unit_Price, 2)
   OR Sales_Amount <> ROUND(Sales_Amount, 2)
   OR Cost_Amount  <> ROUND(Cost_Amount, 2)
   OR Profit       <> ROUND(Profit, 2);
   
-- Step 2: Convert
ALTER TABLE sales_raw_staging
    MODIFY Unit_Price   DECIMAL(10,2),
    MODIFY Sales_Amount DECIMAL(10,2),
    MODIFY Cost_Amount  DECIMAL(10,2),
    MODIFY Profit       DECIMAL(10,2);

-- Step 3: Validate
-- Totals before and after should be identical
SELECT
    (SELECT ROUND(SUM(Sales_Amount), 2) FROM sales_raw_staging)     AS sales_after,
    (SELECT ROUND(SUM(Sales_Amount), 2) FROM sales_staging_checkpoint) AS sales_before,
    (SELECT ROUND(SUM(Profit), 2) FROM sales_raw_staging)           AS profit_after,
    (SELECT ROUND(SUM(Profit), 2) FROM sales_staging_checkpoint)    AS profit_before;

DESCRIBE sales_raw_staging;

SELECT COUNT(*) AS sales_mismatch
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10;

SELECT COUNT(*) AS profit_mismatch
FROM sales_raw_staging
WHERE ABS(Sales_Amount - Cost_Amount - Profit) > 0.02;

-- Step 12: Product names
-- Does each product have only one name? (expect 0)
SELECT COUNT(*) AS products_with_several_names
FROM (
    SELECT Product_ID
    FROM sales_raw_staging
    WHERE Product_Name IS NOT NULL
    GROUP BY Product_ID
    HAVING COUNT(DISTINCT Product_Name) > 1
) AS t;

-- Products and missing names (expect 28 products and 144 missing)
SELECT COUNT(DISTINCT Product_ID) AS products,
       SUM(Product_Name IS NULL)  AS missing_names
FROM sales_raw_staging;

-- fix
UPDATE sales_raw_staging s
JOIN (
    SELECT Product_ID, MAX(Product_Name) AS known_name
    FROM sales_raw_staging
    WHERE Product_Name IS NOT NULL
    GROUP BY Product_ID
) k ON k.Product_ID = s.Product_ID
SET s.Product_Name = k.known_name
WHERE s.Product_Name IS NULL
  AND s.row_id > 0;
  
SELECT SUM(Product_Name IS NULL) AS names_missing FROM sales_raw_staging;
SELECT SUM(Promotion_Code IS NULL) AS promo_missing FROM sales_raw_staging;

-- Step 13: Final data-quality scorecard (read-only)
-- Check 1: Core rules in one row
SELECT
    COUNT(*)                                   AS total_rows,
    COUNT(DISTINCT Transaction_ID)             AS unique_ids,
    SUM(Quantity <= 0)                         AS bad_quantity,
    SUM(ABS(Sales_Amount - Quantity * Unit_Price * (1 - Discount_Percentage / 100)) > 0.10) AS sales_rule_breaks,
    SUM(ABS(Sales_Amount - Cost_Amount - Profit) > 0.02) AS profit_rule_breaks,
    SUM(YEAR(Order_Date) <> Order_Year)        AS year_mismatch,
    MIN(Order_Date)                            AS first_date,
    MAX(Order_Date)                            AS last_date,
    MIN(Customer_Age)                          AS youngest,
    MAX(Customer_Age)                          AS oldest,
    MIN(Discount_Percentage)                   AS min_discount,
    MAX(Discount_Percentage)                   AS max_discount
FROM sales_raw_staging;

-- Check 2: The NULLs that are left
SELECT
    SUM(Customer_Name   IS NULL) AS name_null,
    SUM(Customer_Age    IS NULL) AS age_null,
    SUM(Customer_Gender IS NULL) AS gender_null,
    SUM(Product_Name    IS NULL) AS product_null,
    SUM(Payment_Method  IS NULL) AS payment_null,
    SUM(Delivery_Days   IS NULL) AS days_null,
    SUM(Customer_Rating IS NULL) AS rating_null,
    SUM(Inventory_Level IS NULL) AS inventory_null,
    SUM(Return_Reason   IS NULL) AS return_null,
    SUM(Promotion_Code  IS NULL) AS promo_null
FROM sales_raw_staging;

-- Check 3: Fields that must never be empty
SELECT COUNT(*) AS rows_with_missing_key_fields
FROM sales_raw_staging
WHERE Transaction_ID IS NULL OR Order_ID IS NULL OR Customer_ID IS NULL
   OR Order_Date IS NULL OR Order_Time IS NULL OR Product_ID IS NULL
   OR Product_Category IS NULL OR Quantity IS NULL OR Unit_Price IS NULL
   OR Discount_Percentage IS NULL OR Sales_Amount IS NULL OR Cost_Amount IS NULL
   OR Profit IS NULL OR Order_Year IS NULL;
   
-- 1. Make the final table from the cleaned working table
CREATE TABLE sales_clean 
AS SELECT * FROM sales_raw_staging;

-- 2. Remove the helper column
ALTER TABLE sales_clean DROP COLUMN row_id;

-- 3. Make Transaction_ID the primary key
ALTER TABLE sales_clean
	MODIFY Transaction_ID VARCHAR(10) NOT NULL,
	ADD PRIMARY KEY (Transaction_ID);
    
-- 18 rows
SELECT COUNT(*) AS total_rows 
FROM sales_clean;
-- 36 Columns, no row_id, Transaction_ID marked PRI
DESCRIBE sales_clean;

-- Control totals to compare with Power BI later
SELECT COUNT(*)                AS total_rows,
SUM(Quantity)                  AS total_units,
SUM(Sales_Amount)              AS total_sales,
SUM(Cost_Amount)               AS total_cost,
SUM(Profit)                    AS total_Profit,
ROUND(AVG(Customer_Rating), 2) AS average_rating
FROM sales_clean




