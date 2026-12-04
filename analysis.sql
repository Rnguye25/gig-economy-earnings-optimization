-- Gig Economy Earnings Optimization
-- NYC High Volume For-Hire Vehicle trips | September 2026
-- DuckDB SQL | Reconstructed reproducible analysis
-- Run from the folder containing the original Parquet and taxi zone CSV.
-- Earnings = driver_pay + tips, before expenses and taxes.
-- Trip hours = recorded passenger-trip time, not total driver working time.

-- 1. Load source data and inspect structure
CREATE OR REPLACE VIEW trips AS
SELECT * FROM read_parquet('fhvhv_tripdata_2026-09.parquet');

DESCRIBE trips;
SELECT COUNT(*) AS raw_rows FROM trips;
SELECT pickup_datetime, trip_miles, trip_time, driver_pay, tips
FROM trips LIMIT 10;

-- 2. Validate completeness, date coverage, invalid values and duplicates
SELECT
    COUNT(*) FILTER (WHERE driver_pay IS NULL) AS missing_pay,
    COUNT(*) FILTER (WHERE tips IS NULL) AS missing_tips,
    COUNT(*) FILTER (WHERE trip_miles IS NULL) AS missing_miles,
    COUNT(*) FILTER (WHERE trip_time IS NULL) AS missing_time,
    COUNT(*) FILTER (WHERE pickup_datetime IS NULL) AS missing_pickup,
    MIN(pickup_datetime) AS earliest_pickup,
    MAX(pickup_datetime) AS latest_pickup,
    COUNT(*) FILTER (WHERE pickup_datetime < DATE '2026-09-01'
        OR pickup_datetime >= DATE '2026-10-01') AS outside_month,
    COUNT(*) FILTER (WHERE trip_miles <= 0) AS invalid_miles,
    COUNT(*) FILTER (WHERE trip_time <= 0) AS invalid_time,
    COUNT(*) FILTER (WHERE driver_pay < 0) AS negative_pay,
    COUNT(*) FILTER (WHERE tips < 0) AS negative_tips
FROM trips;

SELECT COUNT(*) - (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM trips) AS unique_trips)
    AS exact_duplicates
FROM trips;

-- Inspect extremes and percentile distributions before deciding how to treat outliers.
SELECT MAX(trip_miles) AS max_miles, MAX(trip_time)/60.0 AS max_minutes,
       MAX(driver_pay) AS max_pay, MAX(tips) AS max_tips,
       approx_quantile(trip_miles, [0.5, 0.95, 0.99, 0.999]) AS mile_percentiles,
       approx_quantile(trip_time/60.0, [0.5, 0.95, 0.99, 0.999]) AS minute_percentiles,
       approx_quantile(driver_pay, [0.5, 0.95, 0.99, 0.999]) AS pay_percentiles,
       approx_quantile(tips, [0.5, 0.95, 0.99, 0.999]) AS tip_percentiles
FROM trips;

SELECT trip_miles, trip_time/60.0 AS trip_minutes, driver_pay, tips
FROM trips ORDER BY trip_time DESC LIMIT 5;

-- 3. Clean data: remove exact duplicates and invalid records.
CREATE OR REPLACE VIEW clean_trips AS
SELECT DISTINCT * FROM trips
WHERE trip_miles > 0 AND trip_time > 0
  AND driver_pay >= 0 AND tips >= 0
  AND pickup_datetime >= DATE '2026-09-01'
  AND pickup_datetime < DATE '2026-10-01';

SELECT COUNT(*) AS cleaned_rows FROM clean_trips;

-- Sensitivity analysis: compare primary dataset against illustrative outlier caps.
-- Extreme but otherwise valid trips are retained in the main analysis.
WITH scenarios AS (
    SELECT 'Uncapped' AS scenario, COUNT(*) AS trips,
           SUM(driver_pay + tips) AS earnings,
           SUM(trip_time)/3600.0 AS hours, SUM(trip_miles) AS miles
    FROM clean_trips
    UNION ALL
    SELECT 'Capped', COUNT(*), SUM(driver_pay + tips),
           SUM(trip_time)/3600.0, SUM(trip_miles)
    FROM clean_trips
    WHERE trip_miles <= 60 AND trip_time <= 7200
      AND driver_pay <= 180 AND tips <= 40
)
SELECT scenario, trips, ROUND(earnings / NULLIF(hours,0),2) AS earnings_per_trip_hour,
       ROUND(earnings / NULLIF(miles,0),2) AS earnings_per_mile
