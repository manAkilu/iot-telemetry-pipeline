# Progress Log

Study log for my 12-week data engineering plan. Project: IoT telemetry pipeline.

## 8 Nov (Day 1)
- Installed and checked Python 3.13, Git and VS Code
- Created the GitHub repo with README and .gitignore
- Set up Git name and email

## 9 to 10 Nov
- Finished the Intro to SQL tutorial
- Solved 3 easy DataLemur problems
- Continued the WorldQuant data science course (capped at about 1 hour a day)

## 11 Nov
- Signed up for Databricks Free Edition and verified my account
- Practised window functions: LAG, LEAD, ROW_NUMBER, RANK, DENSE_RANK
- Practised running totals and moving averages
- Latest row per group pattern with ROW_NUMBER and a CTE

## 12 Nov
- Practised self-joins, left joins and gap detection (ON versus WHERE with a left join)
- Practised INSERT, UPDATE, DELETE and DESCRIBE HISTORY in Databricks
- Read about star schemas: fact tables hold measurements and foreign keys, dimension tables describe the who, what and where
- Compared MySQL and PostgreSQL versions of a DataLemur problem (CASE WHEN versus FILTER)
- Self-test done: moving average, change from previous reading, latest reading per sensor

## 13 Nov
- Set up a .venv with pandas and polars
- Recreated my SQL queries in pandas (groupby, shift, rolling)
- Wrote simulate_sensors.py: spikes, duplicates, missing values, dropped rows and shuffling
- Checked the output with explore.py (855 rows, 18 missing, 13 duplicates, unsorted)
- Added raw_readings.csv and .vscode to .gitignore
- Started clean_readings.py (duplicates and sorting)

## 16 Nov
- Finished the cleaning steps in clean_readings.py: kept the best duplicate (sorted so a real value comes before NaN), interpolated the 16 missing temperatures per sensor and flagged them in temperature_imputed
- Wrote spike detection: rolling z-score (against the previous readings) and rolling median with MAD
- Wrote evaluate_spikes.py, which compares the flags with spike_truth.csv and prints precision, recall and F1
- First result on seed 42: all spikes found by MAD, z-score missed 3

## 17 Nov
- Tested the detectors on three more seeds (7, 1 and 2) without changing any thresholds
- Set the seed back to 42 and checked that the original results are reproduced

## 18 Nov
- Added handle_spikes: keeps the previous reading in temperature_before_spike_fix, flags a spike where both detectors agree, blanks those readings and interpolates them per sensor
- Seed 42: 5 spikes replaced, maximum temperature fell from 43.1 to 42.9, because the 3 spikes the z-score misses are left in
- Committed the evaluation work and stopped tracking generated files (spike_truth.csv, raw_readings.csv)
- Added find_missing_timestamps: builds the full 5-minute grid per sensor and compares it with the readings that exist
- Result on seed 42: 24 readings never arrived (A 12, B 4, C 8). 840 rows + 24 missing = 864, which is 3 sensors x 288 readings
- Decision: the gaps are reported, not filled, because filling them would invent readings that never existed. Short gaps could be interpolated later and flagged
- Added save_outputs: the cleaned data goes to clean_readings.csv (840 rows) and the gaps to missing_timestamps.csv (24 rows)
- Rewrote the README with the results, limits and run instructions

## 20 Nov
- Pushed the cleaned-data and README commit to GitHub and checked the repo page
- Tidied this log
- Stage 1 of the project (raw data to clean data) is finished

## Spike detection results

Settings: window 12, z-score threshold 4.0 (needs at least 3 earlier readings), MAD threshold 5.0 (centred window, median needs at least 6 readings, MAD at least 3), spikes of +15 degrees on about 1% of rows. Each cell is precision / recall.

| Method | Seed 42 | Seed 7 | Seed 1 | Seed 2 | Average precision | Average recall |
|---|---|---|---|---|---|---|
| z-score | 62.5% / 62.5% | 77.8% / 100% | 77.8% / 87.5% | 72.7% / 100% | 72.7% | 87.5% |
| MAD | 80.0% / 100% | 53.8% / 100% | 72.7% / 100% | 80.0% / 100% | 71.6% | 100% |
| both agree | 100% / 62.5% | 100% / 100% | 87.5% / 87.5% | 88.9% / 100% | 94.1% | 87.5% |

