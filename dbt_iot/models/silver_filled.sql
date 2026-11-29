-- Silver step 2: fill missing temperatures by linear interpolation, per sensor.
-- For each blank, find the previous and next known reading and draw a straight
-- line between them (by row position, not clock time). At the edges, where
-- one side is missing, copy the nearest known value.
-- temperature_imputed marks which values we filled in.
{{ config(materialized='table') }}

with numbered as (
    select
        sensor_id,
        reading_time,
        temperature as raw_temperature,
        row_number() over (partition by sensor_id order by reading_time) as pos
    from {{ ref('silver_readings') }}
),

bounds as (
    select *,
        last_value(raw_temperature ignore nulls) over w_before as prev_temp,
        last_value(case when raw_temperature is not null then pos end ignore nulls) over w_before as prev_pos,
        first_value(raw_temperature ignore nulls) over w_after as next_temp,
        first_value(case when raw_temperature is not null then pos end ignore nulls) over w_after as next_pos
    from numbered
    window
        w_before as (partition by sensor_id order by pos rows between unbounded preceding and current row),
        w_after  as (partition by sensor_id order by pos rows between current row and unbounded following)
)

select
    sensor_id,
    reading_time,
    case
        when raw_temperature is not null then raw_temperature
        when prev_temp is null then next_temp
        when next_temp is null then prev_temp
        else prev_temp + (next_temp - prev_temp) * (pos - prev_pos) / (next_pos - prev_pos)
    end as temperature,
    raw_temperature is null as temperature_imputed
from bounds
