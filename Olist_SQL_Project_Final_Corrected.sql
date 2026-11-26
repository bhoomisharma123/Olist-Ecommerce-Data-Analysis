/*
Olist Brazilian E-Commerce Data Analysis
Reconstructed portfolio SQL script

IMPORTANT:
- This is a consolidated reconstruction of the completed analyses documented in the project notes.
- It is not claimed to be a byte-for-byte recovery of the earlier file.
- Select your Olist database in MySQL Workbench before running.
- Written for MySQL 8.0+.
- Table names expected: orders, order_items, customers, sellers, products,
  order_payments, order_reviews.
- Revenue means item-price value (SUM(order_items.price)), not profit.
- Freight is reported separately.
*/

-- =========================================================
-- 1. BASIC DATA UNDERSTANDING
-- =========================================================

-- 1.1 Row counts
SELECT 'orders' AS table_name, COUNT(*) AS total_rows FROM orders
UNION ALL
SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL
SELECT 'customers', COUNT(*) FROM customers
UNION ALL
SELECT 'products', COUNT(*) FROM products
UNION ALL
SELECT 'sellers', COUNT(*) FROM sellers
UNION ALL
SELECT 'order_payments', COUNT(*) FROM order_payments
UNION ALL
SELECT 'order_reviews', COUNT(*) FROM order_reviews;

-- 1.2 Item rows vs distinct orders represented in order_items
SELECT
    COUNT(*) AS order_item_rows,
    COUNT(DISTINCT order_id) AS distinct_orders
FROM order_items;

-- 1.3 Orders in orders table
SELECT COUNT(DISTINCT order_id) AS total_orders
FROM orders;

-- 1.4 Missing product category values
SELECT
    COUNT(*) AS total_products,
    SUM(CASE
        WHEN product_category_name IS NULL OR TRIM(product_category_name) = ''
        THEN 1 ELSE 0
    END) AS missing_category_products
FROM products;


-- =========================================================
-- 2. ORDER STATUS DISTRIBUTION
-- =========================================================

SELECT
    order_status,
    COUNT(DISTINCT order_id) AS total_orders
FROM orders
GROUP BY order_status
ORDER BY total_orders DESC;


-- =========================================================
-- 3. ITEM-PRICE VALUE AND DELIVERED REVENUE
-- =========================================================

-- 3.1 All-status item-price value
SELECT
    ROUND(SUM(oi.price), 2) AS all_status_item_price_value
FROM order_items oi;

-- 3.2 Delivered item-price value and delivered freight separately
SELECT
    ROUND(SUM(oi.price), 2) AS delivered_item_revenue,
    ROUND(SUM(oi.freight_value), 2) AS delivered_freight_value
FROM orders o
JOIN order_items oi
    ON o.order_id = oi.order_id
WHERE o.order_status = 'delivered';

-- 3.3 Difference between all-status and delivered item-price value
SELECT
    ROUND(
        (SELECT SUM(price) FROM order_items)
        -
        (SELECT SUM(oi.price)
         FROM orders o
         JOIN order_items oi ON o.order_id = oi.order_id
         WHERE o.order_status = 'delivered'),
        2
    ) AS item_price_value_outside_delivered_orders;


-- =========================================================
-- 4. STATE-WISE ITEM-PRICE VALUE (SELLER STATE)
-- =========================================================

SELECT
    s.seller_state,
    ROUND(SUM(oi.price), 2) AS item_price_value,
    ROUND(
        100.0 * SUM(oi.price) /
        (SELECT SUM(price) FROM order_items),
        2
    ) AS percentage_of_all_status_item_value
FROM order_items oi
JOIN sellers s
    ON oi.seller_id = s.seller_id
GROUP BY s.seller_state
ORDER BY item_price_value DESC;


-- =========================================================
-- 5. TOP SELLERS AND SELLER CONCENTRATION
-- =========================================================

-- 5.1 Top 10 sellers by item-price value
SELECT
    oi.seller_id,
    ROUND(SUM(oi.price), 2) AS seller_item_price_value
FROM order_items oi
GROUP BY oi.seller_id
ORDER BY seller_item_price_value DESC
LIMIT 10;

-- 5.2 Combined item-price value and share of top 10 sellers
SELECT
    ROUND(SUM(top_sellers.seller_value), 2) AS top_10_sellers_value,
    ROUND(
        100.0 * SUM(top_sellers.seller_value) /
        (SELECT SUM(price) FROM order_items),
        2
    ) AS share_of_all_status_item_value
FROM (
    SELECT
        seller_id,
        SUM(price) AS seller_value
    FROM order_items
    GROUP BY seller_id
    ORDER BY seller_value DESC
    LIMIT 10
) AS top_sellers;


-- =========================================================
-- 6. OVERALL REVIEW SCORE
-- =========================================================

SELECT
    ROUND(AVG(review_score), 2) AS average_review_score
FROM order_reviews
WHERE review_score IS NOT NULL;


-- =========================================================
-- 7. DELIVERY TIME VS REVIEW SCORE
-- =========================================================

