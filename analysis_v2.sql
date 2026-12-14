-- Gig Economy Earnings Optimization | V2
-- Reconstructed reproducibility script, extending analysis.sql (V1).
-- NYC HVFHV trips, September 2026. Run from the project folder in a NEW DuckDB database.
-- First run analysis.sql to create dashboard_data_rebuilt.csv if needed.
-- Required inputs (relative paths):
--   dashboard_data_rebuilt.csv, taxi_zone_lookup.csv
--   taxi_zones/taxi_zones.shp (with companion files)
--   tl_2024_36_tract/tl_2024_36_tract.shp (with companion files)
--   acsdt5y2024-b01003.txt
-- Sources: NYC TLC trip records, taxi zone lookup and official taxi zone boundaries;
-- Census TIGER/Line 2024 NY tracts and ACS 2020-2024 5-year B01003.
-- Outputs have _reproduced suffixes to protect the existing Power BI inputs.
-- This reconstruction must be run against the original inputs before claiming reproducibility.

INSTALL spatial;
LOAD spatial;
SET geometry_always_xy = true;

-- 1. Load the cleaned V1 aggregate and reference data.
-- Grain: pickup date, weekday, hour, zone ID, distance category.
CREATE TEMP VIEW v2_trip_data AS
SELECT * FROM read_csv_auto('dashboard_data_rebuilt.csv', header = true);

CREATE TEMP VIEW v2_zone_lookup AS
SELECT CAST(LocationID AS BIGINT) AS LocationID, Zone, Borough
FROM read_csv_auto('taxi_zone_lookup.csv', header = true);

SELECT COUNT(*) AS aggregate_rows, SUM(total_trips) AS trips,
       ROUND(SUM(total_driver_pay) + SUM(total_tips), 2) AS gross_earnings,
       ROUND(SUM(total_miles), 2) AS recorded_miles,
       SUM(tipped_trips) AS tipped_trips,
       MIN(pickup_date) AS first_date, MAX(pickup_date) AS last_date
FROM v2_trip_data;
-- Expected: 697239 rows, 20984882 trips, $492927537.66, 105271339.95 miles,
-- 3980188 tipped trips, 2026-09-01 through 2026-09-30.

-- 2. Import population zones and population estimates.
-- NYC county codes: Bronx 005, Kings 047, New York 061, Queens 081, Richmond 085.
-- GEOIDFQ is the fully qualified Census geography ID used in the ACS data.
CREATE TABLE nyc_population_zones AS
SELECT t.GEOID, t.COUNTYFP, CAST(t.ALAND AS BIGINT) AS ALAND,
       CAST(t.AWATER AS BIGINT) AS AWATER, t.geom,
       TRY_CAST(p.B01003_E001 AS BIGINT) AS population,
       TRY_CAST(p.B01003_M001 AS BIGINT) AS margin_of_error
FROM ST_Read('tl_2024_36_tract/tl_2024_36_tract.shp') AS t
LEFT JOIN read_csv_auto('acsdt5y2024-b01003.txt', header = true, all_varchar = true) AS p
    ON t.GEOIDFQ = p.GEO_ID
WHERE t.COUNTYFP IN ('005', '047', '061', '081', '085');

SELECT COUNT(*) AS population_zones, COUNT(DISTINCT GEOID) AS unique_ids,
       SUM(population) AS census_population,
       COUNT(*) FILTER (WHERE population IS NULL OR population < 0) AS invalid_population,
       COUNT(*) FILTER (WHERE geom IS NULL OR NOT ST_IsValid(geom)) AS invalid_geometry
FROM nyc_population_zones;
-- Expected: 2327 unique zones, population 8483844, no invalid population.

-- 3. Use the official TLC shapefile rather than the earlier GeoJSON with duplicate IDs.
CREATE TABLE nyc_taxi_zones AS
SELECT CAST(LocationID AS INTEGER) AS LocationID, zone, borough, geom
FROM ST_Read('taxi_zones/taxi_zones.shp');

SELECT COUNT(*) AS shapes, COUNT(DISTINCT LocationID) AS unique_ids,
       COUNT(*) FILTER (WHERE geom IS NULL OR NOT ST_IsValid(geom)) AS invalid_geometry
FROM nyc_taxi_zones;
-- Expected: 263 shapes, 263 unique IDs, 0 invalid geometry.

