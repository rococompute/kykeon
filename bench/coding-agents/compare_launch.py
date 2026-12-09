"""Compare complete fresh launches using the existing local 12-command fixture."""
import argparse
import json
import os
import random
import re
import subprocess
import sys
import tempfile
import threading
import time
from itertools import pairwise
from pathlib import Path

from common import AGENTS, FLAGS, ROOT, env, start_server
from cont import run_argv
from vm_usage import pids, usage


# Each client wraps shell stdout differently. Compare the actual shell output.
EXPECTED = [
    "alpha beta gamma", "a.txt", "11", "10", "2:beta", "alpha gamma",
    "alpha beta gamma", "4 bench/b.txt", "c.txt src", "7", "jj ", "BENCH-OK",
]


def tool_output(encoded):
    value = json.loads(encoded)
    if isinstance(value, list):
        value = value[-1]["text"]
    elif value.startswith("{"):
        wrapper = json.loads(value)
        if wrapper.get("exit_code") != 0:
            raise ValueError(f"shell failed: {wrapper}")
        value = wrapper["output"]
    return " ".join(value.removeprefix("exit: 0\n").split())


class AttributionError(RuntimeError):
    pass


def measure(command, environment, pattern, events, phase_memory=False, *, resident_pid=None,
            status_marker=None, expected_outputs=EXPECTED, sample_vm=True):
    accounting = events.with_suffix(".time")
    before = pids(pattern) if sample_vm and not resident_pid else set()
    idle = usage(resident_pid) if sample_vm and resident_pid else None
    if sample_vm and resident_pid and not idle:
        raise AttributionError("resident VM process unavailable")
    events.write_text("")
    stopped = threading.Event()
    sample = {}
    footprint_samples = []
    counters = ("cpu", "pageins", "disk_read_bytes", "disk_write_bytes")
    fields = (*counters, "foot", "rss") if idle else (*counters, "foot", "rss", "peak_foot")

    def monitor():
        pid = resident_pid
        while not stopped.is_set():
            if pid is None:
                candidates = pids(pattern) - before
                if len(candidates) > 1:
                    sample["ambiguous_vm"] = True
                    return
                pid = next(iter(candidates), None)
            current = usage(pid) if pid else None
            if current:
                stamp = time.clock_gettime(time.CLOCK_MONOTONIC)
                if "vm_seen" not in sample:
                    sample["vm_seen"] = stamp - start
                if idle:
                    for key in counters:
                        current[key] -= idle[key]
                footprint_samples.append((stamp, current["foot"], current["cpu"]))
                for k in fields:
                    sample[k] = max(sample.get(k, 0), current[k])
            stopped.wait(.01)

    thread = threading.Thread(target=monitor)
    start = time.clock_gettime(time.CLOCK_MONOTONIC)
    if sample_vm:
        thread.start()
    try:
        run = subprocess.run(["/usr/bin/time", "-p", "-o", accounting, *command],
                             env=environment, stdin=subprocess.DEVNULL,
                             capture_output=True, timeout=120)
        elapsed = time.clock_gettime(time.CLOCK_MONOTONIC) - start
    finally:
        stopped.set()
        if sample_vm:
            thread.join()
    steps = [event for line in events.read_text().splitlines()
             if (event := json.loads(line)).get("tool")]
    ok = (run.returncode == 0 and [s["step"] for s in steps] == list(range(len(expected_outputs) + 1))
          and steps[-1]["done"] and "BENCH-OK" in steps[-1]["last"])
    if status_marker and status_marker not in run.stdout.splitlines():
        raise RuntimeError(f"guest status missing (exit {run.returncode}): {run.stdout[-350:]!r} {run.stderr[-350:]!r}")
    if idle:
        sample.update(idle_foot=idle["foot"], idle_rss=idle["rss"])
    if resident_pid:
        match = re.search(rb"CGROUP_USAGE (\d+) (\d+)", run.stdout)
        if not match:
            raise RuntimeError("missing container cgroup counters")
        sample.update(cgroup_cpu=int(match[1])/1e6, cgroup_peak=int(match[2]))
    if not ok:
        raise RuntimeError(f"failed turn (exit {run.returncode}, {len(steps)} tool requests): {run.stderr[-350:]!r}")
    sample["tool_seconds"] = [current["t"] - previous["t"] for previous, current in pairwise(steps)]
    for step, expected in zip(steps[1:], expected_outputs, strict=True):
        output = tool_output(step["last"])
        if not (output.startswith(expected) if expected == "jj " else output == expected):
            raise RuntimeError(f"step {step['step']} returned {output!r}, expected {expected!r}")
    if sample_vm and ("cpu" not in sample or sample.get("ambiguous_vm")):
        raise AttributionError("could not identify one VM process")
    while footprint_samples and footprint_samples[-1][0] > start + elapsed:
        footprint_samples.pop()
    if len(footprint_samples) >= 2:
        # Integrate only the interval we actually observed. Fresh VM discovery
        # and process exit can leave parts of the complete session unobserved.
        observed = footprint_samples[-1][0] - footprint_samples[0][0]
        mib_seconds = sum((end - begin) * (first + last) / (2 * 1048576)
                          for (begin, first, _), (end, last, _) in pairwise(footprint_samples))
        sample.update(footprint_seconds_observed=observed, footprint_mib_seconds=mib_seconds)
        if idle:
            sample["footprint_mib_seconds_above_idle"] = mib_seconds - observed * idle["foot"] / 1048576
    if phase_memory and sample_vm:
        boundaries = [start, *(step["t"] for step in steps), start + elapsed]
        spans = []
        for lower, upper in zip(boundaries, boundaries[1:]):
            peak = max((foot for stamp, foot, _ in footprint_samples if lower < stamp <= upper), default=None)
            spans.append(round(peak / 1048576, 1) if peak is not None else None)
        sample["spans"] = spans
        if len(expected_outputs) > len(EXPECTED):
            cycles = []
            for index in range(0, len(expected_outputs), len(EXPECTED)):
                lower, upper = steps[index]["t"], steps[index + len(EXPECTED)]["t"]
                block = [(foot, cpu) for stamp, foot, cpu in footprint_samples if lower < stamp <= upper]
                cycles.append(dict(seconds=upper - lower, peak_mib=max(foot for foot, _ in block) / 1048576,
                                   end_mib=block[-1][0] / 1048576, cumulative_cpu=block[-1][1])
                              if block else None)
            sample["cycle_samples"] = cycles
    timing = dict(line.split() for line in accounting.read_text().splitlines())
    child_cpu = float(timing["user"]) + float(timing["sys"])
    return dict(command_cpu=child_cpu, total=elapsed, ready=steps[0]["t"] - start,
                first_result=steps[1]["t"] - start, tools=steps[-1]["t"] - steps[0]["t"],
                exit=elapsed - (steps[-1]["t"] - start), **sample)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--phase-memory", action="store_true", help="record peak sampled MiB for each tool interval")
    ap.add_argument("--kykeon", type=Path, default=ROOT)
    ap.add_argument("--apple-image", help="override the Apple image tag for a single agent")
    ap.add_argument("--image", type=Path, help="override the guest image")
    ap.add_argument("--baseline-image", type=Path, help="pair two Kykeon images on the same launcher and tender")
    ap.add_argument("--baseline-launcher", type=Path, help="pair the current launcher with another checkout's agent.sh")
    ap.add_argument("--hvt", type=Path, help="override the checkout or switch tender")
    ap.add_argument("-n", type=int, default=5)
    ap.add_argument("--seed", type=int, default=42, help="seed for within-pair platform order")
    ap.add_argument("agents", nargs="*", default=AGENTS)
    args = ap.parse_args()
    if args.apple_image and len(args.agents) != 1:
        ap.error("--apple-image requires exactly one agent")
    paired_kykeon = bool(args.baseline_image or args.baseline_launcher)
    if args.apple_image and paired_kykeon:
        ap.error("--apple-image cannot select a paired Kykeon baseline")
    selected = args.kykeon / "build/local-solo5/tenders/hvt/solo5-hvt"
    if not selected.is_file():
        selected = Path.home() / ".opam/kykeon/bin/solo5-hvt"
    args.hvt = (args.hvt or Path(os.environ.get("KYKEON_HVT") or selected)).resolve()
    image = args.image or args.kykeon / "unikernel/dist/agent.hvt"
    environment = dict(env(image), KYKEON_HVT=str(args.hvt))
    with tempfile.TemporaryDirectory() as tmp:
        events = Path(tmp) / "events"
        server = start_server(events)
        try:
            rng = random.Random(args.seed)
            for agent in args.agents:
                for turn in range(args.n + 1):
                    modes = ["old", "new"] if paired_kykeon else ["kykeon", "apple"]
                    rng.shuffle(modes)
                    for mode in modes:
                        run_env = environment
                        if server.poll() is not None:
                            raise RuntimeError("fixture server stopped")
                        if mode == "apple":
                            command = run_argv(agent, FLAGS[agent], 1, image=args.apple_image)
                            pattern = "com.apple.Virtualization.VirtualMachine"
                        else:
                            if mode == "old" and args.baseline_image:
                                run_env = dict(environment, KYKEON_IMAGE=str(args.baseline_image.resolve()))
                            launcher = args.kykeon / "scripts/agent.sh"
                            if mode == "old" and args.baseline_launcher:
                                launcher = args.baseline_launcher.resolve()
                            command = [launcher, agent,
                                       "--run-dir", tmp, "--console", "screen", "--stdin-null",
                                       "--timeout", "100", "--", *FLAGS[agent]]
                            pattern = "^" + re.escape(str(args.hvt)) + " "
                        for attempt in range(3):
                            try:
                                row = measure(command, run_env, pattern, events, phase_memory=args.phase_memory)
                                break
                            except AttributionError as error:
                                print(f"{agent} {mode} round {turn}, attempt {attempt + 1}: {error}", file=sys.stderr)
                                if attempt == 2:
                                    raise
                            except RuntimeError as error:
                                raise RuntimeError(f"{agent} {mode} round {turn}: {error}") from error
                        label = {"variant": mode} if paired_kykeon else {"mode": mode}
                        print(json.dumps(dict(**label, agent=agent, round=turn, **row)), flush=True)
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    main()
