-- ============================================================================
-- TASK 1: COMPLETE SCHEMA DESIGN & IMPLEMENTATION
-- ============================================================================

-- Step 1: Design the Base Dimension Tables
CREATE TABLE users (
    user_id VARCHAR(50) NOT NULL,
    name VARCHAR(255) NOT NULL,
    email VARCHAR(255) NOT NULL,
    CONSTRAINT pk_users PRIMARY KEY (user_id),
    CONSTRAINT uq_users_email UNIQUE (email)
);

CREATE TABLE products (
    product_id VARCHAR(50) NOT NULL,
    product_name VARCHAR(255) NOT NULL,
    category VARCHAR(100) NOT NULL,
    brand VARCHAR(100) NOT NULL,
    price DECIMAL(10, 2) NOT NULL,
    rating FLOAT NULL,
    CONSTRAINT pk_products PRIMARY KEY (product_id),
    CONSTRAINT chk_products_price CHECK (price > 0),
    CONSTRAINT chk_products_rating CHECK (
        rating >= 0
        AND rating <= 5
    )
);

-- Step 2: Implement the Partitioned Orders Architecture
CREATE TYPE order_status_enum AS ENUM ('shipped', 'processing', 'completed', 'cancelled', 'returned');

CREATE TABLE orders (
    order_id VARCHAR(50) NOT NULL,
    user_id VARCHAR(50) NOT NULL REFERENCES users (user_id) ON DELETE CASCADE,
    order_date TIMESTAMP NOT NULL,
    order_status order_status_enum NOT NULL,
    PRIMARY KEY (order_id, order_date)
)
PARTITION BY
    RANGE (order_date);

CREATE TABLE orders_2024 PARTITION OF orders FOR
VALUES
FROM ('2024-01-01 00:00:00') TO ('2025-01-01 00:00:00');

CREATE TABLE orders_2025 PARTITION OF orders FOR
VALUES
FROM ('2025-01-01 00:00:00') TO ('2026-01-01 00:00:00');

-- Step 3: Design the Dependent Fact Table
CREATE TABLE order_items (
    order_item_id VARCHAR(50) NOT NULL,
    order_id VARCHAR(50) NOT NULL,
    order_date TIMESTAMP NOT NULL,
    product_id VARCHAR(50) NOT NULL REFERENCES products (product_id) ON DELETE RESTRICT,
    quantity INTEGER NOT NULL,
    item_price DECIMAL(10, 2) NOT NULL,
    CONSTRAINT pk_order_items PRIMARY KEY (order_item_id),
    CONSTRAINT chk_order_items_quantity CHECK (quantity > 0),
    CONSTRAINT chk_order_items_price CHECK (item_price >= 0),
    CONSTRAINT fk_order_items_to_orders FOREIGN KEY (order_id, order_date) REFERENCES orders (order_id, order_date) ON DELETE CASCADE
);

-- ============================================================================
-- TASK 2: DATA INGESTION & ARCHITECTURE VERIFICATION
-- ============================================================================

-- Step 2: Structure & Performance Verification
-- 1. Verify Data Existence and Partition Distribution
SELECT 'users' AS layer, count(*)
FROM users
UNION ALL
SELECT 'products' AS layer, count(*)
FROM products
UNION ALL
SELECT 'orders (master table)' AS layer, count(*)
FROM orders
UNION ALL
SELECT 'orders_2024 (child partition)' AS layer, count(*)
FROM orders_2024
UNION ALL
SELECT 'orders_2025 (child partition)' AS layer, count(*)
FROM orders_2025
UNION ALL
SELECT 'order_items' AS layer, count(*)
FROM order_items;

-- 2. Verify Performance Optimization using EXPLAIN ANALYZE
EXPLAIN ANALYZE
SELECT *
FROM orders
WHERE
    order_date >= '2024-06-01 00:00:00'
    AND order_date < '2024-07-01 00:00:00';

-- ============================================================================
-- TASK 3: DATA STAGING & REPORTING VIA TEMPORARY TABLES
-- ============================================================================

-- Step 1: Stage the High-Risk Transactions
CREATE TEMPORARY TABLE temp_revenue_risks AS
SELECT order_id
FROM orders
WHERE
    order_date >= '2025-01-01 00:00:00'
    AND order_date < '2026-01-01 00:00:00'
    AND order_status IN ('cancelled', 'returned');

-- Step 2: Verify and Generate the Lost Revenue Report
SELECT
    category,
    SUM(quantity * item_price) AS lost_revenue,
    COUNT(DISTINCT order_id) AS impacted_orders
FROM
    temp_revenue_risks
    JOIN order_items USING (order_id)
    JOIN products USING (product_id)
GROUP BY
    category
ORDER BY lost_revenue DESC;

-- ============================================================================
-- TASK 4: DYNAMIC VIEWS VS. MATERIALIZED VIEWS
-- ============================================================================

-- Step 1: Create the Reporting Structures
CREATE VIEW v_brand_summary AS
SELECT
    brand,
    SUM(quantity) AS total_units_sold,
    SUM(quantity * item_price) AS total_revenue
FROM order_items
    JOIN products USING (product_id)
GROUP BY
    brand;

CREATE MATERIALIZED VIEW mv_brand_summary AS
SELECT
    brand,
    SUM(quantity) AS total_units_sold,
    SUM(quantity * item_price) AS total_revenue
FROM order_items
    JOIN products USING (product_id)
GROUP BY
    brand;

-- Step 2: Establish the Data Baseline
SELECT 'Standard View Row Count' AS metric_type, COUNT(*) AS total_rows
FROM v_brand_summary
UNION ALL
SELECT 'Materialized View Row Count', COUNT(*)
FROM mv_brand_summary;

-- Step 3: Add New Data Record
INSERT INTO
    users (user_id, name, email)
VALUES (
        'usr_willow_test',
        'Willow Tester',
        'willow.test@example.com'
    );

INSERT INTO
    orders (
        order_id,
        user_id,
        order_date,
        order_status
    )
VALUES (
        'ord_willow_test',
        'usr_willow_test',
        '2025-06-01 10:00:00',
        'completed'
    );

INSERT INTO
    products (
        product_id,
        product_name,
        category,
        brand,
        price,
        rating
    )
VALUES (
        'prod_willow_test',
        'Willow Eco Desk',
        'Furniture',
        'Willow',
        250.00,
        5.0
    );

INSERT INTO
    order_items (
        order_item_id,
        order_id,
        order_date,
        product_id,
        quantity,
        item_price
    )
VALUES (
        'item_willow_test',
        'ord_willow_test',
        '2025-06-01 10:00:00',
        'prod_willow_test',
        1,
        250.00
    );

-- Step 4: Compare Sync Behavior
SELECT 'Standard View Row Count' AS metric_type, COUNT(*) AS total_rows
FROM v_brand_summary
UNION ALL
SELECT 'Materialized View Row Count', COUNT(*)
FROM mv_brand_summary;

-- Step 5: Refresh the Cache and Verify Synchronization
REFRESH MATERIALIZED VIEW mv_brand_summary;

-- Final Verification Check
SELECT 'Standard View Row Count' AS metric_type, COUNT(*) AS total_rows
FROM v_brand_summary
UNION ALL
SELECT 'Materialized View Row Count', COUNT(*)
FROM mv_brand_summary;