What I learned:
- MAD found every spike on all four seeds, but about 3 in 10 of its flags were false alarms.
- The z-score missed spikes when two spikes landed close together on one sensor. The earlier spike inflated the standard deviation and hid the next one (masking).
- Requiring both methods to agree gave the fewest false alarms (at most one per run) but sometimes missed spikes.
- After seed 42 alone I thought MAD was the best choice. Testing more seeds showed that was because I had tuned on that data.

Decision: use "both agree" as the spike flag, because false alarms trigger unnecessary checks. If missing a fault were the bigger problem, I would use MAD alone.

Limits:
- Only 31 spikes across four runs, so the percentages are noisy.
- Every spike is a large +15 degrees. Real faults are subtler, so these scores are probably optimistic.
- I tuned the thresholds on seed 42, then tested on three other seeds.

## Lessons learned
- Save the file before running it. Most "it did not work" moments were unsaved files.
- Python code goes in the editor and runs with `python file.py`. The terminal is for commands.
- Assign results back (`df = df.drop(...)`), or the change is lost.
- A condition in a left join's ON clause and one in WHERE give different results.
- `.gitignore` does not stop tracking files already committed. Use `git rm --cached <path>`.
- Deduplicate on the business key (sensor and time), and decide which duplicate to keep.
- Flag values before filling them, so I always know which ones are real.
- A trailing window that includes an earlier outlier can hide the next one. Median and MAD resist this.
- Tune on one dataset and test on others before trusting a result.
- Change one parameter at a time, or I cannot tell which change helped.

## 20 Nov
- Installed Docker Desktop and checked it with hello-world
- Wrote requirements.txt, .dockerignore and a Dockerfile
- Built the image and ran the whole pipeline in a container. The output matched my Mac run exactly (840 rows, 5 spikes replaced, 24 missing timestamps, same precision and recall)
- Added a shared folder (volume) so the container writes its CSV files to output/ on my Mac. Changed the Dockerfile to run the scripts from /output
- Confirmed that the four CSV files appear in output/
- Compared the container's clean_readings.csv with the one from my Mac. Same shape, same flags, temperatures equal within tolerance (biggest difference 7e-15). A plain diff showed differences only in the last digits of the decimals
- Lesson: compare numeric files with a tolerance (np.allclose), not with a text diff


## 21 to 24 Nov
- Started the Databricks Academy data engineering course
- Unity Catalog names have three parts: catalog.schema.table. A UC table is a normal table registered in Unity Catalog
- Created tables from the same CSV in two ways: code (CREATE TABLE AS SELECT with read_files) and the upload page in Catalog Explorer. The table also has a _rescued_data column, which was all null because the file read cleanly
- Practised INSERT, UPDATE and DELETE on a UC table, then DESCRIBE HISTORY and time travel
- COPY INTO loads files into an existing table and remembers which files it has loaded, so a re-run loads 0 rows (idempotency)
- Built a bronze, silver and gold pipeline and ran it as a job with two tasks, where Silver-Gold waits for Setup-Bronze
- Lessons: course notebooks set the catalog and schema for the session, so run the setup cell at the top again in each session. A missing setup gives empty variables, so use the full catalog.schema.table name when in doubt

## 25 Nov
- Finished the Databricks Academy course. Skipped the bonus declarative pipeline lessons (the one I tried failed because the notebook variables were empty)
- Started my own project in Databricks: created schema workspace.iot and volume workspace.iot.raw, then uploaded raw_readings.csv from my Docker output folder
- Built bronze_readings with COPY INTO: 855 rows, 18 missing temperatures, 0 corrupt files. The first attempt failed with DELTA_FAILED_TO_MERGE_FIELDS because the CSV timestamp was read as text. Fixed by adding inferSchema (casting in the load query also works)
- Bronze keeps the raw data as it arrived, including duplicates and missing values. Cleaning happens in silver
- Built silver_readings: removed duplicates by (sensor_id, reading_time) with ROW_NUMBER, keeping the real value over NULL. 840 rows, 16 missing, same as pandas

