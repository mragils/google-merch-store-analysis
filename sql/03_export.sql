-- 03_export.sql
-- Save the tables from 02 as CSV files for Tableau. Run after 02

COPY (SELECT * FROM kpi) TO 'export/kpi.csv' (HEADER, DELIMITER ',');
COPY (SELECT * FROM period_kpi) TO 'export/period_kpi.csv' (HEADER, DELIMITER ',');
COPY (SELECT * FROM weekly) TO 'export/weekly.csv' (HEADER, DELIMITER ',');
COPY (SELECT * FROM retention) TO 'export/retention.csv' (HEADER, DELIMITER ',');
COPY (SELECT * FROM plan_inputs) TO 'export/plan_inputs.csv' (HEADER, DELIMITER ',');
COPY (SELECT * FROM plan) TO 'export/plan.csv' (HEADER, DELIMITER ',');

-- Waterfall: Top 6 categories by peak GMV, the rest as one step
COPY (
    WITH ranked AS (
        SELECT
            category,
            peak_per_day,
            post_per_day,
            change_per_day,
            ROW_NUMBER() OVER (ORDER BY peak_per_day DESC) AS rank
        FROM category_change
    ),
    steps AS (
        SELECT
            CASE WHEN rank <= 6 THEN rank ELSE 7 END AS step_order,
            CASE WHEN rank <= 6 THEN category ELSE 'All other categories' END AS step,
            SUM(change_per_day) AS change_per_day
        FROM ranked
        GROUP BY step_order, step
    ),
    totals AS (
        SELECT
            SUM(peak_per_day) AS peak,
            SUM(post_per_day) AS post
        FROM category_change
    )
    SELECT
        0 AS step_order,
        'Peak' AS step,
        0 AS bar_start,
        peak AS bar_size,
        'total' AS bar_type,
        NULL AS share_of_drop_pct
    FROM totals
    UNION ALL
    SELECT
        s.step_order,
        s.step,
        t.peak + SUM(s.change_per_day) OVER (ORDER BY s.step_order) AS bar_start,
        -s.change_per_day AS bar_size,
        'drop' AS bar_type,
        ROUND(100.0 * -s.change_per_day / (t.peak - t.post), 1) AS share_of_drop_pct
    FROM steps s
    CROSS JOIN totals t
    UNION ALL
    SELECT
        8,
        'Post period',
        0,
        post,
        'total',
        NULL
    FROM totals
    ORDER BY step_order
) TO 'export/waterfall.csv' (HEADER, DELIMITER ',');

COPY (SELECT * FROM gap_hist ORDER BY gap_bucket) TO 'export/gap_hist.csv' (HEADER, DELIMITER ',');