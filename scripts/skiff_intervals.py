"""Read an unaccelerated Unreal log. No simulation, network or writes.

Usage: python scripts/skiff_intervals.py /path/to/LiveUniverse.log
"""
from collections import Counter, defaultdict
from datetime import datetime
from pathlib import Path
import re
from statistics import median
import sys

TAG = re.compile(
    r"^\[([0-9.:-]+)\].*?WATCH (\d+)/(\w+)/\d+/\d+/(\d+)/([01])/\d+ "
    r"owner=1 x=([0-9.-]+) y=([0-9.-]+) kg=([0-9.]+)"
)


def read(log):
    events = defaultdict(list)
    with log.open(errors="replace") as stream:
        for line in stream:
            m = TAG.match(line)
            if not m:
                continue
            time, ship, stage, serial, loaded, x, y, fuel = m.groups()
            rows = events[int(ship)]
            key = (stage, int(serial), int(loaded))
            if rows and rows[-1][1:4] == key:
                continue  # Same duty, fresh authority grant.
            instant = datetime.strptime(time, "%Y.%m.%d-%H.%M.%S:%f")
            rows.append((instant, *key, float(x), float(y), float(fuel)))
    return events


def report(log):
    intervals, fills, legs, counts = [], [], [], Counter()
    for ship, rows in sorted(read(log).items()):
        pumps = [r for r in rows if r[1] == "fueling"]
        visits = []
        for a, b in zip(pumps, pumps[1:]):
            if b[0] <= a[0] or b[2] < a[2]:
                raise ValueError(f"Nonchronological visit history for skiff {ship}")
            visits.append((b[0] - a[0]).total_seconds() / 60)
            counts[b[2] - a[2]] += 1
        intervals.extend(visits)
        fills.extend(200 - r[-1] for r in pumps)
        for a, b in zip(rows, rows[1:]):
            if (a[1] == b[1] == "on_route" and 145 < abs(a[4] - b[4]) < 147
                    and abs(a[5] - b[5]) < 0.1):
                legs.append(((b[0] - a[0]).total_seconds(), a[-1] - b[-1], a[3]))
        if visits:
            print(f"{ship:02}: {len(visits)} intervals, median {median(visits):.2f} min")

    print("Deliveries per interval:", dict(counts))
    for label, values in [
        ("Visit interval (min)", intervals),
        ("Room in tank on arrival (kg)", fills),
        ("Rack crossing (s)", [t for t, _, _ in legs]),
        ("Rack crossing (kg)", [g for _, g, _ in legs]),
        ("Loaded (kg)", [g for _, g, loaded in legs if loaded]),
        ("Empty (kg)", [g for _, g, loaded in legs if not loaded]),
    ]:
        if values:
            print(f"{label}: n={len(values)} min={min(values):.3f} "
                  f"median={median(values):.3f} max={max(values):.3f}")


if __name__ == "__main__":
    report(Path(sys.argv[1]))
