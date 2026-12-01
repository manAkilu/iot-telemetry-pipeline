-- Bronze: the raw CSV files exactly as they arrived (duplicates and gaps included).
-- No cleaning here, same rule as the Databricks bronze layer.
-- Incremental: a file that is already in this table is never loaded again,
-- so each run only adds the new daily files.
-- raw_path is still a variable, so one specific file can be tested.
{{ config(materialized='incremental') }}

with source as (
    select
        sensor_id,
        cast(reading_time as timestamp) as reading_time,
        temperature,
        filename as source_file
    from read_csv('{{ var("raw_path", "../output/raw_readings*.csv") }}', header = true, filename = true)
)

select * from source
{% if is_incremental() %}
where source_file not in (select distinct source_file from {{ this }})
{% endif %}