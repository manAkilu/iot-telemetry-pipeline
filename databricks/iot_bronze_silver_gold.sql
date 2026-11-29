-- Databricks notebook source
-- IoT telemetry pipeline: bronze -> silver -> gold, in Databricks SQL.
--
-- Input:  raw_readings.csv in the volume workspace.iot.raw
--         (3 sensors x 288 readings every 5 min, with duplicates, gaps and spikes)
-- Output: workspace.iot.gold_hourly_summary (one row per sensor per hour)
--
-- Layers
--   bronze: raw rows exactly as loaded (855 rows)
--   silver: cleaned rows (deduplicated, gaps filled, spikes replaced)
--   gold:   hourly summary per sensor, plus a star schema
--           (fact_readings, dim_sensor, dim_time)
--
-- Every table is built with CREATE OR REPLACE TABLE, so the whole notebook
-- is safe to re-run (this is what lets it run as a Databricks job).
--
-- Expected totals, matching the pandas version:
--   bronze 855 rows -> silver 840 rows -> gold 72 rows
--   16 imputed values, 5 spikes replaced, 24 missing timestamps

-- COMMAND ----------

-- One-time setup: IF NOT EXISTS leaves the schema and volume alone on later runs.
CREATE SCHEMA IF NOT EXISTS workspace.iot;
CREATE VOLUME IF NOT EXISTS workspace.iot.raw;

-- COMMAND ----------

-- ===== BRONZE: raw data, no cleaning =====

CREATE TABLE IF NOT EXISTS workspace.iot.bronze_readings(
    sensor_id STRING,
    reading_time TIMESTAMP,
    temperature DOUBLE
);

-- COMMAND ----------

-- Load the CSV files from the volume into bronze.
-- COPY INTO remembers which files it already loaded, so re-running the job
-- does NOT create duplicate rows (INSERT INTO would).
COPY INTO workspace.iot.bronze_readings
FROM '/Volumes/workspace/iot/raw/'
FILEFORMAT = CSV
FORMAT_OPTIONS ('header' = 'true', 'inferSchema' = 'true');

-- COMMAND ----------

-- ===== SILVER: cleaned data =====

-- Step 1: remove duplicates. Keep one row per (sensor, time).
-- ASC NULLS LAST ranks a real value above a missing one, so when a duplicate
-- has a value and its twin is blank, the real value is the one we keep.
CREATE OR REPLACE TABLE workspace.iot.silver_readings AS
WITH ranked AS (
  SELECT
    sensor_id,
    reading_time,
    temperature,
    ROW_NUMBER() OVER (
      PARTITION BY sensor_id, reading_time
      ORDER BY temperature ASC NULLS LAST
    ) AS rn
  FROM workspace.iot.bronze_readings
)
SELECT sensor_id, reading_time, temperature
FROM ranked
WHERE rn = 1;

-- COMMAND ----------

-- Step 2: fill missing temperatures with linear interpolation, per sensor.
-- For each blank we find the previous and next known reading and draw a
-- straight line between them (by row position, not clock time).
-- At the edges, where one side is missing, we copy the nearest known value.
-- temperature_imputed marks which values we filled in.
CREATE OR REPLACE TABLE workspace.iot.silver_filled AS
WITH numbered AS (
  SELECT sensor_id, reading_time, temperature,
         ROW_NUMBER() OVER (PARTITION BY sensor_id ORDER BY reading_time) AS pos
  FROM workspace.iot.silver_readings
),
bounds AS (
  SELECT *,
    LAST_VALUE(temperature, true) OVER w_before AS prev_temp,
    LAST_VALUE(CASE WHEN temperature IS NOT NULL THEN pos END, true) OVER w_before AS prev_pos,
    FIRST_VALUE(temperature, true) OVER w_after AS next_temp,
    FIRST_VALUE(CASE WHEN temperature IS NOT NULL THEN pos END, true) OVER w_after AS next_pos
  FROM numbered
  WINDOW
    w_before AS (PARTITION BY sensor_id ORDER BY pos ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW),
    w_after  AS (PARTITION BY sensor_id ORDER BY pos ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING)
)
SELECT
  sensor_id,
  reading_time,
  CASE
    WHEN temperature IS NOT NULL THEN temperature
    WHEN prev_temp IS NULL THEN next_temp
    WHEN next_temp IS NULL THEN prev_temp
    ELSE prev_temp + (next_temp - prev_temp) * (pos - prev_pos) / (next_pos - prev_pos)
  END AS temperature,
  temperature IS NULL AS temperature_imputed
