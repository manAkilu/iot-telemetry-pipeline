# IoT Telemetry Pipeline

An end-to-end data engineering project built around simulated IoT sensor data. A simulator produces messy daily CSV files, a medallion pipeline (bronze, silver, gold) cleans them and detects sensor faults, and the result is a star schema ready for analysis. The same pipeline is built three ways (pandas, Databricks SQL and dbt on DuckDB), and the three versions give matching numbers.

**Stack:** Python and pandas, Docker, Databricks SQL, dbt (DuckDB), Dagster, GitHub Actions, BigQuery and Dataform.

## How the data flows

```
simulator (daily CSV files)
  -> bronze: raw rows exactly as they arrived (loaded incrementally, each file once)
  -> silver: duplicates removed, gaps filled, spikes detected and replaced
  -> gold: hourly summary and a star schema (fact_readings, dim_sensor, dim_time)
```

Quality is checked with 19 dbt tests, including checks for plausible temperatures and expected file sizes, which run on every pull request in GitHub Actions. A failing test on the bronze layer stops the bad rows before silver and gold are built. Dagster shows the whole flow as one asset graph.

## What it does

1. **Simulates** three temperature sensors that report every 5 minutes for 24 hours, then adds realistic mess: sudden spikes, duplicate rows, missing values, missing timestamps and out-of-order rows.
2. **Cleans** the data: removes duplicates, fills missing temperatures per sensor, flags and replaces spikes, and lists the readings that never arrived.
3. **Evaluates** the spike detection against a known answer key, using precision and recall.

## Spike detection results

Two detectors flag spikes: a rolling z-score and a rolling median with MAD. A reading counts as a spike when both agree. Results on four random seeds (precision / recall):

| Method | Average precision | Average recall |
|---|---|---|
| z-score | 72.7% | 87.5% |
| median and MAD | 71.6% | 100% |
| both agree | 94.1% | 87.5% |

Median and MAD found every spike but raised more false alarms. The z-score sometimes missed a spike that came shortly after another one on the same sensor. Requiring both to agree gave the fewest false alarms.

**Limits:** only 31 spikes across the four runs, and every simulated spike is a large +15 degrees. Real faults are usually smaller, so these scores are probably optimistic.

## How to run it

```
python -m venv .venv
source .venv/bin/activate
pip install pandas polars
python simulate_sensors.py
python clean_readings.py
python evaluate_spikes.py
```
### Run it with Docker

```
mkdir output
docker build -t iot-pipeline .
docker run --rm -v "$(pwd)/output:/output" iot-pipeline
```

This runs the simulator, the cleaning script and the evaluation in one container and prints the results. The `-v` part shares the `output` folder with the container, so the CSV files it creates (raw, clean, missing timestamps and the spike answer key) appear on your computer.

## Databricks version (bronze, silver, gold, star schema)

The same cleaning logic is rebuilt in Databricks SQL (Free Edition) as a medallion pipeline, with a small star schema on top. The code is in `databricks/iot_bronze_silver_gold.sql`.

| Layer | Table | What it holds |
|---|---|---|
| Bronze | `bronze_readings` | the raw CSV exactly as loaded (855 rows) |
| Silver | `silver_readings` | duplicates removed (840 rows) |
| Silver | `silver_filled` | missing temperatures interpolated and flagged |
| Silver | `silver_zscore`, `silver_spikes` | both spike detectors, a spike is where both agree |
| Silver | `silver_clean` | spikes replaced, original value kept in `temperature_before_spike_fix` |
| Silver | `silver_missing_timestamps` | the 5-minute slots with no reading (reported, not filled) |
| Gold | `gold_hourly_summary` | one row per sensor per hour (72 rows) |
| Gold (star) | `fact_readings` | one row per sensor per 5-minute reading (840 rows): temperature and flags |
| Gold (star) | `dim_sensor` | one row per sensor: location and type |
| Gold (star) | `dim_time` | one row per 5-minute slot (288 rows): date, hour, minute |

