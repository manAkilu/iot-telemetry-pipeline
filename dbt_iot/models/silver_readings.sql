-- Silver step 1: remove duplicates, keep one row per (sensor, time).
-- ASC NULLS LAST ranks a real value above a missing one, so when a duplicate
-- has a value and its twin is blank, the real value is kept.
-- ref() points at the bronze model, so dbt builds bronze first.
{{ config(materialized='table') }}

with ranked as (
    select
        sensor_id,
        reading_time,
        temperature,
        row_number() over (
            partition by sensor_id, reading_time
            order by temperature asc nulls last
        ) as rn
    from {{ ref('bronze_readings') }}
)

select sensor_id, reading_time, temperature
from ranked
where rn = 1
