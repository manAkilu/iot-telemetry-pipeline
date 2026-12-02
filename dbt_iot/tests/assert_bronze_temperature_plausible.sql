-- Fails if any bronze reading is outside a physically plausible range.
-- Missing temperatures are allowed in bronze (they are filled in silver).
select *
from {{ ref('bronze_readings') }}
where temperature is not null
  and (temperature < -40 or temperature > 80)