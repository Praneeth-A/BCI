CREATE DATABASE IF NOT EXISTS dcluttr;


CREATE TABLE IF NOT EXISTS blinkit_categories (
    l1_category VARCHAR(255),
    l1_category_id INT,
    l2_category VARCHAR(255),
    l2_category_id INT,
    PRIMARY KEY (l2_category_id)
);

CREATE TABLE IF NOT EXISTS blinkit_city_map (
    store_id INT,
    city_name VARCHAR(255),
    PRIMARY KEY (store_id)
);

USE dcluttr;CREATE TABLE IF NOT EXISTS all_blinkit_category_scraping_stream (
    created_at DATETIME,
    l1_category_id INT,
    l2_category_id INT,
    store_id INT,
    sku_id INT,
    sku_name VARCHAR(255),
    selling_price DECIMAL(10,2),
    mrp DECIMAL(10,2),
    inventory INT,
    image_url VARCHAR(255),
    brand_id INT,
    brand VARCHAR(255),
    unit VARCHAR(255),
    PRIMARY KEY (created_at, sku_id, store_id),
);

-- Add constraint for l2_category_id linking to blinkit_categories
ALTER TABLE all_blinkit_category_scraping_stream
ADD CONSTRAINT fk_l2_category
FOREIGN KEY (l2_category_id) 
REFERENCES blinkit_categories(l2_category_id)
ON DELETE CASCADE; -- This is the CASCADE rule

-- Add constraint for store_id linking to blinkit_city_map
ALTER TABLE all_blinkit_category_scraping_stream
ADD CONSTRAINT fk_store_id
FOREIGN KEY (store_id) 
REFERENCES blinkit_city_map(store_id)
ON DELETE CASCADE; -- This is the CASCADE rule

SET GLOBAL local_infile = true;

LOAD DATA LOCAL INFILE 'C:\path\to\all_blinkit_category_scraping_stream.csv'
INTO TABLE all_blinkit_category_scraping_stream
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(created_at, l1_category_id, l2_category_id, store_id, sku_id, sku_name, selling_price, mrp, inventory, image_url, brand_id, brand, unit);

LOAD DATA LOCAL INFILE 'C:\path\to\blinkit_categories.csv'
INTO TABLE blinkit_categories
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(l1_category, l1_category_id, l2_category, l2_category_id);

LOAD DATA LOCAL INFILE 'C:\path\to\blinkit_city_map.csv'
INTO TABLE blinkit_city_map
FIELDS TERMINATED BY ','
ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(store_id, city_name);

DELETE FROM blinkit_city_map WHERE city_name IS NULL;

