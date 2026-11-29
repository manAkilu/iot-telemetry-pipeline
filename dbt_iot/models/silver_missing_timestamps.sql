-- Silver: report every 5-minute slot where a sensor has NO reading.
-- We only REPORT gaps, we do not fill them (same decision as pandas and Databricks).
-- 1. build the full 5-minute grid, 2. pair it with every sensor (cross join),
-- 3. left join the real readings and keep the slots with no match.
{{ config(materialized='table') }}

with bounds as (
    select
        min(reading_time) as start_time,
        max(reading_time) as end_time
    from {{ ref('silver_readings') }}
),

grid as (
    select unnest(generate_series(start_time, end_time, interval 5 minute)) as grid_time
    from bounds
),

sensors as (
    select distinct sensor_id from {{ ref('silver_readings') }}
),

expected as (
    select s.sensor_id, g.grid_time
    from sensors s
    cross join grid g
)

select
    e.sensor_id,
    e.grid_time as missing_time
from expected e
left join {{ ref('silver_readings') }} r
    on r.sensor_id = e.sensor_id
   and r.reading_time = e.grid_time
where r.reading_time is null