FROM bounds;

-- COMMAND ----------

-- Step 3a: spike detection method 1, rolling z-score.
-- Compare each reading with the mean and spread of the previous 12 readings
-- (the current row is excluded). Flag it if |z| > 4.0.
-- Needs at least 3 readings in the window, otherwise no flag.
CREATE OR REPLACE TABLE workspace.iot.silver_zscore AS
WITH stats AS (
  SELECT sensor_id, reading_time, temperature, temperature_imputed,
    AVG(temperature)        OVER w AS roll_mean,
    STDDEV_POP(temperature) OVER w AS roll_std,
    COUNT(temperature)      OVER w AS roll_n
  FROM workspace.iot.silver_filled
  WINDOW w AS (
    PARTITION BY sensor_id ORDER BY reading_time
    ROWS BETWEEN 12 PRECEDING AND 1 PRECEDING
  )
)
SELECT *,
  (temperature - roll_mean) / NULLIF(roll_std, 0) AS z,
  COALESCE(roll_n >= 3 AND ABS((temperature - roll_mean) / NULLIF(roll_std, 0)) > 4.0, false) AS is_spike_z
FROM stats;

-- COMMAND ----------

-- Step 3b: spike detection method 2, median and MAD (robust to outliers),
-- plus the final decision.
-- Window: 12 readings centred on the current one (6 before, 5 after).
-- Spark SQL's median() cannot take a window frame, so we collect the values
-- in the window, sort them, and pick the middle one (or the average of the
-- two middle ones) with element_at.
-- MAD = median of |value - median|. robust_z = 0.6745 * (value - median) / MAD.
-- Flag it if |robust_z| > 5.0.
-- Decision: a reading is a spike only when BOTH methods agree (is_spike).
CREATE OR REPLACE TABLE workspace.iot.silver_spikes AS
WITH w1 AS (
  SELECT *, array_sort(collect_list(temperature) OVER w) AS vals
  FROM workspace.iot.silver_zscore
  WINDOW w AS (PARTITION BY sensor_id ORDER BY reading_time
               ROWS BETWEEN 6 PRECEDING AND 5 FOLLOWING)
),
med AS (
  SELECT *,
    (element_at(vals, CAST(floor((size(vals) + 1) / 2) AS INT))
     + element_at(vals, CAST(ceil((size(vals) + 1) / 2) AS INT))) / 2 AS roll_median
  FROM w1
),
dev AS (
  SELECT * EXCEPT (vals), ABS(temperature - roll_median) AS abs_dev
  FROM med
),
w2 AS (
  SELECT *, array_sort(collect_list(abs_dev) OVER w) AS dvals
  FROM dev
  WINDOW w AS (PARTITION BY sensor_id ORDER BY reading_time
               ROWS BETWEEN 6 PRECEDING AND 5 FOLLOWING)
),
mad AS (
  SELECT *,
    (element_at(dvals, CAST(floor((size(dvals) + 1) / 2) AS INT))
     + element_at(dvals, CAST(ceil((size(dvals) + 1) / 2) AS INT))) / 2 AS roll_mad
  FROM w2
),
scored AS (
  SELECT * EXCEPT (dvals),
    0.6745 * (temperature - roll_median) / NULLIF(roll_mad, 0) AS robust_z
  FROM mad
),
flagged AS (
  SELECT *, COALESCE(ABS(robust_z) > 5.0, false) AS is_spike_mad
  FROM scored
)
SELECT *, is_spike_z AND is_spike_mad AS is_spike
FROM flagged;

-- COMMAND ----------