The totals match the pandas version: 840 readings, 16 imputed values, 5 spikes replaced and 24 missing timestamps (A 12, B 4, C 8). Every table is built with `CREATE OR REPLACE` and bronze loads with `COPY INTO`, so the notebook can be re-run safely, and it runs as a Databricks job.

**Star schema.** The grain of `fact_readings` is one row per sensor per reading. It points to the two dimensions with `sensor_id` and `reading_time`. Checks confirm that no sensor and time pair appears twice and that every fact row matches both dimensions. The hourly gold table and the star give the same averages.

**Simulated data:** the sensor locations and types in `dim_sensor` (Boiler room, Warehouse, Workshop) are invented for this project. The simulator does not create them, and all three sensors behave alike.

To try it: put `raw_readings.csv` in a Databricks volume at `/Volumes/workspace/iot/raw/`, then import the SQL file as a notebook and run it.

## dbt version (DuckDB)

The same pipeline is also built as dbt models on DuckDB, in `dbt_iot/`: 10 models, 1 seed (`dim_sensor`) and 19 tests. The numbers match the pandas and Databricks versions (840 rows, 16 imputed, 5 spikes replaced, 24 missing timestamps, 72 hourly rows).

```
pip install dbt-duckdb
cd dbt_iot
dbt build --profiles-dir .
```

`bronze_readings` reads every daily file in `output/` (`raw_readings.csv`, `raw_readings_2026-11-14.csv`, ...), so run the simulator or the Docker image first. `python simulate_sensors.py --days 4` creates four daily files. The file path is a dbt variable (`raw_path`), so another file can be tested.

**Incremental loading:** `bronze_readings` is an incremental model. Each row keeps its `source_file`, and a file that is already in the table is never loaded again, so a new daily file only adds its own rows. A second run adds nothing, and a fourth day adds exactly that day's 855 rows (3 files = 2565 rows, 4 files = 3420). `dbt run --select bronze_readings --full-refresh` rebuilds the table from scratch. **Limit:** silver and gold are still rebuilt in full on every run. Making the spike detection incremental would need a few earlier readings as context for each new day, and a full rebuild is cheap at this size.

**Tests:** `not_null`, `unique` and `relationships` checks, for example every fact row must match a row in `dim_sensor` and `dim_time`. To see the tests catch a bad batch, add a row from an unknown sensor to a copy of the raw file and build from it:

```
dbt build --full-refresh --profiles-dir . --vars '{raw_path: ../output/bad_readings.csv}'
```

The `accepted_values` test on the bronze `sensor_id` fails, and dbt skips every model after it (20 of 28 nodes), so the bad rows never reach silver, fact or gold, which keep their last good version. Bronze itself keeps what arrived. `--full-refresh` is needed because bronze is incremental: without it the bad file's rows would be appended to the real table. Rebuild normally afterwards with `dbt build --full-refresh --profiles-dir .`. **Limit:** this only stops problems the tests describe, and a bad file stays in bronze until it is removed and bronze is rebuilt.

`dim_sensor` is a seed (a small CSV), and its locations and sensor types are simulated.

## Dagster pipeline

`dagster_pipeline.py` puts the whole project in one Dagster asset graph: the simulator (`raw_readings`) feeds the dbt project, so the graph runs from raw data to the gold tables. The dbt models and seed become Dagster assets, and the 19 dbt tests become asset checks.

```
dagster dev -f dagster_pipeline.py
```

Open `http://localhost:3000`, go to Lineage and click Materialize all. One run (about 11 seconds) runs the simulator, then `dbt build`: 12 assets and 19 checks, all passing. The package versions I used are in `requirements-orchestration.txt`.

