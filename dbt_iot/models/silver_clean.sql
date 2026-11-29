-- Silver step 4: replace the spikes.
-- The original value is kept in temperature_before_spike_fix, so nothing is lost.
-- Each spike (both detectors agree) is blanked out and then interpolated,
-- using the same method as silver_filled.
{{ config(materialized='table') }}

with base as (
    select
        sensor_id,
        reading_time,
        temperature as temperature_before_spike_fix,
        case when is_spike then null else temperature end as temp_blanked,
        temperature_imputed,
        is_spike
    from {{ ref('silver_spikes') }}
),

numbered as (
    select
        *,
        row_number() over (partition by sensor_id order by reading_time) as pos
    from base
),

bounds as (
    select *,
        last_value(temp_blanked ignore nulls) over w_before as prev_temp,
        last_value(case when temp_blanked is not null then pos end ignore nulls) over w_before as prev_pos,
        first_value(temp_blanked ignore nulls) over w_after as next_temp,
        first_value(case when temp_blanked is not null then pos end ignore nulls) over w_after as next_pos
    from numbered
    window
        w_before as (partition by sensor_id order by pos rows between unbounded preceding and current row),
        w_after  as (partition by sensor_id order by pos rows between current row and unbounded following)
)

select
    sensor_id,
    reading_time,
    case
        when temp_blanked is not null then temp_blanked
        when prev_temp is null then next_temp
        when next_temp is null then prev_temp
        else prev_temp + (next_temp - prev_temp) * (pos - prev_pos) / (next_pos - prev_pos)
    end as temperature,
    temperature_before_spike_fix,
    temperature_imputed,
    is_spike
from bounds
