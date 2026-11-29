-- Fact: one row per sensor per 5-minute reading (840 rows), from silver_clean.
-- Only measurements and flags live here. Descriptions live in dim_sensor
-- (join on sensor_id) and dim_time (join on reading_time).
{{ config(materialized='table') }}

select
    sensor_id,
    reading_time,
    temperature,
    temperature_before_spike_fix,
    temperature_imputed as is_imputed,
    is_spike            as is_spike_replaced
from {{ ref('silver_clean') }}
