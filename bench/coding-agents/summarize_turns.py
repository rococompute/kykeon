"""Summarize paired agent turns and reject partial or duplicate rounds."""
import argparse
import json
from collections import defaultdict
from pathlib import Path
from statistics import median

METRICS = ("total", "ready", "cpu")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("samples", type=Path)
    parser.add_argument("--rounds", type=int, required=True, help="expected measured rounds after round zero")
    parser.add_argument("--io", action="store_true", help="include host VM page-ins and disk I/O")
    args = parser.parse_args()
    if args.rounds <= 0:
        parser.error("--rounds must be positive")
    groups = defaultdict(dict)
    modes = set()
    for line in args.samples.read_text().splitlines():
        row = json.loads(line)
        mode = row.get("mode") or row["variant"]
        if "shared_prefix" in row:
            mode += " (shared reads)" if row["shared_prefix"] else " (private reads)"
        if args.io and not all(k in row for k in ("pageins", "disk_read_bytes", "disk_write_bytes")):
            parser.error("--io requires VM I/O counters in every sample")
        samples = groups[row["agent"], mode]
        if row["round"] in samples:
            parser.error(f"duplicate {row['agent']} {mode} round {row['round']}")
        samples[row["round"]] = row
        modes.add(mode)
    if not groups:
        parser.error("empty input")
    agents = sorted({agent for agent, _ in groups})
    for agent in agents:
        for mode in modes:
            if set(groups[agent, mode]) != set(range(args.rounds + 1)):
                parser.error(f"incomplete rounds for {agent} {mode}")
    header = "| Agent | Runtime | Elapsed s | First request s | VM CPU s | Peak footprint MiB |"
    divider = "| --- | --- | ---: | ---: | ---: | ---: |"
    if args.io:
        header += " Page-ins | Disk read MiB | Disk write MiB |"
        divider += " ---: | ---: | ---: |"
    print(header)
    print(divider)
    for agent in agents:
        for mode in sorted(modes):
            rows = groups[agent, mode]
            values = [median(rows[n][k] for n in range(1, args.rounds + 1)) for k in METRICS]
            elapsed, ready, cpu = values
            footprint = median(max(rows[n]["foot"], rows[n].get("peak_foot", 0))
                               for n in range(1, args.rounds + 1))
            line = f"| {agent} | {mode} | {elapsed:.3f} | {ready:.3f} | {cpu:.3f} | {footprint / 1048576:.1f} |"
            if args.io:
                pageins, read, written = [median(rows[n][k] for n in range(1, args.rounds + 1))
                                          for k in ("pageins", "disk_read_bytes", "disk_write_bytes")]
                line += f" {pageins:g} | {read / 1048576:.1f} | {written / 1048576:.1f} |"
            print(line)


if __name__ == "__main__":
    main()
