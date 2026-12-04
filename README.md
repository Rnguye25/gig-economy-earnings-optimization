# Gig Economy Earnings Optimization

**SQL (DuckDB) | Power BI | DAX | Power Query**

## Project overview

My experience delivering for DoorDash, Spark, and Grubhub made me interested in how gig workers can make better decisions about when to work, where to pick up orders or passengers, and which trips to prioritize. For this project, I analyzed nearly 21 million NYC rideshare trips to explore those questions using real-world transportation data.

The analysis uses rideshare data, not my personal delivery records. The goal is to identify patterns in recorded earnings efficiency and evaluate how estimated vehicle costs affect earnings.

## Key findings

| Metric | September 2026 |
| --- | ---: |
| Cleaned trips | 20,984,882 |
| Total gross driver earnings | $492,927,537.66 |
| Gross earnings per passenger-trip hour | $68.56 |
| Gross earnings per recorded mile | $4.68 |
| Average gross earnings per trip | $23.49 |
| Recorded tipping rate | 18.97% |

- **Timing:** 4 AM had the highest gross earnings per passenger-trip hour ($81.55), while 6 PM had the most completed trips (1.20 million). Sunday had the highest weekday-level rate ($71.26).
- **Location:** Flushing Meadows-Corona Park led the hourly earnings ranking ($109.34) among zones with at least 10,000 trips. LaGuardia Airport had the highest completed trip volume (447,772 trips).
- **Trip distance:** Trips under 2 miles earned the most per mile ($7.78), while trips of 10+ miles earned the most per passenger-trip hour ($81.76).
- **Tipping:** Trips of 10+ miles had a 25.26% recorded tipping rate, compared with 17.18% for trips under 2 miles. Recorded tips accounted for 5.51% of overall gross driver earnings.
- **Vehicle expenses:** At an assumed cost of $0.50 per recorded mile, adjusted earnings decreased from $68.56 to $61.24 per passenger-trip hour.

These findings highlight trade-offs between earnings per hour, earnings per mile, and completed trip volume rather than establishing a single best driving strategy.

## Dashboard

### 1. Earnings Overview

Overall KPIs, earnings by pickup hour and weekday, a day-and-hour heatmap, and interactive filters for borough, trip distance, and pickup date.

![Earnings Overview](screenshots/earnings_overview.png)

### 2. Location & Trip Strategy

Top 10 pickup zones by hourly earnings and trip volume, plus comparisons of hourly and per-mile earnings across distance categories.

![Location and Trip Strategy](screenshots/location_strategy.png)

### 3. Profitability & Tipping

Estimated vehicle expenses, adjusted earnings, tipping patterns, and an interactive What-if parameter that models costs from $0.00 to $1.50 per recorded mile in $0.05 increments.

![Profitability and Tipping](screenshots/profitability_tipping.png)

## Data and methodology

**Source:** [NYC Taxi & Limousine Commission (TLC) Trip Record Data](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page), High Volume For-Hire Vehicle (HVFHV) trips, September 2026, and the TLC taxi zone lookup table.

1. **Data validation and cleaning:** Checked missing values, date coverage, invalid distances and durations, negative compensation, and exact duplicates. Removed 2,799 records from 20,987,681 original rows.
2. **Outlier sensitivity:** Compared the cleaned dataset with a capped version excluding unusually large distances, durations, pay, and tips. The caps removed approximately 0.21% of cleaned trips and changed overall earnings efficiency metrics by less than 1%, so otherwise valid extreme trips were retained.
3. **Data enrichment:** Joined pickup location IDs with taxi zone names and boroughs. Confirmed 265 unique lookup IDs and zero unmatched pickup records.
4. **SQL analysis:** Used joins, conditional aggregation, CASE expressions, CTEs, date extraction, and grouped calculations to answer five business questions covering timing, location, distance, tips, and vehicle expenses.
5. **Data preparation:** Aggregated the cleaned data by date, weekday, hour, pickup zone, and distance category into 697,239 rows for Power BI, a 96.68% reduction in row count. Verified that trip counts, gross earnings, mileage, and tipped-trip counts were preserved.
6. **Power BI:** Built three interactive report pages using DAX measures, Power Query transformations, conditional formatting, visual-level ranking filters, and a numeric What-if parameter.

## Metric definitions

| Metric | Calculation |
| --- | --- |
| Gross earnings | Driver pay + recorded tips |
| Earnings per trip hour | Total gross earnings / (total trip seconds / 3,600) |
| Earnings per mile | Total gross earnings / total recorded miles |
| Tipping rate | Trips with positive recorded tips / total trips |
| Estimated vehicle expenses | Total recorded miles × selected cost per mile |
| Adjusted earnings | Gross earnings − estimated vehicle expenses |

Earnings efficiency is calculated from aggregate totals rather than averaging individual trip ratios.

## Reproduce the analysis

The SQL script is available in [`analysis.sql`](analysis.sql). It was rerun successfully using DuckDB, and its final validation totals matched the original analysis.

1. Install the [DuckDB command-line client](https://duckdb.org/install?environment=cli). Download the September 2026 High Volume For-Hire Vehicle Parquet file and taxi zone lookup CSV from the [TLC data page](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page).
2. Place `fhvhv_tripdata_2026-09.parquet`, `taxi_zone_lookup.csv`, and `analysis.sql` in the same folder.
3. Open a terminal in that folder and run:

   ```sh
   duckdb :memory:
   ```

4. Inside DuckDB, run:

   ```text
   .bail on
   .read analysis.sql
   ```

The script produces `dashboard_data_rebuilt.csv` with 697,239 aggregated rows without overwriting the original dashboard CSV. Large source and processed data files are not included in the repository. If using the Power BI report file, open it in Power BI Desktop. To refresh the imported data on another computer, update the CSV source path in Power Query to point to `dashboard_data_rebuilt.csv`, then select Close & Apply.

## Limitations

- Recorded passenger-trip time excludes unpaid waiting and repositioning time. The hourly metrics are not actual earnings per working hour.
- Estimated vehicle costs apply only to recorded trip miles. Adjusted earnings are not net profit and exclude taxes, unpaid mileage, and other expenses.
- Recorded tips may not capture cash tips.
- Completed trip volume is not guaranteed demand or an individual driver's opportunity to receive trips.
- Results cover one month of NYC rideshare activity and should not be generalized directly to food delivery, other cities, or other time periods. Observed relationships do not establish causation.