**Schedule:** `daily_pipeline_schedule` runs the whole job (the simulator, then `dbt build` with all 19 checks) every day at 06:00 Helsinki time. It is switched on in the Dagster UI under Automation, and Dagster has to be running for it to fire. To test it without waiting, use Preview tick result and Launch all. **Limit:** the simulator only creates day 1, so a scheduled run repeats the same file and the incremental bronze model correctly loads nothing new. In a real setup a new file would arrive each day.

**Limits:** Dagster keeps its run history in a temporary folder that is deleted when it stops, unless `DAGSTER_HOME` points to a folder: run `mkdir -p ~/dagster_home` and `export DAGSTER_HOME=~/dagster_home` before `dagster dev`, and the history survives restarts.. The dbt part runs as one `dbt build` command, and the link between the simulator and the bronze model is declared in the code, because the bronze model reads the CSV file directly.

## Continuous integration (GitHub Actions)

On every push to `main` and every pull request, GitHub runs `.github/workflows/dbt.yml` on a clean machine: it installs the packages, generates the raw data with the simulator and runs `dbt build` with all 19 tests. A run takes about 40 seconds.

I checked that it catches a bad change: a pull request that removed sensor C from the `dim_sensor` seed made the `relationships` test fail and the check turned red.

**Limits:** GitHub shows the failure but still lets a red pull request be merged, unless branch protection requires the check, which is not switched on yet. The workflow tests the dbt project only, not the Databricks SQL or the Dagster code.

## BigQuery and Dataform version

The star schema is also loaded into Google BigQuery (free sandbox, EU) and one model is built with Dataform. Four tables (`fact_readings`, `dim_sensor`, `dim_time` and `gold_hourly_summary`) were exported from the DuckDB database as CSV files and uploaded with a schema written by hand. The row counts match (3, 1152, 3358 and 288), and the first day gives the same totals as every other version: 840 readings, 16 imputed values and 5 spikes replaced.

The Dataform code is in `dataform/`, a copy of the repository kept in Google Cloud. `daily_sensor_summary` builds one row per sensor per day from the fact table and `dim_sensor`, with three assertions: no sensor and day appears twice, the key and average columns are never empty, and no sensor has more than 288 readings in a day. I made the last one fail on purpose (limit 280) and it returned exactly the four rows that broke the rule.

**Limits:** the tables were uploaded by hand from CSV files, so this part is not automated or scheduled. I believe sandbox tables are deleted after about 60 days. The Dataform runs also show a metadata warning that needs billing, which does not affect the tables or the assertions.

## Files

- `simulate_sensors.py` creates `raw_readings.csv` and the answer key `spike_truth.csv`
- `clean_readings.py` cleans the data and writes `clean_readings.csv` and `missing_timestamps.csv`
- `evaluate_spikes.py` scores the spike detection
- `databricks/iot_bronze_silver_gold.sql` is the Databricks SQL version of the pipeline (bronze, silver, gold)
- `LOG.md` is my study log with decisions and lessons
- `Dockerfile` builds the image that runs the three scripts
- `requirements.txt` lists the Python libraries (pandas and numpy)
- `.dockerignore` keeps local files out of the image
- `dbt_iot/` is the dbt project on DuckDB (models, seed, tests)
- `dagster_pipeline.py` is the Dagster asset graph (simulator and dbt project)
- `requirements-orchestration.txt` lists the package versions used for dbt and Dagster
- `.github/workflows/dbt.yml` runs the simulator and `dbt build` on every push and pull request
- `dataform/` is a copy of the Dataform code used in BigQuery (settings, sources and the daily summary model)

## Status

Stage 1 (raw data to clean data), Docker packaging, the Databricks pipeline (bronze, silver, gold and a star schema, run as a job), the same pipeline in dbt with incremental loading and 19 tests, a Dagster graph with a daily schedule, GitHub Actions with branch protection, and a BigQuery and Dataform version of the gold layer are finished. Next: loading BigQuery from a script instead of by hand, and applying for roles.