"""Explain the detected spikes in plain English.

The facts are computed here in pandas. A language model only turns the facts
into a short summary, so it cannot invent numbers.
"""
import argparse
import pandas as pd

INPUT = "clean_readings.csv"
OUTPUT = "output/spike_summary.txt"


def load_data(path):
    df = pd.read_csv(path, parse_dates=["reading_time"])
    df["is_spike"] = df["is_spike"].fillna(False).astype(bool)
    return df


def build_facts(df):
    spikes = df[df["is_spike"]].sort_values(["sensor_id", "reading_time"])
    typical = df[~df["is_spike"]].groupby("sensor_id")["temperature"].mean()

    lines = [f"Total readings: {len(df)}. Spikes found: {len(spikes)}."]
    for _, row in spikes.iterrows():
        normal = typical[row["sensor_id"]]
        spike_value = row["temperature_before_spike_fix"]
        lines.append(
            f"Sensor {row['sensor_id']} at {row['reading_time']}: "
            f"read {spike_value:.1f} C, normal for this sensor is {normal:.1f} C "
            f"({spike_value - normal:+.1f} C)."
        )
    return "\n".join(lines)


def mock_summary(facts):
    first_line = facts.splitlines()[0]
    return "MOCK SUMMARY (no AI call was made)\n" + first_line


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--real", action="store_true", help="call Claude (not built yet)")
    args = parser.parse_args()

    df = load_data(INPUT)
    facts = build_facts(df)

    print("FACTS:")
    print(facts)

    if args.real:
        raise SystemExit("The real Claude call is not built yet.")
    summary = mock_summary(facts)

    with open(OUTPUT, "w") as f:
        f.write(summary + "\n")
    print("\nSaved to", OUTPUT)


if __name__ == "__main__":
    main()