-- 4. Project population zones to match the taxi zone CRS (EPSG:2263, US survey feet).
-- The original TIGER layer uses EPSG:4269. Confirm source CRS before substituting data.
CREATE TABLE population_zones_projected AS
SELECT GEOID, COUNTYFP, population, ALAND, AWATER, margin_of_error,
       ST_Transform(geom, 'EPSG:2263') AS geom
FROM nyc_population_zones;

-- 5. Calculate positive-area geographic overlaps.
CREATE TABLE zone_overlaps AS
WITH intersections AS (
    SELECT z.LocationID, p.GEOID, p.population,
           ST_Area(p.geom) AS population_zone_area,
           ST_Area(ST_Intersection(p.geom, z.geom)) AS overlap_area
    FROM population_zones_projected p
    JOIN nyc_taxi_zones z ON ST_Intersects(p.geom, z.geom)
)
SELECT * FROM intersections WHERE overlap_area > 0;

SELECT COUNT(DISTINCT GEOID) AS intersecting_population_zones,
       COUNT(DISTINCT LocationID) AS intersecting_taxi_zones
FROM zone_overlaps;
-- Expected: 2324 population zones, 262 taxi zones.

SELECT p.GEOID, p.population
FROM population_zones_projected p
WHERE NOT EXISTS (SELECT 1 FROM zone_overlaps o WHERE o.GEOID = p.GEOID)
ORDER BY p.GEOID;
-- Expected: three nonintersecting population zones, all with zero residents.

-- Unnormalized area weighting would lose some population because taxi boundaries
-- do not cover every part of each Census population zone.
SELECT SUM(population * overlap_area / NULLIF(population_zone_area, 0))
       AS unnormalized_population
FROM zone_overlaps;
-- Original diagnostic: about 8.05 million versus 8.48 million Census residents.

-- 6. Normalize overlap weights within each population zone.
-- Assumption: residents are distributed proportionally across the taxi-covered area.
-- This conserves population totals but does not identify actual residential locations.
CREATE TABLE zone_population_allocations AS
SELECT LocationID, GEOID, population, overlap_area,
       population * overlap_area /
           NULLIF(SUM(overlap_area) OVER (PARTITION BY GEOID), 0)
           AS estimated_population
FROM zone_overlaps;

CREATE TABLE taxi_zone_population AS
SELECT LocationID, SUM(estimated_population) AS estimated_population
FROM zone_population_allocations
GROUP BY LocationID;

-- 7. Compute estimated population density per square mile of total taxi zone area.
-- 5280 squared = 27878400 square feet per square mile. Includes water-covered area.
-- ACS margins of error are retained in the source table but not propagated.
CREATE TABLE taxi_zone_demographics AS
SELECT z.LocationID, z.zone, z.borough, p.estimated_population,
       ST_Area(z.geom) / 27878400.0 AS area_sq_miles,
       p.estimated_population / NULLIF(ST_Area(z.geom) / 27878400.0, 0)
           AS population_density
FROM nyc_taxi_zones z
LEFT JOIN taxi_zone_population p USING (LocationID);

SELECT COUNT(*) AS taxi_zones,
       COUNT(estimated_population) AS zones_with_estimates,
       ROUND(SUM(estimated_population), 2) AS allocated_population
FROM taxi_zone_demographics;
-- Expected: 263, 262, 8483844. Newark has no NYC population estimate, not zero.

-- 8. Join to every taxi lookup ID and preserve zero-trip zones.
CREATE TABLE taxi_zone_analysis AS
WITH trip_totals AS (
    SELECT pickup_zone_id, SUM(total_trips) AS total_trips
    FROM v2_trip_data GROUP BY pickup_zone_id
)
SELECT l.LocationID, l.Zone, l.Borough, d.estimated_population,
       d.area_sq_miles, d.population_density,
       COALESCE(t.total_trips, 0)::HUGEINT AS total_trips
FROM v2_zone_lookup l
LEFT JOIN taxi_zone_demographics d USING (LocationID)
LEFT JOIN trip_totals t ON l.LocationID = t.pickup_zone_id;

SELECT COUNT(*) AS lookup_rows, COUNT(DISTINCT LocationID) AS unique_ids,
       COUNT(*) FILTER (WHERE estimated_population IS NULL) AS missing_population,
       SUM(total_trips) AS total_trips
FROM taxi_zone_analysis;
-- Expected: 265, 265, 3, 20984882.

