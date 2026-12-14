# Gig Economy Earnings Optimization

**Ryan Nguyen | SQL (DuckDB) · Geospatial SQL · Power BI · DAX · Power Query**

[View the six-page dashboard (PDF)](Gig%20Economy%20Earnings%20Optimization%20V2.pdf) · [Download the interactive Power BI report](Gig%20Economy%20Earnings%20Optimization%20V2.pbix) · [Original SQL](analysis.sql) · [Extended SQL](analysis_v2.sql)

## Business problem

My experience delivering for DoorDash, Spark, and Grubhub made me interested in how gig workers can make better decisions about when to work, where to pick up orders or passengers, and which trips to prioritize. For this project, I analyzed nearly 21 million NYC rideshare trips to explore those questions using real-world transportation data.

High recorded hourly earnings do not necessarily translate into reliable take-home earnings. I developed an interactive decision-support report that considers pickup activity, geographic context, unpaid driving time and estimated vehicle expenses rather than simply ranking locations by gross earnings.

The analysis uses rideshare records, not my personal delivery records. The financial model is a scenario analysis, not a prediction of actual driver income.

## Results at a glance

|Metric|September 2026|
|-|-:|
|Cleaned trips|20,984,882|
|Total gross driver earnings across all trips|$492,927,537.66|
|Gross earnings per passenger-trip hour|$68.56|
|Gross earnings per recorded mile|$4.68|
|Average gross earnings per trip|$23.49|
|Recorded tipping rate|18.97%|
|NYC taxi zones with estimated population data|262|
|Observed location-hour combinations|6,207|

### Key business findings

* **Timing:** 4 AM had the highest gross earnings per passenger-trip hour ($81.55), while 6 PM had the most completed trips (1.20 million). Sunday had the highest weekday-level rate ($71.26).
* **Trip economics:** Trips under 2 miles earned the most per recorded mile ($7.78), while trips of 10+ miles earned the most per passenger-trip hour ($81.76). Longer trips also had a higher recorded tipping rate (25.26% versus 17.18% for trips under 2 miles).
* **Geography:** Estimated residential density had a positive but limited association with monthly pickups (Pearson r = 0.368). Excluding JFK and LaGuardia increased this to 0.465; population size alone was also insufficient (r = 0.484 excluding both airports).
* **Financial modeling:** At 60% passenger-time utilization, 80% passenger-mileage utilization and $0.50 per total mile, the dataset-wide modeled rate was $35.65 per working hour after estimated vehicle costs, versus $68.56 gross per recorded passenger-trip hour.
* **Reliability:** A location with strong historical earnings may depend on temporary events. The Flushing Meadows case study illustrates why pickup consistency and operating costs matter alongside earnings rankings.

## Case study: When high earnings are misleading

Flushing Meadows-Corona Park ranked first in monthly gross earnings per passenger-trip hour ($109.34) among NYC zones with at least 10,000 pickups. Its highest-earning hour, 11 PM, reached $139.87, but at least 100 pickups occurred during that hour on only 13 of 30 days.

