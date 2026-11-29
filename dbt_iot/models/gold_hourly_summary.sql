-- Gold: hourly summary per sensor, one row per sensor per hour.
-- Includes the counts needed to trust the numbers (imputed values and
-- replaced spikes).
{{ config(materialized='table') }}

select
    sensor_id,
    date_trunc('hour', reading_time)                    as reading_hour,
    count(*)                                            as readings,
    round(avg(temperature), 2)                          as avg_temperature,
    round(min(temperature), 2)                          as min_temperature,
    round(max(temperature), 2)                          as max_temperature,
    sum(case when temperature_imputed then 1 else 0 end) as imputed_readings,
    sum(case when is_spike then 1 else 0 end)            as spikes_replaced
from {{ ref('silver_clean') }}
group by sensor_id, date_trunc('hour', reading_time)
