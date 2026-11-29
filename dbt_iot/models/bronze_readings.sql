-- Bronze: the raw CSV exactly as it arrived (duplicates and gaps included).
-- No cleaning here, same rule as the Databricks bronze layer.
{{ config(materialized='table') }}

select
    sensor_id,
    cast(reading_time as timestamp) as reading_time,
    temperature
from read_csv('../output/raw_readings.csv', header = true)
