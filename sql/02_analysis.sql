-- 02_analysis.sql
-- One query per number or chart in the dashboard. Needs the tables from 01

-- Weekly GMV as a share of the best week, to choose the two periods
WITH weekly_gmv AS (
    SELECT
        CAST(DATE_TRUNC('week', d) AS DATE) AS week,
        COUNT(*) AS orders,
        SUM(gmv) AS gmv
    FROM orders
    GROUP BY week
    HAVING COUNT(DISTINCT d) = 7
)
SELECT
    week,
    orders,
    ROUND(gmv) AS gmv,
    ROUND(100.0 * gmv / MAX(gmv) OVER (), 1) AS pct_of_best_week,
    CASE
        WHEN gmv >= 0.75 * MAX(gmv) OVER () THEN 'peak'
        WHEN gmv <= 0.30 * MAX(gmv) OVER () THEN 'low'
        ELSE 'in between'
    END AS period
FROM weekly_gmv
ORDER BY week;
-- Result: peak = 4 weeks from 23 Nov to 20 Dec, low = 4 weeks from 21 Dec to 17 Jan

-- Two periods to compare: peak (23 Nov to 20 Dec) and post (21 Dec to 17 Jan), both 4 full weeks
CREATE OR REPLACE TABLE periods AS
SELECT
    period,
    start_d,
    end_d,
    end_d - start_d + 1 AS days
FROM (VALUES
    ('peak', DATE '2020-11-23', DATE '2020-12-20'),
    ('post', DATE '2020-12-21', DATE '2021-01-17')
) AS t(period, start_d, end_d);

SELECT * FROM periods;
-- Result: peak = 28 days, post = 28 days

-- 1. Header numbers: total GMV, orders, average order value, buyers, repeat buyers
CREATE OR REPLACE TABLE kpi AS
SELECT
    SUM(gmv) AS gmv,
    COUNT(*) AS orders,
    ROUND(SUM(gmv) / COUNT(*), 1) AS aov,
    COUNT(DISTINCT user_id) AS buyers,
    COUNT(DISTINCT CASE WHEN n > 1 THEN user_id END) AS repeat_buyers,
    ROUND(100.0 * COUNT(DISTINCT CASE WHEN n > 1 THEN user_id END) / COUNT(DISTINCT user_id), 1) AS repeat_rate_pct
FROM orders_n;

SELECT * FROM kpi;
-- Result: $305,289 GMV, 4,397 orders, $69.4 AOV, 4,023 buyers, 318 repeat buyers (7.9%)

-- 2. Peak vs post, averages per day
CREATE OR REPLACE TABLE period_kpi AS
WITH o AS (
    SELECT
        p.period,
        COUNT(*) AS orders,
        SUM(o.gmv) AS gmv
    FROM orders o
    JOIN periods p ON o.d BETWEEN p.start_d AND p.end_d
    GROUP BY p.period
),
n AS (
    SELECT
        p.period,
        COUNT(*) AS new_users
    FROM new_users u
    JOIN periods p ON u.d BETWEEN p.start_d AND p.end_d
    GROUP BY p.period
)
SELECT
    period,
    p.days,
    o.orders,
    o.gmv,
    n.new_users,
    ROUND(n.new_users / p.days, 0) AS new_users_per_day,
    ROUND(o.orders / p.days, 1) AS orders_per_day,
    ROUND(o.gmv / o.orders, 1) AS aov,
    ROUND(o.gmv / p.days, 0) AS gmv_per_day
FROM periods p
JOIN o USING (period)
JOIN n USING (period)
ORDER BY p.start_d;

SELECT * FROM period_kpi;
-- Result: new users per day 3,275 to 2,742 (-16%), orders per day 83.1 to 25.8 (-69%), AOV $71.5 to $55.1 (-23%), GMV per day $5,943 to $1,419 (-76%)

-- 3. Weekly trend: new users, orders, first-time vs returning orders (full Monday to Sunday weeks only)
CREATE OR REPLACE TABLE weekly AS
WITH o AS (
    SELECT
        CAST(DATE_TRUNC('week', d) AS DATE) AS week,
        COUNT(*) AS orders,
        SUM(gmv) AS gmv,
        SUM(CASE WHEN n = 1 THEN 1 ELSE 0 END) AS first_time_orders,
        SUM(CASE WHEN n > 1 THEN 1 ELSE 0 END) AS returning_orders
    FROM orders_n
    GROUP BY week
),
n AS (
    SELECT
        CAST(DATE_TRUNC('week', d) AS DATE) AS week,
        COUNT(*) AS new_users
    FROM new_users
    GROUP BY week
)
SELECT
    week,
    new_users,
    orders,
    gmv,
    first_time_orders,
    returning_orders,
    ROUND(100.0 * returning_orders / orders, 1) AS returning_pct
FROM o
JOIN n USING (week)
WHERE week BETWEEN '2020-11-02' AND '2021-01-18'
ORDER BY week;

SELECT * FROM weekly;
-- Result: orders and new users peak in the week of 7 Dec. In the week of 28 Dec orders are 82% below the peak and new users 41% below

-- 4. GMV per day by category (0 if a category had no sales in a period)
CREATE OR REPLACE TABLE category_change AS
WITH c AS (
    SELECT
        i.category,
        p.period,
        SUM(e.price) / p.days AS gmv_per_day
    FROM ev e
    JOIN items i ON i.id = e.item_id
    JOIN periods p ON e.d BETWEEN p.start_d AND p.end_d
    WHERE e.type = 'purchase'
    GROUP BY i.category, p.period, p.days
)
SELECT
    category,
    COALESCE(MAX(CASE WHEN period = 'peak' THEN gmv_per_day END), 0) AS peak_per_day,
    COALESCE(MAX(CASE WHEN period = 'post' THEN gmv_per_day END), 0) AS post_per_day,
    COALESCE(MAX(CASE WHEN period = 'post' THEN gmv_per_day END), 0)
        - COALESCE(MAX(CASE WHEN period = 'peak' THEN gmv_per_day END), 0) AS change_per_day
