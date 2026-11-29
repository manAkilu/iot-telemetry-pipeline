-- Dimension: one row per 5-minute slot (288 rows).
-- Built from the full grid, so it includes slots where a sensor sent nothing.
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
)

select
    grid_time                as reading_time,
    cast(grid_time as date)  as reading_date,
    hour(grid_time)          as hour_of_day,
    minute(grid_time)        as minute_of_hour
from grid