-- Step 4: replace the spikes.
-- The original value is kept in temperature_before_spike_fix, so nothing is lost.
-- Each spike is blanked out and then interpolated, using the same
-- interpolation as step 2.
CREATE OR REPLACE TABLE workspace.iot.silver_clean AS
WITH base AS (
  SELECT sensor_id, reading_time,
         temperature AS temperature_before_spike_fix,
         CASE WHEN is_spike THEN NULL ELSE temperature END AS temp_blanked,
         temperature_imputed, is_spike
  FROM workspace.iot.silver_spikes
),
numbered AS (
  SELECT *, ROW_NUMBER() OVER (PARTITION BY sensor_id ORDER BY reading_time) AS pos
  FROM base
),
bounds AS (
  SELECT *,
    LAST_VALUE(temp_blanked, true) OVER w_before AS prev_temp,
    LAST_VALUE(CASE WHEN temp_blanked IS NOT NULL THEN pos END, true) OVER w_before AS prev_pos,
    FIRST_VALUE(temp_blanked, true) OVER w_after AS next_temp,
    FIRST_VALUE(CASE WHEN temp_blanked IS NOT NULL THEN pos END, true) OVER w_after AS next_pos
  FROM numbered
  WINDOW
    w_before AS (PARTITION BY sensor_id ORDER BY pos ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW),
    w_after  AS (PARTITION BY sensor_id ORDER BY pos ROWS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING)
)
SELECT
  sensor_id,
  reading_time,
  CASE
    WHEN temp_blanked IS NOT NULL THEN temp_blanked
    WHEN prev_temp IS NULL THEN next_temp
    WHEN next_temp IS NULL THEN prev_temp
    ELSE prev_temp + (next_temp - prev_temp) * (pos - prev_pos) / (next_pos - prev_pos)
  END AS temperature,
  temperature_before_spike_fix,
  temperature_imputed,
  is_spike
FROM bounds;

-- COMMAND ----------

-- Step 5: report missing timestamps. We only REPORT the gaps, we do not fill
-- them (same as the pandas version).
-- Build the full 5-minute grid, pair it with every sensor (CROSS JOIN),
-- then LEFT JOIN the real data. A grid slot with no match is a missing timestamp.
CREATE OR REPLACE TABLE workspace.iot.silver_missing_timestamps AS
WITH bounds AS (
  SELECT MIN(reading_time) AS start_time, MAX(reading_time) AS end_time
  FROM workspace.iot.silver_readings
),
grid AS (
  SELECT explode(sequence(start_time, end_time, INTERVAL 5 MINUTES)) AS grid_time
  FROM bounds
),
sensors AS (
  SELECT DISTINCT sensor_id FROM workspace.iot.silver_readings
),
expected AS (
  SELECT s.sensor_id, g.grid_time
  FROM sensors s
  CROSS JOIN grid g
)
SELECT e.sensor_id, e.grid_time AS missing_time
FROM expected e
LEFT JOIN workspace.iot.silver_readings r
  ON r.sensor_id = e.sensor_id
 AND r.reading_time = e.grid_time
WHERE r.reading_time IS NULL;

-- COMMAND ----------

-- ===== GOLD: hourly summary per sensor =====
-- One row per sensor per hour, with the counts needed to trust the numbers.
CREATE OR REPLACE TABLE workspace.iot.gold_hourly_summary AS
SELECT
  sensor_id,
  date_trunc('hour', reading_time) AS reading_hour,
  COUNT(*) AS readings,
  ROUND(AVG(temperature), 2) AS avg_temperature,
  ROUND(MIN(temperature), 2) AS min_temperature,
  ROUND(MAX(temperature), 2) AS max_temperature,
  SUM(CASE WHEN temperature_imputed THEN 1 ELSE 0 END) AS imputed_readings,
  SUM(CASE WHEN is_spike THEN 1 ELSE 0 END) AS spikes_replaced
FROM workspace.iot.silver_clean
GROUP BY sensor_id, date_trunc('hour', reading_time);

-- COMMAND ----------

-- ===== GOLD: star schema =====
-- Grain: one row per sensor per 5-minute reading (fact_readings).
-- The fact table holds measurements and flags. The dimension tables describe
-- the sensor and the time slot. Keys: sensor_id and reading_time.

-- COMMAND ----------