The [2026 US Open concluded on September 13](https://www.usopen.org/en_US/news/articles/2025-12-11/2026_us_open_tournament_dates.html). I compared average daily pickups at 11 PM from September 1–13 with September 14–30, using LaGuardia and the rest of NYC as comparison groups.

|Location|Sep 1–13 daily pickups at 11 PM|Sep 14–30|Change|
|-|-:|-:|-:|
|Flushing Meadows|400.23|32.82|-91.8%|
|LaGuardia Airport|920.38|973.06|+5.7%|
|NYC excluding Flushing Meadows|32,669.77|31,201.06|-4.5%|

The NYC comparison includes LaGuardia and excludes non-NYC and unknown locations. The periods have different weekday compositions; this is a descriptive comparison, not a causal estimate of the tournament's impact.

Under the same financial assumptions after the event, LaGuardia's modeled earnings after vehicle costs were **$49.53/hour versus $42.30/hour at Flushing Meadows**, a difference of **$7.23/hour (17.1%)**. This is a scenario-based comparison, not a realized income improvement.

**Recommendation:** Evaluate pickup consistency, temporary events and costs before using high historical earnings to select driving locations. Validate the assumptions with real driver working-time and mileage records before operational use.

!\[Event Impact and Earnings Reliability](screenshots/event\_impact.png)

## Dashboard

### 1\. Earnings Overview

Overall KPIs, pickup-hour and weekday earnings, a heatmap, and filters for borough, trip distance and pickup date.

!\[Earnings Overview](screenshots/earnings\_overview.png)

### 2\. Location \& Trip Strategy

Top pickup zones by earnings and volume, with comparisons of hourly and per-mile earnings across distance categories.

!\[Location and Trip Strategy](screenshots/location\_strategy.png)

### 3\. Profitability \& Tipping

Estimated vehicle expenses, adjusted earnings, tipping patterns and a cost-per-mile What-if parameter. This original page applies expenses to recorded trip miles only.

!\[Profitability and Tipping](screenshots/profitability\_tipping.png)

### 4\. Geographic \& Population Analysis

An interactive population-density map and scatterplot examining the relationship between estimated residential population and pickup activity. Airports illustrate the importance of non-residential activity.

!\[Geographic and Population Analysis](screenshots/geographic\_population.png)

### 5\. Driver Strategy \& Profitability

Three adjustable assumptions model working-hour earnings and vehicle costs. Location-hour combinations are ranked by estimated earnings after vehicle costs, subject to at least 100 pickups during the selected hour on 24 of 30 days. Under the default assumptions, LaGuardia at midnight ($49.77/hour) and Times Square at 5 AM ($49.19/hour) led the qualifying combinations.

!\[Driver Strategy and Profitability](screenshots/driver\_strategy.png)

### 6\. Event Impact \& Earnings Reliability

The case study above combines the initial earnings ranking, daily pickup trends, comparison locations and post-event financial scenarios into a decision-focused narrative.

## Technical methodology

|Stage|Approach|
|-|-|
|Cleaning|Checked missing values, dates, invalid distances and durations, negative compensation and exact duplicates; retained 20,984,882 of 20,987,681 original rows.|
|Outlier sensitivity|Compared the main dataset with illustrative caps on mileage, duration, pay and tips; retained otherwise valid extreme trips.|
|Aggregation|Grouped by pickup date, weekday, hour, zone and distance category into 697,239 rows, a 96.68% reduction while preserving trip counts, earnings, mileage and tipped-trip counts.|
|Geographic validation|Replaced an initial map with duplicate location IDs using the official TLC shapefile; verified 263 unique, valid geographic features and maintained all 265 lookup IDs.|
|Population integration|Joined 2,327 NYC Census tracts with ACS population estimates, projected boundaries to a common coordinate system (EPSG:2263), calculated spatial intersections and normalized overlap weights within each tract.|
|Statistical analysis|Calculated Pearson correlations across 262 NYC taxi zones and sensitivity results excluding JFK and LaGuardia.|
|Financial and reliability modeling|Used grouped SQL, conditional aggregation, window functions, daily pickup counts and scenario calculations to compare 6,207 observed zone-hour combinations.|
|Power BI|Built a six-page report using shared location/hour dimensions, DAX measures, What-if parameters, conditional formatting, ranking filters and interactive visual selections.|

### Population estimation

Census tract boundaries and taxi zone boundaries do not align. An initial area-weighted allocation preserved approximately 8.05 million of the source population of 8.48 million. I normalized intersection areas within each Census tract, distributing its population proportionally across the taxi-covered area. Three tracts with no positive-area overlap had zero reported residents. The revised method conserved the source total of 8,483,844 across 262 NYC taxi zones.

This does not establish exact residential counts. The approach assumes proportional distribution within covered areas, uses total zone area (including water) for density, and does not propagate ACS margins of error. Newark and unknown/outside-NYC IDs do not receive fabricated population estimates.

### Financial model

Let `G` be total driver pay plus recorded tips, `H` be recorded passenger-trip hours, `M` be recorded trip miles, `u` be the assumed fraction of working time spent with passengers, `m` the assumed fraction of total miles driven with passengers, and `c` the estimated cost per total mile.

|Metric|Calculation|
|-|-|
|Gross earnings per passenger-trip hour|G / H|
|Gross earnings per recorded mile|G / M|
|Tipping rate|Trips with positive recorded tips / all trips|
|V1 adjusted earnings|G - M × c|
|V2 estimated gross earnings per working hour|(G / H) × u|
|V2 estimated vehicle cost per working hour|(M / H) × (u / m) × c|
|V2 estimated earnings after vehicle costs per working hour|u × (G / H - (M / H) × c / m)|

Earnings ratios use aggregate totals, not averages of individual trip-level ratios. The scenario assumptions are adjustable and not measured driver utilization rates. A uniform change in time utilization scales modeled earnings across locations; it does not by itself change their ranking.

## Data sources

|Source|Input|
|-|-|
|[NYC Taxi \& Limousine Commission](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page)|September 2026 High Volume For-Hire Vehicle trip Parquet, taxi zone lookup CSV and official taxi zone shapefile|
|[2024 Census TIGER/Line shapefiles](https://www.census.gov/geographies/mapping-files/time-series/geo/tiger-line-file.2024.html)|New York State Census tracts (`tl\_2024\_36\_tract.zip`)|
|[2020–2024 ACS five-year summary files](https://www.census.gov/programs-surveys/acs/data/summary-file.2024.html)|B01003 total population ([data file](https://www2.census.gov/programs-surveys/acs/summary_file/2024/table-based-SF/data/5YRData/acsdt5y2024-b01003.dat))|
|[Official US Open tournament dates](https://www.usopen.org/en_US/news/articles/2025-12-11/2026_us_open_tournament_dates.html)|September 13 event cutoff|

## Reproduce the analysis

The original [`analysis.sql`](analysis.sql) builds the aggregated trip dataset. [`analysis\_v2.sql`](analysis_v2.sql) extends it with population integration, geographic validation, statistical analysis, reliability metrics, financial scenarios and event comparisons. Both scripts have been run locally; the V2 reconstruction matched the principal dashboard results in a separate DuckDB database (December 2026, DuckDB v2.0.1).

1. Install the [DuckDB CLI](https://duckdb.org/install?environment=cli). Download the source files listed above, extract both shapefile archives with all companion files, and rename the ACS `.dat` file to `acsdt5y2024-b01003.txt` without altering its contents. Arrange the files as follows:

```text
   project/
   ├── analysis.sql
   ├── analysis\_v2.sql
   ├── fhvhv\_tripdata\_2026-09.parquet
   ├── taxi\_zone\_lookup.csv
   ├── acsdt5y2024-b01003.txt
   ├── taxi\_zones/
   │   └── taxi\_zones.shp (+ companion files)
   └── tl\_2024\_36\_tract/
       └── tl\_2024\_36\_tract.shp (+ companion files)
   ```

2. From a terminal in that folder, start `duckdb :memory:` and run:

```text
   .bail on
   .read analysis.sql
   .quit
   ```

   This produces `dashboard\_data\_rebuilt.csv`.

3. Start `duckdb gig\_economy\_v2\_reproduced.duckdb` using a **new** database filename if that database already exists. Run:

```text
   .bail on
   .read analysis\_v2.sql
   .quit
   ```

   The V2 script installs/loads the spatial extension and creates separate reconstructed dimension, zone-hour and GeoJSON outputs. Internet access may be needed for the extension. Use a fresh database for each full rerun because the script creates named tables.

4. View the supplied `.pbix` in Power BI Desktop without refreshing to explore the saved imported data. To refresh on another computer, repoint existing Power Query inputs to the rebuilt trip CSV, `taxi\_zone\_dimension\_v2\_reproduced.csv` and `zone\_hourly\_strategy\_v2\_reproduced.csv`. Use `taxi\_zones\_v2\_reproduced.geojson` if reconfiguring the custom map. Retain existing data types, transformations and relationships. The saved report already contains the original map configuration and DAX measures.

Large raw datasets, local DuckDB databases and intermediate exports are not required for viewing the supplied report. Source files can be downloaded separately for reproduction.

### Reproduction checks

|Check|Matched result|
|-|-:|
|Aggregated rows|697,239|
|Preserved trips|20,984,882|
|Recorded miles|105,271,339.95|
|Trips with positive recorded tips|3,980,188|
|Unique lookup IDs|265|
|Unique map features|263|
|Zones with population estimates|262|
|Allocated population|8,483,844|
|Zone-hour combinations|6,207|
|Density/pickup correlation|0.367747|
|Default modeled earnings after vehicle costs|$35.65/hour|
|Flushing Meadows pickup change|-91.8%|

Power BI functional checks covered original metrics, slicers, map/scatter interactions, financial parameter changes, selected location-hour metrics and fixed case-study assumptions. These checks establish computational consistency, not external validation of driver outcomes.

## Limitations and next steps

* The data covers one month of NYC rideshare activity and should not be generalized directly to delivery work, other cities or time periods.
* Passenger-trip hours and recorded miles omit unpaid waiting and repositioning. V2 estimates those effects through assumptions rather than observed driver shifts; adjusted earnings exclude taxes and other unmodeled expenses and are not net profit.
* Completed pickups are an activity proxy, not guaranteed demand or available work for an individual driver. Driver supply, queues and trip acceptance are not observed.
* Recorded tips may not capture cash tips. Geographic allocations are estimates based on older ACS data, and correlations do not establish causation.
* The event study is exploratory and does not control for weekday composition, weather, competing events or driver supply. No income improvement has been measured in actual driver operations.
* A future extension could test additional months, validate assumptions against driver shift logs and evaluate recommendations on unseen data.

## Project evolution

**V1:** Descriptive earnings, timing, location, trip-distance and tipping analysis, with a basic cost-per-recorded-mile model.

**V2:** Extended the same project into a decision-support tool with geographic enrichment, statistical sensitivity analysis, pickup consistency, a configurable working-hour financial model and an event-based case study. The original SQL is preserved; the extended workflow was reconstructed and tested separately.