## 26 Nov
- Built silver_filled: filled the missing temperatures per sensor with LAST_VALUE and FIRST_VALUE window functions (Databricks SQL has no interpolate). 0 missing, 16 imputed
- Built silver_zscore: rolling z-score over the previous 12 readings. 8 spikes, the same rows as pandas, including the same 3 false alarms
- Built silver_spikes: rolling median and MAD. Databricks median() does not accept ORDER BY or a frame, so I used collect_list over a frame, array_sort, then the middle element. Counts match pandas: z-score 8, MAD 10, both agree 5. This also confirmed the centred window is 6 rows before and 5 after
- Built silver_clean: replaced the 5 spikes where both detectors agree by interpolating per sensor, and kept temperature_before_spike_fix. Replaced values match pandas
- Built gold_hourly_summary, one row per sensor per hour (average, minimum, maximum, readings, imputed readings, spikes replaced). Totals match silver: 72 rows, 840 readings, 16 imputed, 5 spikes
- Hours with fewer than 12 readings are the missing timestamps. The 04:00 hour for sensor A shows the missed spike (maximum 42.88), which is the trade-off of choosing both agree

## 28 Nov
- Added the missing-timestamps step in SQL: a full 5-minute grid (288 slots) crossed with the three sensors, then a left join to silver_readings. 24 missing timestamps, same as pandas (A 12, B 4, C 8), saved as silver_missing_timestamps. As in pandas, the gaps are reported, not filled
- Reconciled the layers: bronze 855, silver 840, gold 72 rows with 840 readings, 16 imputed and 5 spikes replaced
- Ran the whole notebook with Run all to check it can run top to bottom. Every table uses CREATE OR REPLACE and bronze uses COPY INTO, so the re-run changed no numbers
- Packaged the notebook as a Databricks job with one notebook task. The run succeeded and the numbers did not change
- Exported the notebook as a source file and searched it for my email and name before committing. Added a tidied copy to the databricks folder in the repo: scratch cells removed, comments added
- Updated the README with a Databricks section

## 29 Nov
- Designed a small star schema on paper first. Grain: one row per sensor per 5-minute reading, because a summary can always be made from detail but not the other way round
- Built dim_sensor (3 rows) with simulated locations and types, and a table comment that says they are invented. Renamed one sensor from Cold storage to Workshop, because its temperatures were nowhere near cold
- Built dim_time (288 rows) from the full 5-minute grid, so it also has the slots where a sensor sent nothing
- Built fact_readings (840 rows) from silver_clean. Checks: 840 distinct sensor and time pairs (the grain holds), 16 imputed, 5 spikes replaced, 0 rows without a match in either dimension
- Wrote a star query for the average temperature per location per hour (72 rows). Boiler room at hour 4 gave 28.9, the same as sensor A at 04:00 in gold_hourly_summary
- Added the star schema to the SQL file in the repo and updated the README
- Re-ran the Databricks job after adding the star schema. It succeeded and the star check still gave 840 / 840 / 16 / 5 / 0
- Installed dbt with the DuckDB adapter (dbt Core 1.12, Python 3.13 worked). Chose DuckDB because it needs no account or token
- Built the dbt project in dbt_iot: bronze, silver_readings, silver_filled, silver_zscore, silver_spikes, silver_clean, silver_missing_timestamps, gold_hourly_summary, dim_time and fact_readings, plus dim_sensor as a seed. Every model matched Databricks (840 / 16 / 8 / 10 / 5 / 24 / 72 and max temperature 43.1 to 42.9). DuckDB's median() accepts a window frame, so no collect_list workaround was needed
- Added descriptions and 12 tests (not_null, unique, relationships). All pass
- Proved the tests work: a copy of the raw file with a row from an unknown sensor made the relationships test fail (Got 1 result). Rebuilt from the real file afterwards
- Noticed that dbt build had already written the bad row to the tables before the test failed, so the error is loud but late
- Made the raw file path a dbt variable instead of a fixed path