FROM scenarios;

-- 4. Load and validate the taxi zone reference table
CREATE OR REPLACE VIEW taxi_zones AS
SELECT * FROM read_csv_auto('taxi_zone_lookup.csv');

SELECT COUNT(*) AS lookup_rows, COUNT(DISTINCT LocationID) AS unique_ids FROM taxi_zones;
SELECT COUNT(*) AS unmatched_pickups
FROM clean_trips t LEFT JOIN taxi_zones z ON t.PULocationID = z.LocationID
WHERE z.LocationID IS NULL;

-- Shared analysis fields; ratios below use sums rather than averages of trip-level ratios.
CREATE OR REPLACE VIEW analysis_trips AS
SELECT t.*, z.Borough, z.Zone,
    CAST(pickup_datetime AS DATE) AS pickup_date,
    EXTRACT(ISODOW FROM pickup_datetime) AS pickup_day,
    EXTRACT(HOUR FROM pickup_datetime) AS pickup_hour,
    CASE WHEN trip_miles < 2 THEN 'Under 2 miles'
         WHEN trip_miles < 5 THEN '2 to under 5 miles'
         WHEN trip_miles < 10 THEN '5 to under 10 miles'
         ELSE '10+ miles' END AS distance_category,
    CASE WHEN trip_miles < 2 THEN 1 WHEN trip_miles < 5 THEN 2
         WHEN trip_miles < 10 THEN 3 ELSE 4 END AS distance_sort,
    driver_pay + tips AS gross_earnings
FROM clean_trips t INNER JOIN taxi_zones z ON t.PULocationID = z.LocationID;

-- 5. Overall KPIs
SELECT COUNT(*) AS total_trips, ROUND(SUM(gross_earnings),2) AS total_gross_earnings,
       ROUND(AVG(gross_earnings),2) AS average_earnings_per_trip,
       ROUND(SUM(gross_earnings)/SUM(trip_miles),2) AS earnings_per_mile,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour,
       ROUND(AVG(tips),2) AS average_tip
FROM analysis_trips;

-- Question 1: When are recorded earnings most efficient?
SELECT pickup_hour, COUNT(*) AS total_trips,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour
FROM analysis_trips GROUP BY pickup_hour ORDER BY pickup_hour;

SELECT pickup_day, COUNT(*) AS total_trips,
       ROUND(COUNT(*) * 1.0/COUNT(DISTINCT pickup_date),2) AS average_daily_trips,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour
FROM analysis_trips GROUP BY pickup_day ORDER BY pickup_day;

SELECT pickup_day, pickup_hour, COUNT(*) AS total_trips,
       ROUND(COUNT(*) * 1.0/COUNT(DISTINCT pickup_date),2) AS average_trips_per_observed_date,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour
FROM analysis_trips GROUP BY pickup_day, pickup_hour ORDER BY pickup_day, pickup_hour;

-- Question 2: Which pickup zones offer higher earnings or trip volume?
-- 10,000 completed trips is a chosen minimum for the earnings ranking.
SELECT Borough, Zone, COUNT(*) AS total_trips,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour,
       ROUND(SUM(gross_earnings)/SUM(trip_miles),2) AS earnings_per_mile
FROM analysis_trips GROUP BY Borough, Zone
HAVING COUNT(*) >= 10000
ORDER BY earnings_per_trip_hour DESC LIMIT 10;

SELECT Borough, Zone, COUNT(*) AS total_trips,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour,
       ROUND(SUM(gross_earnings)/SUM(trip_miles),2) AS earnings_per_mile
FROM analysis_trips GROUP BY Borough, Zone ORDER BY total_trips DESC LIMIT 10;

-- Question 3: How does trip distance affect earnings efficiency?
SELECT distance_category, COUNT(*) AS total_trips,
       ROUND(AVG(gross_earnings),2) AS average_earnings_per_trip,
       ROUND(SUM(gross_earnings)/SUM(trip_miles),2) AS earnings_per_mile,
       ROUND(SUM(gross_earnings)/(SUM(trip_time)/3600.0),2) AS earnings_per_trip_hour