-- 9. Pearson correlations: association, not causation or guaranteed driver demand.
SELECT COUNT(*) AS zones, CORR(population_density, total_trips) AS density_pickup_r
FROM taxi_zone_analysis WHERE population_density IS NOT NULL;
-- Expected: 262, r about 0.368.

SELECT COUNT(*) AS zones,
       CORR(population_density, total_trips) AS density_pickup_r,
       CORR(estimated_population, total_trips) AS population_pickup_r
FROM taxi_zone_analysis
WHERE population_density IS NOT NULL AND LocationID NOT IN (132, 138);
-- Expected: 260, r about 0.465 and 0.484 (excluding JFK and LaGuardia).

WITH zone_earnings AS (
    SELECT pickup_zone_id, SUM(total_trips) AS trips,
           (SUM(total_driver_pay) + SUM(total_tips)) * 3600.0 /
               NULLIF(SUM(total_trip_seconds), 0) AS gross_per_trip_hour
    FROM v2_trip_data GROUP BY pickup_zone_id
)
SELECT COUNT(*) AS zones, CORR(trips, gross_per_trip_hour) AS pickups_earnings_r
FROM zone_earnings
WHERE pickup_zone_id NOT IN (1, 264, 265) AND gross_per_trip_hour IS NOT NULL;
-- Original result: r about -0.086; check exact count and result on rerun.

-- 10. Zone-hour analysis and consistency screening.
CREATE TEMP VIEW v2_daily_zone_hour AS
SELECT pickup_date, pickup_zone_id, Zone, Borough, pickup_hour,
       SUM(total_trips) AS trips, SUM(total_driver_pay) + SUM(total_tips) AS gross,
       SUM(total_miles) AS miles, SUM(total_trip_seconds) / 3600.0 AS trip_hours
FROM v2_trip_data
GROUP BY pickup_date, pickup_zone_id, Zone, Borough, pickup_hour;

CREATE TABLE zone_hourly_analysis AS
SELECT pickup_zone_id, Zone, Borough, pickup_hour,
       SUM(trips)::HUGEINT AS total_trips,
       SUM(trips) / 30.0 AS avg_daily_pickups,
       SUM(gross) / NULLIF(SUM(trip_hours), 0) AS earnings_per_trip_hour
FROM v2_daily_zone_hour
GROUP BY pickup_zone_id, Zone, Borough, pickup_hour;

-- Estimated retained earnings per working hour =
-- time utilization * (gross per trip hour - recorded miles per trip hour * cost/mile / mileage utilization).
-- Default scenario: 60% passenger time, 80% passenger mileage, $0.50 per mile.
-- These are modeled assumptions, not observed utilization or actual net profit.
CREATE TABLE zone_hourly_strategy AS
SELECT pickup_zone_id, Zone, Borough, pickup_hour,
       SUM(trips)::HUGEINT AS total_trips,
       SUM(trips) / 30.0 AS avg_daily_pickups,
       COUNT(*) FILTER (WHERE trips >= 100) AS high_activity_days,
       0.60 * (SUM(gross) / NULLIF(SUM(trip_hours), 0)
           - SUM(miles) / NULLIF(SUM(trip_hours), 0) * 0.50 / 0.80)
           AS estimated_profit_per_working_hour
FROM v2_daily_zone_hour
GROUP BY pickup_zone_id, Zone, Borough, pickup_hour;

SELECT COUNT(*) AS zone_hour_rows, SUM(total_trips) AS trips
FROM zone_hourly_strategy;
-- Expected: 6207 rows, 20984882 trips.

SELECT Zone, Borough, pickup_hour, ROUND(avg_daily_pickups, 2) AS avg_daily_pickups,
       high_activity_days, ROUND(estimated_profit_per_working_hour, 2) AS modeled_hourly_earnings
FROM zone_hourly_strategy
WHERE high_activity_days >= 24
ORDER BY estimated_profit_per_working_hour DESC, pickup_zone_id, pickup_hour
LIMIT 15;
-- Expected first two: LaGuardia 0h $49.77; Times Sq/Theatre District 5h $49.19.
-- 100 pickups on >=24 days is a chosen screen; supply and individual wait times are not observed.