-- First, add necessary indexes to the base tables for efficiency (assuming they don't exist yet).
-- These are based on frequent joins, groups, and orders.
ALTER TABLE all_blinkit_category_scraping_stream
ADD INDEX idx_sku_store_created (sku_id, store_id, created_at),
ADD INDEX idx_created_sku_store (created_at, sku_id, store_id),
ADD INDEX idx_store (store_id),
ADD INDEX idx_l2_category (l2_category_id);-- No need for additional indexes on blinkit_categories or blinkit_city_map as they have PKs.

-- Now, create a filtered version of the large table to exclude stores not in city_map early.
-- This reduces the dataset size for all subsequent operations.

CREATE TEMPORARY TABLE temp_filtered_stream AS
SELECT s.*
FROM all_blinkit_category_scraping_stream s
INNER JOIN blinkit_city_map c ON s.store_id = c.store_id;-- Add indexes to the temp table for faster processing in subsequent steps.

ALTER TABLE temp_filtered_stream
ADD INDEX idx_sku_store_created (sku_id, store_id, created_at),
ADD INDEX idx_created_sku_store (created_at, sku_id, store_id),
ADD INDEX idx_store (store_id);-- Compute the stream_sold with est_qty_sold_interval using user variables for sequential processing.

-- Reset variables first.
SET @cur_sku
 := 0;
SET @cur_store
 := 0;
SET @sold1
 := 0;
SET @sold2
 := 0;
SET @sold3
 := 0;
SET @cnt
 := 0;
SET @prev_inv
 := 0;
SET @sold
 := 0;
 
CREATE TEMPORARY TABLE temp_stream_sold AS
SELECT
    created_at,
    l1_category_id,
    l2_category_id,
    store_id,
    sku_id,
    sku_name,
    selling_price,
    mrp,
    inventory,
    image_url,
    brand_id,
    brand,
    unit,
    IF(@cur_sku
 != sku_id OR @cur_store
 != store_id,
       @sold
 := 0,
       IF(@prev_inv
 - inventory > 0,
          @sold
 := @prev_inv
 - inventory,
          IF(@cnt
 > 0, @sold
 := ROUND((@sold1
 + @sold2
 + @sold3
) / @cnt
), @sold
 := 0)
       )
    ) AS est_qty_sold_interval,
    IF(@cur_sku
 != sku_id OR @cur_store
 != store_id,
       @cnt
 := 0,
       @cnt
 := LEAST(@cnt
 + 1, 3)
    ) AS dummy_cnt,
    IF(@cur_sku
 != sku_id OR @cur_store
 != store_id,
       @sold3
 := 0,
       @sold3
 := @sold2

    ) AS dummy_sold3,
    IF(@cur_sku
 != sku_id OR @cur_store
 != store_id,
       @sold2
 := 0,
       @sold2
 := @sold1

    ) AS dummy_sold2,
    IF(@cur_sku
 != sku_id OR @cur_store
 != store_id,
       @sold1
 := 0,
       @sold1
 := @sold

    ) AS dummy_sold1,
    IF(@cur_sku
 != sku_id OR @cur_store
 != store_id,
       @prev_inv
 := inventory,
       @prev_inv
 := inventory
    ) AS dummy_prev_inv,
    @cur_sku
 := sku_id AS dummy_cur_sku,
    @cur_store
 := store_id AS dummy_cur_store
FROM temp_filtered_stream
ORDER BY sku_id, store_id, created_at;-- Add index for aggregations.

ALTER TABLE temp_stream_sold ADD INDEX idx_date_sku_store (created_at, sku_id, store_id);-- Compute sold_agg (est_qty_sold per date, sku, city).

CREATE TEMPORARY TABLE temp_sold_agg AS
SELECT
    DATE(s.created_at) AS date,
    s.sku_id,
    c.city_name,
    SUM(s.est_qty_sold_interval) AS est_qty_sold
FROM temp_stream_sold s
INNER JOIN blinkit_city_map c ON s.store_id = c.store_id
GROUP BY date, s.sku_id, c.city_name;-- Add index for joins.

ALTER TABLE temp_sold_agg ADD INDEX idx_date_sku_city (date, sku_id, city_name);-- Compute last_inv (latest inventory per date, sku, store).
CREATE TEMPORARY TABLE temp_last_inv AS
SELECT
    DATE(created_at) AS date,
    sku_id,
    store_id,
    inventory
FROM (
    SELECT
        created_at,
        sku_id,
        store_id,
        inventory,
        ROW_NUMBER() OVER (PARTITION BY DATE(created_at), sku_id, store_id ORDER BY created_at DESC) AS rn
    FROM temp_filtered_stream
) t
WHERE rn = 1;-- Add index.

ALTER TABLE temp_last_inv ADD INDEX idx_date_sku_store (date, sku_id, store_id);-- Compute osa_agg.

CREATE TEMPORARY TABLE temp_osa_agg AS
SELECT
    li.date,
    li.sku_id,
    c.city_name,
    COUNT(DISTINCT li.store_id) AS listed_ds_count,
    SUM(IF(li.inventory > 0, 1, 0)) AS in_stock_count
FROM temp_last_inv li
INNER JOIN blinkit_city_map c ON li.store_id = c.store_id
GROUP BY li.date, li.sku_id, c.city_name;-- Add index.

ALTER TABLE temp_osa_agg ADD INDEX idx_date_sku_city (date, sku_id, city_name);-- Compute ds_count_agg (total unique stores per date, city).

CREATE TEMPORARY TABLE temp_ds_count_agg AS
SELECT
    DATE(created_at) AS date,
    c.city_name,
    COUNT(DISTINCT s.store_id) AS ds_count
FROM temp_filtered_stream s
INNER JOIN blinkit_city_map c ON s.store_id = c.store_id
GROUP BY date, c.city_name;-- Add index.

ALTER TABLE temp_ds_count_agg ADD INDEX idx_date_city (date, city_name);-- Compute price_counts_sp for mode calculation.

CREATE TEMPORARY TABLE temp_price_counts_sp AS
SELECT
    DATE(created_at) AS date,
    sku_id,
    c.city_name,
    selling_price,
    COUNT(*) AS cnt
FROM temp_filtered_stream s
INNER JOIN blinkit_city_map c ON s.store_id = c.store_id
GROUP BY date, sku_id, c.city_name, selling_price;-- Compute mode_sp.

CREATE TEMPORARY TABLE temp_mode_sp AS
SELECT
    date,
    sku_id,
    city_name,
    selling_price AS sp
FROM (
    SELECT *,
        ROW_NUMBER() OVER (PARTITION BY date, sku_id, city_name ORDER BY cnt DESC, selling_price ASC) AS rn
    FROM temp_price_counts_sp
) t
WHERE rn = 1;-- Add index.

ALTER TABLE temp_mode_sp ADD INDEX idx_date_sku_city (date, sku_id, city_name);-- Compute price_counts_mrp.

CREATE TEMPORARY TABLE temp_price_counts_mrp AS
SELECT
    DATE(created_at) AS date,
    sku_id,
    c.city_name,
    mrp,
    COUNT(*) AS cnt
FROM temp_filtered_stream s
INNER JOIN blinkit_city_map c ON s.store_id = c.store_id
GROUP BY date, sku_id, c.city_name, mrp;-- Compute mode_mrp.

CREATE TEMPORARY TABLE temp_mode_mrp AS
SELECT
    date,
    sku_id,
    city_name,
    mrp
FROM (
    SELECT *,
        ROW_NUMBER() OVER (PARTITION BY date, sku_id, city_name ORDER BY cnt DESC, mrp ASC) AS rn
    FROM temp_price_counts_mrp
) t
WHERE rn = 1;-- Add index.

ALTER TABLE temp_mode_mrp ADD INDEX idx_date_sku_city (date, sku_id, city_name);-- Compute sku_info.

CREATE TEMPORARY TABLE temp_sku_info AS
SELECT
    sku_id,
    MAX(brand_id) AS brand_id,
    MAX(brand) AS brand,
    MAX(image_url) AS image_url,
    MAX(sku_name) AS sku_name,
    MAX(l2_category_id) AS sub_category_id
FROM temp_filtered_stream
GROUP BY sku_id;-- Add index.

ALTER TABLE temp_sku_info ADD INDEX idx_sku (sku_id);-- Finally, create the derived table by joining the temp tables.

CREATE TABLE IF NOT EXISTS blinkit_city_insights AS
SELECT
    sa.date,
    si.brand_id,
    si.brand,
    si.image_url,
    osa.city_name,  -- Using city_name as per schema (PK mentions city_id, but likely a typo)
    si.sku_id,
    si.sku_name,
    bc.l1_category_id AS category_id,
    bc.l1_category AS category_name,
    bc.l2_category_id AS sub_category_id,
    bc.l2_category AS sub_category_name,
    sa.est_qty_sold,
    sa.est_qty_sold * msp.sp AS est_sales_sp,
    sa.est_qty_sold * mmrp.mrp AS est_sales_mrp,
    osa.listed_ds_count,
    dsca.ds_count,
    (osa.in_stock_count * 1.0 / dsca.ds_count) AS wt_osa,
    (osa.in_stock_count * 1.0 / osa.listed_ds_count) AS wt_osa_ls,
    mmrp.mrp,
    msp.sp,
    ((mmrp.mrp - msp.sp) / mmrp.mrp) AS discount
FROM temp_sold_agg sa
INNER JOIN temp_osa_agg osa ON sa.date = osa.date AND sa.sku_id = osa.sku_id AND sa.city_name = osa.city_name
INNER JOIN temp_ds_count_agg dsca ON sa.date = dsca.date AND sa.city_name = dsca.city_name
INNER JOIN temp_mode_sp msp ON sa.date = msp.date AND sa.sku_id = msp.sku_id AND sa.city_name = msp.city_name
INNER JOIN temp_mode_mrp mmrp ON sa.date = mmrp.date AND sa.sku_id = mmrp.sku_id AND sa.city_name = msp.city_name
INNER JOIN temp_sku_info si ON sa.sku_id = si.sku_id
INNER JOIN blinkit_categories bc ON si.sub_category_id = bc.l2_category_id
WHERE sa.est_qty_sold IS NOT NULL;

-- Optionally, add primary key to the final table (assuming city_name is used instead of city_id).
ALTER TABLE blinkit_city_insights ADD PRIMARY KEY (date, sku_id, city_name);

-- Cleanup: Drop temp tables (optional, as they are temporary and will be dropped at session end).
DROP TEMPORARY TABLE IF EXISTS temp_filtered_stream, temp_stream_sold, temp_sold_agg, temp_last_inv, temp_osa_agg, temp_ds_count_agg, temp_price_counts_sp, temp_mode_sp, temp_price_counts_mrp, temp_mode_mrp, temp_sku_info;

(
  SELECT
    'date', 'brand_id', 'brand', 'image_url', 'city_name', 'sku_id', 'sku_name',
    'category_id', 'category_name', 'sub_category_id', 'sub_category_name',
    'est_qty_sold', 'est_sales_sp', 'est_sales_mrp',
    'listed_ds_count', 'ds_count', 'wt_osa', 'wt_osa_ls',
    'mrp', 'sp', 'discount'
  UNION ALL
  SELECT
    date, brand_id, brand, image_url, city_name, sku_id, sku_name,
    category_id, category_name, sub_category_id, sub_category_name,
    est_qty_sold, est_sales_sp, est_sales_mrp,
    listed_ds_count, ds_count, wt_osa, wt_osa_ls,
    mrp, sp, discount
  FROM blinkit_city_insights
)
INTO OUTFILE 'C:\path\to\blinkit_city_insights.csv'
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
LINES TERMINATED BY '\r\n';


