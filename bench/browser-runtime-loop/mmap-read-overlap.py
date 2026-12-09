"""Summarize MAPREAD and EXECLEVEL records from one or more instrumented VM logs."""

import argparse
import csv
import re
import sys
import tarfile
from collections import defaultdict
from pathlib import Path


def summarize(disk, logs, output):
    with tarfile.open(disk) as archive:
        sizes = {member.offset_data: member.size for member in archive if member.isfile()}

    writer = csv.writer(output, lineterminator="\n")
    writer.writerow(["vm", "launch", "disk_reads", "requested_bytes", "file_bytes",
                     "distinct_file_bytes", "repeat_exact_reads", "repeat_exact_ns",
                     "disk_callback_ns"])
    for vm, log in enumerate(logs):
        text = log.read_text()
        assert "solo5_exit(0)" in text and re.search(r"^RUN 16 ", text, re.M)
        frequencies = {int(i): int(hz) for i, hz in
                       re.findall(r"^EXECLEVEL (\d+) (\d+) \d+", text, re.M)}
        assert sorted(frequencies) == list(range(1, 17))
        launches = defaultdict(list)
        for row in re.findall(r"^MAPREAD (\d+) \d+ (-?\d+) (\d+) (\d+) (\d+)", text, re.M):
            launch, file_id, offset, length, ticks = map(int, row)
            if file_id >= 0:
                launches[launch].append((file_id, offset, length, ticks))
        for launch, hz in sorted(frequencies.items()):
            ranges = defaultdict(list)
            seen = set()
            requested = file_bytes = repeated = repeat_ticks = total_ticks = distinct = 0
            for file_id, offset, length, ticks in launches[launch]:
                available = max(0, min(length, sizes[file_id] - offset))
                ranges[file_id].append((offset, offset + available))
                requested += length
                file_bytes += available
                total_ticks += ticks
                signature = (file_id, offset, length)
                if signature in seen:
                    repeated += 1
                    repeat_ticks += ticks
                seen.add(signature)
            for intervals in ranges.values():
                stop = 0
                for start, end in sorted(intervals):
                    distinct += max(0, end - max(start, stop))
                    stop = max(stop, end)
            writer.writerow([vm, launch, len(launches[launch]), requested, file_bytes,
                             distinct, repeated, round(repeat_ticks * 1e9 / hz),
                             round(total_ticks * 1e9 / hz)])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("disk", type=Path)
    parser.add_argument("logs", nargs="+", type=Path)
    args = parser.parse_args()
    summarize(args.disk, args.logs, sys.stdout)