FROM analysis_trips GROUP BY distance_category, distance_sort ORDER BY distance_sort;

-- Question 4: How do recorded tips contribute to earnings?
SELECT COUNT(*) FILTER (WHERE tips > 0) AS tipped_trips,
       ROUND(100.0*COUNT(*) FILTER (WHERE tips > 0)/COUNT(*),2) AS tipping_rate_pct,
       ROUND(AVG(tips),2) AS average_tip,
       ROUND(AVG(tips) FILTER (WHERE tips > 0),2) AS average_positive_tip,
       ROUND(100.0*SUM(tips)/SUM(gross_earnings),2) AS tip_earnings_pct
FROM analysis_trips;

SELECT distance_category, COUNT(*) AS total_trips,
       ROUND(100.0*COUNT(*) FILTER (WHERE tips > 0)/COUNT(*),2) AS tipping_rate_pct,
       ROUND(AVG(tips),2) AS average_tip,
       ROUND(AVG(tips) FILTER (WHERE tips > 0),2) AS average_positive_tip,
       ROUND(100.0*SUM(tips)/SUM(gross_earnings),2) AS tip_earnings_pct
FROM analysis_trips GROUP BY distance_category, distance_sort ORDER BY distance_sort;

-- Question 5: What happens after estimated vehicle costs?
-- Illustrative $0.50 per recorded mile, excluding unpaid miles and other expenses.
WITH totals AS (
    SELECT SUM(gross_earnings) AS gross, SUM(trip_miles) AS miles,
           SUM(trip_time)/3600.0 AS hours, SUM(trip_miles)*0.50 AS estimated_cost
    FROM analysis_trips
)
SELECT ROUND(gross,2) AS gross_earnings, ROUND(miles,2) AS total_miles,
       ROUND(estimated_cost,2) AS estimated_vehicle_expenses,
       ROUND(gross-estimated_cost,2) AS adjusted_earnings,
       ROUND((gross-estimated_cost)/hours,2) AS adjusted_earnings_per_trip_hour,
       ROUND((gross-estimated_cost)/miles,2) AS adjusted_earnings_per_mile
FROM totals;

SELECT distance_category, ROUND(AVG(trip_miles*0.50),2) AS average_estimated_cost,
       ROUND(AVG(gross_earnings-trip_miles*0.50),2) AS average_adjusted_earnings,
       ROUND(SUM(gross_earnings-trip_miles*0.50)/SUM(trip_miles),2) AS adjusted_earnings_per_mile,
       ROUND(SUM(gross_earnings-trip_miles*0.50)/(SUM(trip_time)/3600.0),2) AS adjusted_earnings_per_trip_hour
FROM analysis_trips GROUP BY distance_category, distance_sort ORDER BY distance_sort;

-- 6. Aggregate for Power BI (same grain and fields as original export).
-- Use a new filename so rerunning this script does not overwrite the dashboard's source.
COPY (
    SELECT pickup_date, pickup_day, pickup_hour, PULocationID AS pickup_zone_id,
           Borough, Zone, distance_category, COUNT(*) AS total_trips,
           SUM(driver_pay) AS total_driver_pay, SUM(tips) AS total_tips,
           SUM(trip_miles) AS total_miles, SUM(trip_time) AS total_trip_seconds,
           COUNT(*) FILTER (WHERE tips > 0) AS tipped_trips
    FROM analysis_trips
    GROUP BY pickup_date, pickup_day, pickup_hour, pickup_zone_id, Borough, Zone, distance_category
) TO 'dashboard_data_rebuilt.csv' (FORMAT CSV, HEADER);

-- Validate that aggregation preserved key totals.
SELECT COUNT(*) AS aggregate_rows, SUM(total_trips) AS total_trips,
       ROUND(SUM(total_driver_pay)+SUM(total_tips),2) AS gross_earnings,
       ROUND(SUM(total_miles),2) AS total_miles, SUM(tipped_trips) AS tipped_trips
FROM read_csv_auto('dashboard_data_rebuilt.csv');
