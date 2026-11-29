-- Silver step 3b: spike detection method 2, median and MAD, plus the decision.
-- Window: 12 readings centred on the current one (6 before, 5 after).
-- Unlike Databricks, DuckDB's median() accepts a window frame directly, so no
-- collect_list or array_sort workaround is needed.
-- MAD = median of |value - median|. robust_z = 0.6745 * (value - median) / MAD.
-- Flag it if |robust_z| > 5.0.
-- Decision: a reading is a spike only when BOTH methods agree (is_spike).
{{ config(materialized='table') }}

with with_median as (
    select
        *,
        median(temperature) over w as roll_median
    from {{ ref('silver_zscore') }}
    window w as (
        partition by sensor_id order by reading_time
        rows between 6 preceding and 5 following
    )
),

with_deviation as (
    select *, abs(temperature - roll_median) as abs_dev
    from with_median
),

with_mad as (
    select
        *,
        median(abs_dev) over w as roll_mad
    from with_deviation
    window w as (
        partition by sensor_id order by reading_time
        rows between 6 preceding and 5 following
    )
),

scored as (
    select
        *,
        0.6745 * (temperature - roll_median) / nullif(roll_mad, 0) as robust_z
    from with_mad
),

flagged as (
    select *, coalesce(abs(robust_z) > 5.0, false) as is_spike_mad
    from scored
)

select *, is_spike_z and is_spike_mad as is_spike
from flagged