-- Overall default scenario, for comparison with Power BI KPI cards.
SELECT ROUND(0.60 * SUM(gross) / SUM(trip_hours), 2) AS gross_per_working_hour,
       ROUND(0.60 * SUM(miles) / SUM(trip_hours) * 0.50 / 0.80, 2) AS costs_per_working_hour,
       ROUND(0.60 * (SUM(gross) - SUM(miles) * 0.50 / 0.80) / SUM(trip_hours), 2)
           AS earnings_after_vehicle_costs
FROM v2_daily_zone_hour;
-- Expected: $41.14, $5.49, $35.65.

-- 11. Event case study: objective location screen, then investigate 11 PM.
SELECT pickup_zone_id, Zone, Borough, SUM(trips) AS monthly_pickups,
       ROUND(SUM(gross) / NULLIF(SUM(trip_hours), 0), 2) AS gross_per_trip_hour
FROM v2_daily_zone_hour
WHERE pickup_zone_id NOT IN (1, 264, 265)
GROUP BY pickup_zone_id, Zone, Borough HAVING SUM(trips) >= 10000
ORDER BY SUM(gross) / NULLIF(SUM(trip_hours), 0) DESC, pickup_zone_id LIMIT 5;
-- Expected: Flushing Meadows $109.34, JFK $81.44, LaGuardia $81.13,
-- Eltingville/Annadale/Prince's Bay $79.98, Times Square $77.95.

SELECT Zone, pickup_hour, total_trips, avg_daily_pickups,
       ROUND(earnings_per_trip_hour, 2) AS gross_per_trip_hour
FROM zone_hourly_analysis
WHERE Zone = 'Flushing Meadows-Corona Park'
ORDER BY pickup_hour;

SELECT Zone, pickup_hour, high_activity_days, avg_daily_pickups
FROM zone_hourly_strategy
WHERE Zone IN ('Flushing Meadows-Corona Park', 'LaGuardia Airport') AND pickup_hour = 23;
-- Flushing full-month gross $139.87 at 23h; 13 of 30 high-activity days.

-- Daily trend uses actual daily observations. Missing zone-date records are zero pickups.
WITH dates AS (
    SELECT CAST(d AS DATE) AS pickup_date
    FROM generate_series(DATE '2026-09-01', DATE '2026-09-30', INTERVAL 1 DAY) AS t(d)
), locations AS (
    SELECT LocationID, Zone FROM v2_zone_lookup
    WHERE Zone IN ('Flushing Meadows-Corona Park', 'LaGuardia Airport')
)
SELECT d.pickup_date, l.Zone, COALESCE(SUM(h.trips), 0) AS pickups
FROM dates d CROSS JOIN locations l
LEFT JOIN v2_daily_zone_hour h ON h.pickup_date = d.pickup_date
    AND h.pickup_zone_id = l.LocationID AND h.pickup_hour = 23
GROUP BY d.pickup_date, l.Zone ORDER BY d.pickup_date, l.Zone;

-- NYC comparison excludes Flushing and non-NYC/unknown IDs, but includes LaGuardia.
-- Periods contain 13 and 17 calendar days; use those denominators even if a date has zero trips.
-- Tournament conclusion coincides with the observed change; no causal inference is claimed.
CREATE TEMP VIEW v2_event_summary AS
WITH base AS (
    SELECT *, CASE WHEN pickup_date <= DATE '2026-09-13' THEN 'Sep 1-13'
                   ELSE 'Sep 14-30' END AS period,
           CASE WHEN pickup_date <= DATE '2026-09-13' THEN 13 ELSE 17 END AS period_days
    FROM v2_daily_zone_hour WHERE pickup_hour = 23
), comparison AS (
    SELECT 'Flushing Meadows' AS comparison_group, * FROM base WHERE Zone = 'Flushing Meadows-Corona Park'
    UNION ALL
    SELECT 'LaGuardia Airport', * FROM base WHERE Zone = 'LaGuardia Airport'
    UNION ALL
    SELECT 'NYC Comparison', * FROM base
    WHERE pickup_zone_id NOT IN (1, 264, 265) AND Zone <> 'Flushing Meadows-Corona Park'
)
SELECT comparison_group, period, period_days, SUM(trips) AS total_pickups,
       SUM(trips) / period_days::DOUBLE AS avg_daily_pickups,
       SUM(gross) / NULLIF(SUM(trip_hours), 0) AS gross_per_trip_hour,
       0.60 * (SUM(gross) - SUM(miles) * 0.50 / 0.80) / NULLIF(SUM(trip_hours), 0)
           AS modeled_hourly_earnings