-- Dimension: one row per sensor.
-- location and sensor_type are SIMULATED (invented for this project).
CREATE OR REPLACE TABLE workspace.iot.dim_sensor
COMMENT 'Sensor details. location and sensor_type are simulated, invented for this project.'
AS
SELECT * FROM VALUES
  ('A', 'Boiler room', 'temperature'),
  ('B', 'Warehouse',   'temperature'),
  ('C', 'Workshop',    'temperature')
AS t(sensor_id, location, sensor_type);

-- COMMAND ----------

-- Dimension: one row per 5-minute slot (288 rows).
-- Built from the full grid, so it includes slots where a sensor sent nothing.
CREATE OR REPLACE TABLE workspace.iot.dim_time
COMMENT 'One row per 5-minute slot between the first and last reading.'
AS
WITH bounds AS (
  SELECT MIN(reading_time) AS start_time, MAX(reading_time) AS end_time
  FROM workspace.iot.silver_readings
)
SELECT
  grid_time                AS reading_time,
  CAST(grid_time AS DATE)  AS reading_date,
  hour(grid_time)          AS hour_of_day,
  minute(grid_time)        AS minute_of_hour
FROM bounds
LATERAL VIEW explode(sequence(start_time, end_time, INTERVAL 5 MINUTES)) g AS grid_time;

-- COMMAND ----------

-- Fact: one row per sensor per reading (840 rows), straight from silver_clean.
CREATE OR REPLACE TABLE workspace.iot.fact_readings
COMMENT 'Grain: one row per sensor per 5-minute reading, after cleaning.'
AS
SELECT
  sensor_id,
  reading_time,
  temperature,
  temperature_before_spike_fix,
  temperature_imputed AS is_imputed,
  is_spike            AS is_spike_replaced
FROM workspace.iot.silver_clean;

-- COMMAND ----------

-- ===== CHECKS: reconcile the layers =====

-- Bronze should still be 855 after a re-run (COPY INTO skips loaded files).
SELECT COUNT(*) AS bronze_rows
FROM workspace.iot.bronze_readings;

-- COMMAND ----------

-- Gold totals. Expected: 72 / 840 / 16 / 5.
SELECT
  COUNT(*)                AS gold_rows,
  SUM(readings)           AS total_readings,
  SUM(imputed_readings)   AS total_imputed,
  SUM(spikes_replaced)    AS total_spikes
FROM workspace.iot.gold_hourly_summary;

-- COMMAND ----------

-- Missing timestamps per sensor. Expected: A 12, B 4, C 8 (24 total).
SELECT sensor_id, COUNT(*) AS missing_timestamps
FROM workspace.iot.silver_missing_timestamps
GROUP BY sensor_id
ORDER BY sensor_id;

-- COMMAND ----------

-- Star schema checks. Expected: 840 / 840 / 16 / 5 / 0.
-- distinct_grain = fact_rows means the grain holds (no duplicate sensor and time).
-- orphan_rows = 0 means every fact row matches both dimensions.
SELECT
  COUNT(*)                                             AS fact_rows,
  COUNT(DISTINCT f.sensor_id, f.reading_time)          AS distinct_grain,
  SUM(CASE WHEN f.is_imputed THEN 1 ELSE 0 END)        AS imputed,
  SUM(CASE WHEN f.is_spike_replaced THEN 1 ELSE 0 END) AS spikes,
  SUM(CASE WHEN d.sensor_id IS NULL OR t.reading_time IS NULL THEN 1 ELSE 0 END) AS orphan_rows
FROM workspace.iot.fact_readings f
LEFT JOIN workspace.iot.dim_sensor d ON f.sensor_id = d.sensor_id
LEFT JOIN workspace.iot.dim_time   t ON f.reading_time = t.reading_time;

-- COMMAND ----------

-- Example star query: average temperature per location per hour (72 rows).
SELECT
  d.location,
  t.hour_of_day,
  COUNT(*)                     AS readings,
  ROUND(AVG(f.temperature), 2) AS avg_temperature
FROM workspace.iot.fact_readings f
JOIN workspace.iot.dim_sensor d ON f.sensor_id    = d.sensor_id
JOIN workspace.iot.dim_time   t ON f.reading_time = t.reading_time
GROUP BY d.location, t.hour_of_day
ORDER BY d.location, t.hour_of_day;