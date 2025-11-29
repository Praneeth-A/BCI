# Blinkit City Insights - SQL Project

## Project Overview

This project contains SQL queries and scripts for analyzing Blinkit (a quick commerce platform) data at the city level. The project creates a comprehensive data warehouse that processes raw scraping data to generate insights about inventory, pricing, and sales across different cities.

## Project Structure

```
dcluttr/
├── README.md                              # This file
├── Sql_Queries.sql                        # Main SQL script with database setup and transformations
├── blinkit_city_insights.csv              # Output: Processed insights dataset
└── Raw input data - SQL Task/             # Input data folder
    ├── all_blinkit_category_scraping_stream.csv  # Time-series product data
    ├── blinkit_categories.csv                    # Category hierarchy
    └── blinkit_city_map.csv                      # Store to city mapping
```

## Data Dictionary

### Input Tables

#### 1. **all_blinkit_category_scraping_stream**
Time-series data of products across Blinkit stores with inventory and pricing information.

| Column | Type | Description |
|--------|------|-------------|
| created_at | DATETIME | Timestamp of the record |
| l1_category_id | INT | Level 1 category ID |
| l2_category_id | INT | Level 2 category ID |
| store_id | INT | Unique store identifier |
| sku_id | INT | Stock Keeping Unit ID |
| sku_name | VARCHAR | Product name |
| selling_price | DECIMAL | Selling price of the product |
| mrp | DECIMAL | Maximum Retail Price |
| inventory | INT | Current inventory count |
| image_url | VARCHAR | Product image URL |
| brand_id | INT | Brand identifier |
| brand | VARCHAR | Brand name |
| unit | VARCHAR | Unit of measurement |

#### 2. **blinkit_categories**
Hierarchical category information for products.

| Column | Type | Description |
|--------|------|-------------|
| l1_category | VARCHAR | Level 1 (main) category name |
| l1_category_id | INT | Level 1 category ID |
| l2_category | VARCHAR | Level 2 (sub) category name |
| l2_category_id | INT | Level 2 category ID (Primary Key) |

#### 3. **blinkit_city_map**
Mapping between stores and cities.

| Column | Type | Description |
|--------|------|-------------|
| store_id | INT | Unique store identifier (Primary Key) |
| city_name | VARCHAR | City name |

### Output Table

#### **blinkit_city_insights**
Derived insights table with aggregated metrics per date, product, and city.

| Column | Type | Description |
|--------|------|-------------|
| date | DATE | Date of the record |
| brand_id | INT | Brand identifier |
| brand | VARCHAR | Brand name |
| image_url | VARCHAR | Product image URL |
| city_name | VARCHAR | City name |
| sku_id | INT | Stock Keeping Unit ID |
| sku_name | VARCHAR | Product name |
| category_id | INT | Level 1 category ID |
| category_name | VARCHAR | Level 1 category name |
| sub_category_id | INT | Level 2 category ID |
| sub_category_name | VARCHAR | Level 2 category name |
| est_qty_sold | DECIMAL | Estimated quantity sold in the interval |
| est_sales_sp | DECIMAL | Estimated sales at selling price |
| est_sales_mrp | DECIMAL | Estimated sales at MRP |
| listed_ds_count | INT | Number of distribution centers listing this SKU in the city |
| ds_count | INT | Total distribution centers in the city on that date |
| wt_osa | DECIMAL | Weighted Out-of-Stock Availability (in stock / total stores) |
| wt_osa_ls | DECIMAL | Weighted OSA for listed stores only |
| mrp | DECIMAL | Maximum Retail Price |
| sp | DECIMAL | Selling Price |
| discount | DECIMAL | Discount percentage |

## Setup Instructions

### Prerequisites
- MySQL Server (or compatible SQL database)
- Access to the CSV input files in the `Raw input data - SQL Task/` folder

### Steps to Execute

1. **Create the database and tables:**
   ```sql
   -- Run the initial section of Sql_Queries.sql to create database and tables
   ```

2. **Load the input data:**
   - Update the file paths in the `LOAD DATA LOCAL INFILE` statements to point to your CSV files
   - Execute the data loading section

3. **Create temporary tables and final insights:**
   - Execute the remaining queries to generate the derived insights table

4. **Export results:**
   - The final `SELECT INTO OUTFILE` statement exports data to `blinkit_city_insights.csv`
   - Update the file path as needed

## Key Features

### Database Structure
- **Foreign Key Constraints**: Ensures referential integrity between tables
- **CASCADE Delete Rules**: Automatic cleanup when referenced records are deleted
- **Indexes**: Optimized for common join and aggregation patterns

### Data Processing Pipeline

1. **Filtering**: Removes stores not in the city map
2. **Sales Calculation**: Estimates quantity sold based on inventory changes
3. **Aggregation**: 
   - Sales aggregation per date, SKU, and city
   - Inventory tracking per date, SKU, and store
   - Stock availability metrics
   - Price mode calculations (both selling price and MRP)
4. **Join & Enrichment**: Combines all metrics with category and brand information

### Calculations

- **est_qty_sold_interval**: Derived from inventory differences between time periods
- **est_sales_sp**: Estimated sales value using selling price
- **est_sales_mrp**: Estimated sales value using MRP
- **wt_osa**: Weighted Out-of-Stock Availability = In Stock Count / Total Stores
- **Discount**: (MRP - Selling Price) / MRP

## SQL Query Highlights

### Indexes
```
idx_sku_store_created - For time-series queries
idx_created_sku_store - For chronological processing
idx_store - For store lookups
idx_l2_category - For category joins
```

### Window Functions Used
- `ROW_NUMBER()`: For finding latest inventory per date and modal prices

### Aggregations
- `SUM()` - Total sales calculations
- `COUNT(DISTINCT)` - Unique store counts
- `MAX()` - Latest product information

## Output

The final output `blinkit_city_insights.csv` contains city-level business intelligence metrics for each product-date combination, enabling analysis of:
- Sales trends across cities
- Inventory availability patterns
- Pricing strategies and discounts
- Market penetration (distribution center reach)
- Product performance by category

## Notes

- All monetary values are in decimal format with 2 decimal places
- Dates are stored as DATE type (not DATETIME)
- The query uses user variables for sequential processing to estimate sales
- NULL values are excluded from the final insights table

## Author

Created as part of the dcluttr internship project.

---

**Last Updated**: November 2025