FROM comparison GROUP BY comparison_group, period, period_days;

SELECT comparison_group, period, ROUND(avg_daily_pickups, 2) AS daily_pickups,
       ROUND(gross_per_trip_hour, 2) AS gross_per_trip_hour,
       ROUND(modeled_hourly_earnings, 2) AS modeled_hourly_earnings
FROM v2_event_summary ORDER BY comparison_group, period_days;

SELECT a.comparison_group,
       ROUND(100.0 * (b.avg_daily_pickups / NULLIF(a.avg_daily_pickups, 0) - 1), 1) AS pickup_change_pct,
       ROUND(100.0 * (b.gross_per_trip_hour / NULLIF(a.gross_per_trip_hour, 0) - 1), 1) AS gross_hourly_change_pct
FROM v2_event_summary a JOIN v2_event_summary b USING (comparison_group)
WHERE a.period_days = 13 AND b.period_days = 17
ORDER BY a.comparison_group;
-- Expected pickup changes: Flushing -91.8%, LaGuardia +5.7%, NYC -4.5%.

SELECT ROUND(l.modeled_hourly_earnings, 2) AS laguardia,
       ROUND(f.modeled_hourly_earnings, 2) AS flushing,
       ROUND(l.modeled_hourly_earnings - f.modeled_hourly_earnings, 2) AS hourly_advantage,
       ROUND(100 * (l.modeled_hourly_earnings / NULLIF(f.modeled_hourly_earnings, 0) - 1), 1) AS advantage_pct
FROM v2_event_summary l CROSS JOIN v2_event_summary f
WHERE l.comparison_group = 'LaGuardia Airport' AND f.comparison_group = 'Flushing Meadows'
  AND l.period_days = 17 AND f.period_days = 17;
-- Expected: $49.53, $42.30, $7.23, 17.1%.

-- 12. Export separate reconstructed inputs; do not overwrite the report's source files.
COPY (
    SELECT LocationID, Zone, Borough, estimated_population, area_sq_miles, population_density
    FROM taxi_zone_analysis ORDER BY LocationID
) TO 'taxi_zone_dimension_v2_reproduced.csv' (FORMAT CSV, HEADER);

COPY (
    SELECT pickup_zone_id, Zone, Borough, pickup_hour, total_trips, avg_daily_pickups, high_activity_days
    FROM zone_hourly_strategy ORDER BY pickup_zone_id, pickup_hour
) TO 'zone_hourly_strategy_v2_reproduced.csv' (FORMAT CSV, HEADER);

COPY (
    SELECT CAST(LocationID AS VARCHAR) AS LocationID, zone, borough,
           ST_Transform(geom, 'EPSG:4326') AS geom
    FROM nyc_taxi_zones ORDER BY LocationID
) TO 'taxi_zones_v2_reproduced.geojson' (FORMAT GDAL, DRIVER 'GeoJSON', SRS 'EPSG:4326');

-- Final audit of the actual exported inputs.
SELECT 'dimension rows' AS check_name, COUNT(*)::DOUBLE AS actual, 265::DOUBLE AS expected
FROM read_csv_auto('taxi_zone_dimension_v2_reproduced.csv')
UNION ALL SELECT 'dimension unique IDs', COUNT(DISTINCT LocationID), 265
FROM read_csv_auto('taxi_zone_dimension_v2_reproduced.csv')
UNION ALL SELECT 'population estimates', COUNT(estimated_population), 262
FROM read_csv_auto('taxi_zone_dimension_v2_reproduced.csv')
UNION ALL SELECT 'allocated population', ROUND(SUM(estimated_population), 2), 8483844
FROM read_csv_auto('taxi_zone_dimension_v2_reproduced.csv')
UNION ALL SELECT 'zone-hour rows', COUNT(*), 6207
FROM read_csv_auto('zone_hourly_strategy_v2_reproduced.csv')
UNION ALL SELECT 'zone-hour trips', SUM(total_trips), 20984882
FROM read_csv_auto('zone_hourly_strategy_v2_reproduced.csv')
UNION ALL SELECT 'map features', COUNT(*), 263
FROM ST_Read('taxi_zones_v2_reproduced.geojson')
UNION ALL SELECT 'map unique IDs', COUNT(DISTINCT LocationID), 263
FROM ST_Read('taxi_zones_v2_reproduced.geojson');