## 29 to 30 Nov (Dagster)
- Installed Dagster 1.13 next to dbt in the same .venv. The install pulled in a newer protobuf than dbt allows, so pip reported a clash. Fixed it by pinning protobuf below 7 and an older grpcio-health-checking. dbt build still passed 23 and Dagster still imported
- Built the first Dagster asset, raw_readings, which runs the simulator from the output folder like the Docker image does. Checked that the file was really rewritten by its timestamp, not only by the row count
- Added the dbt project with dagster-dbt: every model and seed became an asset and the 12 tests became asset checks
- Linked raw_readings to bronze_readings with a custom translator, because the bronze model reads the CSV directly and Dagster could not see that dependency. The first attempt left out the dbt resource in the definitions and failed to load. I replaced the whole file to fix it
- One Materialize all ran the simulator and then dbt build: 12 assets, 12 checks, all passing, 11 seconds
- Saved the package versions in requirements-orchestration.txt

## 30 Nov (GitHub Actions)
- Added a GitHub Actions workflow that installs the packages, runs the simulator and runs dbt build with the 12 tests. The first run passed in 41 seconds. GitHub showed a warning that the checkout and setup-python actions run on a Node.js version that is being retired. It is harmless for now
- Proved that CI catches a bad change: made a branch, removed sensor C from the dim_sensor seed and opened pull request #1. The check failed after 27 seconds on the relationships test
- The merge button stayed enabled, so a red check does not block merging unless branch protection requires it
- Closed the pull request without merging, deleted the branch and went back to main. Practised branches, commits and pull requests for the first time

## Lessons learned 
## 1 to 10 Dec (incremental loading, checks, schedule, BigQuery)
- Made the simulator able to create several daily files (--days). Day 1 stays byte-for-byte identical
- Made the dbt bronze model incremental: each daily file is loaded once. A rerun adds nothing and a new day adds only its own rows
- Added bronze tests, a gold-to-dim_sensor test, a temperature range test and a file size test (19 tests). Proved each one with its own broken file
- Turned on branch protection and moved to branches and pull requests. Updated the GitHub action versions, removed scratch files and rewrote the top of the README
- Added a Dagster daily schedule and DAGSTER_HOME for the run history
- Created a BigQuery sandbox project, uploaded the star schema (3, 1152, 3358 and 288 rows) and checked day 1 again: 840, 16, 5 and Boiler room hour 4 average 28.9
- Built a Dataform model (daily_sensor_summary) with three assertions and made one fail on purpose

## (Databricks)
- Databricks median() as a window function does not accept a frame, so a rolling median needs collect_list, array_sort and the middle value
- When a load fails on a type mismatch, check how the file is read (text versus timestamp) before changing the table
- Check each SQL step against the pandas result before moving on. Matching counts show the two versions agree
- A fixed cut-off in a replace step (like temperature above 100) can silently do nothing. Use the flag column
- Use CREATE OR REPLACE TABLE for pipeline tables. CREATE TABLE IF NOT EXISTS skips the cell on a re-run and keeps stale data without any error
- COPY INTO remembers the files it already loaded, so re-running the job does not create duplicate rows. INSERT INTO would
- Run all from the top is the real test before making a job, because clicking cells one by one can hide an order problem
- Search an exported file for personal details (grep for "@" and my name) before committing it
- Decide the grain first in a star schema: what one row of the fact table means. Then test it (distinct sensor and time pairs must equal the row count)
- A plain join silently drops rows with no match, so compare the joined row count with the expected one
- Descriptions go in dimension tables, so renaming a location is a one-table change and the fact table stays the same
- Invented sample data needs a clear label (a table comment and a README note), and its values should fit the story


