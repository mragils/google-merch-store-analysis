-- 01_clean.sql
-- Load the raw files, check the data, build the clean tables used in 02 and 03

CREATE OR REPLACE TABLE users AS SELECT * FROM read_parquet('data/users.parquet');
CREATE OR REPLACE TABLE items AS SELECT * FROM read_parquet('data/items.parquet');
CREATE OR REPLACE TABLE events AS SELECT * FROM read_parquet('data/events.parquet');

DESCRIBE users;
DESCRIBE items;
DESCRIBE events;

-- Duplicate ids, nulls in key columns, and events without an item
SELECT
    (SELECT COUNT(*) - COUNT(DISTINCT id) FROM users) AS dup_user_ids,
    (SELECT COUNT(*) - COUNT(DISTINCT id) FROM items) AS dup_item_ids,
    (SELECT COUNT(*) FROM events WHERE user_id IS NULL OR ga_session_id IS NULL OR item_id IS NULL) AS events_with_nulls,
    (SELECT COUNT(*) FROM events WHERE item_id NOT IN (SELECT id FROM items)) AS events_without_items;
-- Result: no duplicate ids, no nulls in the key columns, and no events without an item

-- Users by first-seen year
SELECT
    YEAR(date) AS year_first_seen,
    COUNT(*) AS users
FROM users
GROUP BY year_first_seen
ORDER BY year_first_seen;
-- Result: 4,433 users have the placeholder year 1970, so they are not counted as new users

-- Last 20 days in the data
SELECT
    CAST(date AS DATE) AS day,
    COUNT(DISTINCT user_id::VARCHAR || '_' || ga_session_id::VARCHAR) AS sessions,
    SUM(CASE WHEN type = 'begin_checkout' THEN 1 ELSE 0 END) AS begin_checkout,
    SUM(CASE WHEN type = 'purchase' THEN 1 ELSE 0 END) AS purchase
FROM events
GROUP BY day
ORDER BY day DESC
LIMIT 20;
-- Result: from 26 Jan begin_checkout and purchase fall sharply while sessions stay normal, so the window ends 25 Jan to be safe

-- Clean event table: window 1 Nov 2020 to 25 Jan 2021
CREATE OR REPLACE TABLE ev AS
SELECT
    e.user_id,
    e.user_id::VARCHAR || '_' || e.ga_session_id::VARCHAR AS sid,
    e.type,
    e.item_id,
    e.date AS ts,
    CAST(e.date AS DATE) AS d,
    i.price_in_usd AS price
FROM events e
JOIN items i ON i.id = e.item_id
WHERE e.date < TIMESTAMP '2021-01-26';

-- Days of data per week in the clean window
SELECT
    DATE_TRUNC('week', d) AS week,
    COUNT(DISTINCT d) AS days_with_data
FROM ev
GROUP BY week
ORDER BY week;
-- Result: the weeks of 26 Oct and 25 Jan have 1 day of data, all other weeks have 7

-- One row per order (a session with purchase events), GMV at list price
CREATE OR REPLACE TABLE orders AS
SELECT
    sid,
    user_id,
    MIN(ts) AS ts,
    MIN(d) AS d,
    COUNT(*) AS units,
    SUM(price) AS gmv
FROM ev
WHERE type = 'purchase'
GROUP BY sid, user_id;

-- Order number per buyer: 1 = first order
CREATE OR REPLACE TABLE orders_n AS
SELECT
    *,
    ROW_NUMBER() OVER (PARTITION BY user_id ORDER BY ts) AS n
FROM orders;

-- New users: first seen from 2019 to 25 Jan 2021 (placeholder 1970 dates excluded)
CREATE OR REPLACE TABLE new_users AS
SELECT
    id,
    CAST(date AS DATE) AS d
FROM users
WHERE date >= TIMESTAMP '2019-01-01' AND date < TIMESTAMP '2021-01-26';