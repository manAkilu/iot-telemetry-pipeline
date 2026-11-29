-- Silver step 3a: spike detection method 1, rolling z-score.
-- Compare each reading with the mean and spread of the previous 12 readings
-- (the current row is excluded). Flag it if |z| > 4.0.
-- Needs at least 3 readings in the window, otherwise no flag.
{{ config(materialized='table') }}

with stats as (
    select
        sensor_id,
        reading_time,
        temperature,
        temperature_imputed,
        avg(temperature)        over w as roll_mean,
        stddev_pop(temperature) over w as roll_std,
        count(temperature)      over w as roll_n
    from {{ ref('silver_filled') }}
    window w as (
        partition by sensor_id order by reading_time
        rows between 12 preceding and 1 preceding
    )
)

select
    *,
    (temperature - roll_mean) / nullif(roll_std, 0) as z,
    coalesce(
        roll_n >= 3 and abs((temperature - roll_mean) / nullif(roll_std, 0)) > 4.0,
        false
    ) as is_spike_z
from stats