## (dbt)
- ref() makes dbt build the models in dependency order and draws the lineage graph for free
- A seed is a small CSV in the repo that dbt loads as a table. Good for small fixed reference data
- A test suite that has never failed proves nothing. Break a copy of the data on purpose and check that the right test fails
- dbt build runs a model and then its tests, and skips every model after a failed test. Tests on the bronze layer therefore stop bad rows from reaching silver and gold, but only for problems the tests describe
- An incremental model keeps its data between runs, so a demo with a bad file needs --full-refresh. Otherwise the bad rows stay in the table
- Only the checks I write are tested. The bad row also reached the gold table, where nothing checked it
- Pasting comment lines into the zsh terminal gives harmless "command not found: #" errors
- A singular test is a SQL query that returns the bad rows, and it passes when it returns nothing
- Test each new check with its own broken file, one problem at a time, so a failure points at the right test

## (Dagster)
- An asset is a thing the pipeline produces. Dagster shows the assets as a graph, runs them on demand and keeps a run history
- Dagster only knows the dependencies it can see. If a model reads a file directly, the link to the asset that makes the file has to be declared
- Without a DAGSTER_HOME folder the run history is temporary and is deleted when Dagster stops
- The asset list can show stale status for a moment after a run. Reload the page before assuming something failed
- When pip reports a dependency clash, read which packages disagree. Check that both tools still work after the fix, and pin the versions in a file
- A row count alone does not prove a file was rewritten. Check the timestamp too
- Setting DAGSTER_HOME keeps the run history. A run was still listed after stopping and restarting Dagster
- dbt singular tests also show up in Dagster as asset checks, so the check count matches the dbt test count
- A schedule is a job plus a cron time. It stays off until it is switched on, and Dagster has to be running for it to fire
- Preview tick result lets me test a schedule without waiting for the clock
- When a Dagster page hangs, curl http://127.0.0.1:3000/server_info shows whether the server or the browser is stuck. Restarting fixed it once, and I never found the cause

## (CI)
- CI runs the project on a clean machine, so a green check shows it works from scratch and not only on my Mac
- A check that has never failed proves little. Open a pull request with a deliberate mistake and watch it turn red
- A red check does not block merging by default. Branch protection has to require it
- Branch protection makes the check mandatory: nothing reaches main except through a pull request whose dbt-build check has passed
- git checkout -b makes a branch and carries uncommitted changes along, so commit only the files I name
- On macOS, sed needs -i '' to edit a file in place

## (incremental loading)
- An incremental model builds the table on the first run and afterwards only adds new rows. is_incremental() is how the model knows which case it is in, and --full-refresh forces a rebuild
- Test both halves: a second run with nothing new must add nothing, and a new file must add only its own rows
- When changing a data generator, the old output must stay byte-for-byte identical (cmp prints nothing when two files match)
- A generator that draws a new base value every day makes sensors jump at midnight. Draw it once and reuse it
- Check which folder the terminal is in before running a script that writes files. A swallowed prompt left test files in the project
- Passing tests do not prove the numbers are right. 4 days should have 3456 readings, the fact table has 3358, and the 98 missing timestamps match
- Make the big raw layer incremental and rebuild the smaller layers, unless a model needs earlier rows as context (rolling windows), which makes incremental harder

## (BigQuery and Dataform)
- Auto-detect cannot tell a header from data when every column is text. Set the header rows to skip and give the schema by hand
- After loading data into a new system, check the same totals again (840, 16 and 5 in every version)
- Dataform needs the location set (defaultLocation: EU), or it looks for the data in the wrong place
- A check on a table that does not exist yet shows a compile error until the first run. Run the table first
- Dataform keeps the failing rows of every assertion as a view in BigQuery, which is how to debug a failed check
- A blocked pop-up window can silently stop a run from starting
- The sandbox needs no billing. Some extra metadata features want it and fail harmlessly

## Next
- More checks: freshness (is the newest file recent enough)
- Dagster daily partitions, so each scheduled run loads one new daily file
- Tidy the README, then start applying (end of Week 8)
- Load BigQuery with a script instead of uploading files by hand
- A couple of DataLemur SQL problems each day
- Later: close the small gaps (docker compose with a local database, Polars practice, API ingestion)