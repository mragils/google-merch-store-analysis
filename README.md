# Google Merchandise Store: Sales Drop and Retention Analysis

## Overview

Sales at the Google Merchandise Store fell 76% per day after the 2020 holidays, from $5,943 in the peak weeks (23 Nov to 20 Dec) to $1,419 in the weeks after (21 Dec to 17 Jan). This project looks at where that drop came from, whether buyers come back, and what to test next.

The analysis is written in SQL (DuckDB) and split into three files in the `sql/` folder. `01_clean.sql` loads the raw files, checks the data and builds the clean tables. `02_analysis.sql` has the queries behind the dashboard, such as sales by week, peak vs post-holiday, sales by category and how many buyers order again. `03_export.sql` saves the results as CSV files in `export/`, which feed the Tableau Public dashboard.

## Data and dashboard

- Data: [Google Merchandise Sales Data](https://observablehq.com/@observablehq/google-merchandise-sales-data)
- Dashboard: [Tableau Public](https://public.tableau.com/app/profile/mragils/viz/GoogleMerchandiseStoreSalesDropandRetentionAnalysis/Dashboard#1)

![Dashboard](dashboard/dashboard.png)