-- First create one row per order for delivery duration and review.
-- This avoids multiplying order-level review rows by item-level rows.
WITH order_level AS (
    SELECT
        o.order_id,
        DATEDIFF(
            o.order_delivered_customer_date,
            o.order_purchase_timestamp
        ) AS delivery_days,
        AVG(r.review_score) AS review_score
    FROM orders o
    LEFT JOIN order_reviews r
        ON o.order_id = r.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_purchase_timestamp IS NOT NULL
    GROUP BY
        o.order_id,
        o.order_delivered_customer_date,
        o.order_purchase_timestamp
)
SELECT
    CASE
        WHEN delivery_days BETWEEN 0 AND 7 THEN '0-7 days'
        WHEN delivery_days BETWEEN 8 AND 14 THEN '8-14 days'
        WHEN delivery_days BETWEEN 15 AND 21 THEN '15-21 days'
        WHEN delivery_days > 21 THEN 'Above 21 days'
        ELSE 'Check date values'
    END AS delivery_bucket,
    COUNT(*) AS delivered_orders,
    ROUND(AVG(review_score), 2) AS average_review_score
FROM order_level
WHERE delivery_days >= 0
GROUP BY delivery_bucket
ORDER BY
    CASE delivery_bucket
        WHEN '0-7 days' THEN 1
        WHEN '8-14 days' THEN 2
        WHEN '15-21 days' THEN 3
        WHEN 'Above 21 days' THEN 4
        ELSE 5
    END;


-- =========================================================
-- 8. SELLER-LEVEL ORDER, DELIVERY AND REVIEW ANALYSIS
-- =========================================================

-- One row per seller/order combination prevents multiple items
-- from the same seller in one order from inflating seller order counts.
WITH seller_orders AS (
    SELECT DISTINCT
        seller_id,
        order_id
    FROM order_items
),
order_metrics AS (
    SELECT
        o.order_id,
        DATEDIFF(
            o.order_delivered_customer_date,
            o.order_purchase_timestamp
        ) AS delivery_days,
        AVG(r.review_score) AS review_score
    FROM orders o
    LEFT JOIN order_reviews r
        ON o.order_id = r.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND o.order_purchase_timestamp IS NOT NULL
    GROUP BY
        o.order_id,
        o.order_delivered_customer_date,
        o.order_purchase_timestamp
)
SELECT
    so.seller_id,
    COUNT(DISTINCT so.order_id) AS distinct_orders,
    ROUND(AVG(om.delivery_days), 2) AS average_delivery_days,
    ROUND(AVG(om.review_score), 2) AS average_review_score
FROM seller_orders so
JOIN order_metrics om
    ON so.order_id = om.order_id
GROUP BY so.seller_id
HAVING COUNT(DISTINCT so.order_id) >= 30
ORDER BY average_delivery_days DESC;


-- =========================================================
-- 9. CATEGORY FREIGHT ANALYSIS: cama_mesa_banho
-- =========================================================

SELECT
    p.product_category_name,
    ROUND(SUM(oi.price), 2) AS category_item_price_revenue,
    ROUND(SUM(oi.freight_value), 2) AS category_freight_value,
    COUNT(DISTINCT o.order_id) AS distinct_delivered_orders,
    ROUND(AVG(oi.freight_value), 2) AS average_freight_per_item_row,
    ROUND(
        SUM(oi.freight_value) / COUNT(DISTINCT o.order_id),
        2
    ) AS freight_per_category_order,
    ROUND(
        100.0 * SUM(oi.freight_value) / NULLIF(SUM(oi.price), 0),
        2
    ) AS freight_to_item_price_percentage
FROM orders o
JOIN order_items oi
    ON o.order_id = oi.order_id
JOIN products p
    ON oi.product_id = p.product_id
WHERE o.order_status = 'delivered'
  AND p.product_category_name = 'cama_mesa_banho'
GROUP BY p.product_category_name;


-- =========================================================
-- 10. HIGH-VOLUME SELLERS: ORDER VOLUME VS DELIVERY
-- =========================================================

WITH seller_orders AS (
    SELECT DISTINCT
        seller_id,
        order_id
    FROM order_items
),
order_delivery AS (
    SELECT
        order_id,
        DATEDIFF(
            order_delivered_customer_date,
            order_purchase_timestamp
        ) AS delivery_days
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
      AND order_purchase_timestamp IS NOT NULL
)
SELECT
    so.seller_id,
    COUNT(DISTINCT so.order_id) AS distinct_orders,
    ROUND(AVG(od.delivery_days), 2) AS average_delivery_days
FROM seller_orders so
JOIN order_delivery od
    ON so.order_id = od.order_id
GROUP BY so.seller_id
HAVING COUNT(DISTINCT so.order_id) >= 30
ORDER BY distinct_orders DESC;


-- =========================================================
-- 11. FINAL INTERPRETATION REMINDERS
-- =========================================================
-- - order_items is item-level: COUNT(*) counts item rows, not orders.
-- - Use COUNT(DISTINCT order_id) when counting unique orders.
-- - Joining order_reviews to order_items can repeat review rows.
-- - Revenue in this project means SUM(order_items.price), not profit.
-- - Report freight separately from item-price revenue.
-- - Delivery/review patterns show association, not proof of causation.
-- - Seller-order analysis should use distinct seller_id/order_id pairs.