FROM c
GROUP BY category;

SELECT
    category,
    ROUND(peak_per_day, 0) AS peak_per_day,
    ROUND(post_per_day, 0) AS post_per_day,
    ROUND(change_per_day, 0) AS change_per_day,
    ROUND(100.0 * change_per_day / SUM(change_per_day) OVER (), 1) AS share_of_drop_pct
FROM category_change
ORDER BY peak_per_day DESC
LIMIT 7;
-- Result: the drop is $4,524 per day ($5,943 at peak to $1,419 at post). Apparel is $2,445 of it (54%)

-- 5. Retention: share of first-time buyers who order again within 1 to 8 weeks
CREATE OR REPLACE TABLE retention AS
WITH first_order AS (
    SELECT
        a.user_id,
        CAST(DATE_TRUNC('week', a.d) AS DATE) AS cohort_week,
        DATE_DIFF('day', a.d, b.d) AS days_to_second_order
    FROM orders_n a
    LEFT JOIN orders_n b ON b.user_id = a.user_id AND b.n = 2
    WHERE a.n = 1
),
cohort AS (
    SELECT
        cohort_week,
        COUNT(*) AS buyers
    FROM first_order
    GROUP BY cohort_week
)
SELECT
    f.cohort_week,
    c.buyers,
    w.k AS week_after,
    ROUND(100.0 * SUM(CASE WHEN f.days_to_second_order <= 7 * w.k THEN 1 ELSE 0 END) / c.buyers, 1) AS ordered_again_pct
FROM first_order f
JOIN cohort c USING (cohort_week)
CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8)) AS w(k)
WHERE f.cohort_week BETWEEN '2020-11-02' AND '2021-01-11' AND f.cohort_week + 6 + 7 * w.k <= '2021-01-25'
GROUP BY f.cohort_week, c.buyers, w.k
ORDER BY f.cohort_week, w.k;

SELECT * FROM retention WHERE cohort_week IN ('2020-11-02', '2020-12-21');
-- Result: the 2 Nov group reaches 11.2% by week 8, the 21 Dec group only 4.0% by week 4 (weeks that end after 25 Jan are not shown)

-- 6. Days between the first and the second order
CREATE OR REPLACE TABLE reorder_gap AS
SELECT
    DATE_DIFF('day', a.d, b.d) AS days_to_second_order
FROM orders_n a
JOIN orders_n b ON b.user_id = a.user_id AND b.n = 2
WHERE a.n = 1;

CREATE OR REPLACE TABLE gap_hist AS
SELECT
    CASE
        WHEN days_to_second_order <= 7 THEN '1) 0 to 7 days'
        WHEN days_to_second_order <= 14 THEN '2) 8 to 14 days'
        WHEN days_to_second_order <= 21 THEN '3) 15 to 21 days'
        WHEN days_to_second_order <= 28 THEN '4) 22 to 28 days'
        WHEN days_to_second_order <= 42 THEN '5) 29 to 42 days'
        ELSE '6) 43 or more'
    END AS gap_bucket,
    COUNT(*) AS buyers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER ()) AS buyers_pct
FROM reorder_gap
GROUP BY gap_bucket;

SELECT * FROM gap_hist ORDER BY gap_bucket;
-- Result: 158 of 318 repeat buyers (50%) order again within 7 days

SELECT MEDIAN(days_to_second_order) AS median_days FROM reorder_gap;
-- Result: median is 8 days

-- 7. Size of the three plan ideas (low, base, high)
CREATE OR REPLACE TABLE plan_inputs AS
SELECT
    (SELECT buyers FROM kpi) AS buyers,
    (SELECT AVG(gmv) FROM orders_n WHERE n > 1) AS repeat_order_value,
    (SELECT COUNT(*) FROM orders WHERE gmv < 50) AS orders_under_50,
    (SELECT gmv FROM period_kpi WHERE period = 'post') AS post_gmv;

SELECT * FROM plan_inputs;
-- Result: 4,023 buyers, $72.3 per returning order, 2,248 orders under $50, $39,738 GMV in the post period

CREATE OR REPLACE TABLE plan AS
SELECT
    'A. Reminder after the first order' AS idea,
    ROUND(buyers * 0.01 * repeat_order_value, 0) AS low,
    ROUND(buyers * 0.02 * repeat_order_value, 0) AS base,
    ROUND(buyers * 0.04 * repeat_order_value, 0) AS high
FROM plan_inputs
UNION ALL
SELECT
    'B. Bundle or free shipping from $50',
    ROUND(orders_under_50 * 5 * 0.25, 0),
    ROUND(orders_under_50 * 5 * 0.50, 0),
    ROUND(orders_under_50 * 5 * 1.00, 0)
FROM plan_inputs
UNION ALL
SELECT
    'C. January Apparel promotion',
    ROUND(post_gmv * 0.05, 0),
    ROUND(post_gmv * 0.10, 0),
    ROUND(post_gmv * 0.20, 0)
FROM plan_inputs;

SELECT * FROM plan;
-- Result: A $2,907 / $5,814 / $11,628, B $2,810 / $5,620 / $11,240, C $1,987 / $3,974 / $7,948

SELECT
    SUM(base) AS total_base,
    ROUND(100.0 * SUM(base) / (SELECT gmv FROM kpi), 1) AS pct_of_total_gmv
FROM plan;
-- Result: base total $15,408, which is 5.0% of total GMV