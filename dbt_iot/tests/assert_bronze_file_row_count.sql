-- Fails if a daily file has far fewer or far more rows than expected.
-- A normal file has about 855 rows (3 sensors x 288 readings, with gaps and duplicates).
select
    source_file,
    count(*) as row_count
from {{ ref('bronze_readings') }}
group by source_file
having count(*) < 700 or count(*) > 1000