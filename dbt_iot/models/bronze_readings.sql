-- Bronze: the raw CSV exactly as it arrived (duplicates and gaps included).
-- No cleaning here, same rule as the Databricks bronze layer.
-- The file path is a variable (raw_path) so a different file can be tested.
{{ config(materialized='table') }}

select
    sensor_id,
    cast(reading_time as timestamp) as reading_time,
    temperature
from read_csv('{{ var("raw_path", "../output/raw_readings.csv") }}', header = true)
