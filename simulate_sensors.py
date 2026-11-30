import argparse

import numpy as np
import pandas as pd

rng = np.random.default_rng(42)

SENSOR_IDS = ["A", "B", "C"]
START = "2026-11-13 00:00"
N_READINGS = 288  # 24 hours at one reading every 5 minutes


def make_clean_readings(start, bases=None):
    # bases: each sensor's typical temperature. Drawn on the first day,
    # then reused so a sensor does not jump to a new level every midnight.
    timestamps = pd.date_range(start, periods=N_READINGS, freq="5min")
    new_bases = {}
    frames = []
    for sensor_id in SENSOR_IDS:
        if bases is None:
            base = rng.uniform(20, 30)  # each sensor has its own typical temperature
        else:
            base = bases[sensor_id]
        new_bases[sensor_id] = base
        noise = rng.normal(0, 0.5, N_READINGS)
        frames.append(pd.DataFrame({
            "sensor_id": sensor_id,
            "reading_time": timestamps,
            "temperature": base + noise,
        }))
    return pd.concat(frames, ignore_index=True), new_bases


def add_mess(df, truth_path="spike_truth.csv", day=0):
    # day shifts the fixed seeds, so every day gets a different pattern.
    # day 0 keeps the original seeds (42, 7, 42), so the first day is unchanged.

    # TODO 1: spikes
    spike_rows = rng.choice(df.index, size=int(len(df) * 0.01), replace=False)
    df.loc[spike_rows, "temperature"] += 15
    df.loc[spike_rows, ["sensor_id", "reading_time"]].to_csv(truth_path, index=False)

    # TODO 2: duplicate about 2% of the rows
    dupes = df.sample(frac=0.02, random_state=42 + day)
    df = pd.concat([df, dupes], ignore_index=True)

    # TODO 3: set about 2% of temperatures to NaN (missing values)
    nan_indices = df.sample(frac=0.02, random_state=7 + day).index
    df.loc[nan_indices, "temperature"] = np.nan

    # TODO 4: drop about 3% of rows (missing timestamps)
    drop_rows = rng.choice(df.index, size=int(len(df) * 0.03), replace=False)
    df = df.drop(index=drop_rows)

    # TODO 5: shuffle the rows so they arrive out of order
    df = df.sample(frac=1, random_state=42 + day)
    return df


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--days", type=int, default=1, help="number of daily files to create")
    args = parser.parse_args()

    bases = None
    for day in range(args.days):
        start = pd.Timestamp(START) + pd.Timedelta(days=day)
        clean, bases = make_clean_readings(start, bases)

        if day == 0:
            raw_path, truth_path = "raw_readings.csv", "spike_truth.csv"
        else:
            date = start.strftime("%Y-%m-%d")
            raw_path = f"raw_readings_{date}.csv"
            truth_path = f"spike_truth_{date}.csv"

        df = add_mess(clean, truth_path, day)
        df.to_csv(raw_path, index=False)
        print(raw_path, df.shape)
        print(df.head())