"""Matched Kykeon, Apple Container, QEMU/HVF Linux and warm Docker Engine agent turns."""
import argparse
import json
import random
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from common import AGENTS, FLAGS, ROOT, env, start_server
from compare_launch import EXPECTED, AttributionError, measure
from cont import agent_argv, envs, run_argv
from microvm import QEMU, argv as microvm_argv, variant_initramfs

INSTANCE = Path.home() / ".lima/kykeon-docker-bench"
DOCKER = ["docker", "--host", f"unix://{INSTANCE}/sock/docker.sock"]
WORK = 'jj git init --colocate && jj commit -m "kykeon: the workspace when this run began" && exec "$@"'
# POSIX sh, with counters read after the real workload and before cgroup removal.
ACCOUNT = '''work=$1; shift; sh -ec "$work" sh "$@"; status=$?
read ignored cpu < /sys/fs/cgroup/cpu.stat
read mem < /sys/fs/cgroup/memory.peak
printf '\\nCGROUP_USAGE %s %s\\nBENCH_AGENT_STATUS=%s\\n' "$cpu" "$mem" "$status"
exit "$status"'''


def docker_argv(agent, overrides=()):
    return [*DOCKER, "run", "--rm", "--pull=never", "--network", "kykeon-bench",
            "--cpus=1", "--memory=4g", "--user=1000", "-w", "/home/agent/work",
            *envs(agent, overrides), f"kykeon-bench/{agent}:2", "sh", "-c", ACCOUNT, "sh", WORK, *agent_argv(agent, FLAGS[agent])]


def docker_vm_pid():
    pids = subprocess.check_output(["lsof", "-t", str(INSTANCE / "disk")], text=True).split()
    for pid in set(pids):
        comm = subprocess.check_output(["ps", "-p", pid, "-o", "comm="], text=True).strip()
        if comm.endswith("/com.apple.Virtualization.VirtualMachine"):
            return int(pid)
    raise RuntimeError("could not identify dedicated Docker VM")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("-n", type=int, default=5)
    ap.add_argument("--seed", type=int, default=137)
    ap.add_argument("--modes", default="kykeon,docker,microvm")
    baseline = ap.add_mutually_exclusive_group()
    baseline.add_argument("--baseline-image", type=Path, metavar="PATH",
                          help="also run the previous Kykeon guest image with the installed tender")
    baseline.add_argument("--baseline-tender", type=Path, metavar="PATH",
                    help="also run Kykeon using this comparison tender in each shuffled round")
    ap.add_argument("--compare-shared-prefix", action="store_true",
                    help="run both private and shared archive reads for Kykeon in each runtime round")
    ap.add_argument("--compare-sampler", action="store_true", help="run each runtime with and without host VM sampling")
    ap.add_argument("--compare-env", action="append", default=[], metavar="NAME=VALUE",
                    help="pair the normal profile with these guest environment overrides (repeatable)")
    ap.add_argument("--control-env", "--env", action="append", default=[], metavar="NAME=VALUE",
                    help="guest setting on every runtime, or on the control when pairing with --compare-env")
    ap.add_argument("--cycles", type=int, default=1, help="12-command cycles in one agent session")
    ap.add_argument("agents", nargs="*", default=AGENTS)
    args = ap.parse_args()
    profiles = (tuple(args.control_env), tuple(args.compare_env)) if args.compare_env else (tuple(args.control_env),)
    for profile in profiles:
        names = set()
        for entry in profile:
            if not re.fullmatch(r"[A-Za-z_][A-Za-z_0-9]*=[A-Za-z_0-9./:+,=-]*", entry):
                ap.error("guest environment overrides require NAME=VALUE with a shell-safe single-word value")
            name = entry.partition("=")[0]
            if name in names:
                ap.error(f"duplicate guest environment setting: {name}")
            names.add(name)
    if len(profiles) == 2 and set(profiles[0]) == set(profiles[1]):
        ap.error("control and comparison settings must differ")
    modes = args.modes.split(",")
    tenders = {"kykeon": (ROOT / "build/local-solo5/tenders/hvt/solo5-hvt").resolve()}
    previous = args.baseline_image or args.baseline_tender
    if previous:
        if "kykeon" not in modes or not previous.is_file():
            ap.error("a Kykeon baseline requires kykeon mode and an existing file")
        tenders["kykeon-baseline"] = args.baseline_tender.resolve() if args.baseline_tender else tenders["kykeon"]
        modes.append("kykeon-baseline")
    if args.compare_shared_prefix and "kykeon" not in modes:
        ap.error("--compare-shared-prefix needs Kykeon in --modes")
    docker_pid = docker_vm_pid() if "docker" in modes else None
    environment = env(ROOT / "unikernel/dist/agent.hvt")
    rng = random.Random(args.seed)
    with tempfile.TemporaryDirectory() as temp:
        events = Path(temp) / "events"
        if args.cycles < 1:
            ap.error("--cycles must be positive")
        steps_path = Path(temp) / "steps.json"
        commands = json.loads(Path(__file__).with_name("steps.json").read_text())
        steps = []
        expected = []
        for index in range(args.cycles):
            directory = "bench" if index == 0 else f"bench{index + 1}"
            steps.extend(cmd.replace("bench", directory) for cmd in commands)
            expected.extend(value.replace("bench", directory) for value in EXPECTED)
        steps_path.write_text(json.dumps(steps))
        server = start_server(events, steps=steps_path)
        try:
            for a in args.agents:
                initrds = {}
                if "microvm" in modes:
                    for profile in profiles:
                        if profile:
                            initrds[profile] = variant_initramfs(Path(temp), a, profile)
                for turn in range(args.n + 1):
                    sampling = (True, False) if args.compare_sampler else (True,)
                    order = []
                    for mode in modes:
                        reads = (False, True) if args.compare_shared_prefix and mode in tenders else (None,)
                        order.extend((mode, enabled, profile, shared)
                                     for enabled in sampling for profile in profiles for shared in reads)
                    rng.shuffle(order)
                    for mode, sample_vm, profile, shared in order:
                        run_env = environment
                        if shared is not None:
                            run_env = dict(environment, KYKEON_SHARED_PREFIX="1" if shared else "0")
                        pid, marker = None, None
                        if mode in tenders:
                            tender = tenders[mode]
                            run_env = dict(run_env, KYKEON_HVT=str(tender))
                            if mode == "kykeon-baseline" and args.baseline_image:
                                run_env["KYKEON_IMAGE"] = str(args.baseline_image.resolve())
                            options = [arg for assignment in profile for arg in ("--env", assignment)]
                            command = [ROOT/"scripts/agent.sh", a, "--run-dir", temp, "--console", "screen",
                                       "--stdin-null", "--timeout", "100", *options, "--", *FLAGS[a]]
                            pattern = "^" + re.escape(str(tender)) + " "
                        elif mode == "apple":
                            command = run_argv(a, FLAGS[a], 1, overrides=profile)
                            pattern = "com.apple.Virtualization.VirtualMachine"
                        elif mode == "microvm":
                            command, pattern = microvm_argv(a, initrds.get(profile)), "^" + re.escape(str(QEMU)) + " "
                            marker = b"BENCH_AGENT_STATUS=0"
                        elif mode == "docker":
                            command, pattern, pid = docker_argv(a, profile), None, docker_pid
                            marker = b"BENCH_AGENT_STATUS=0"
                        else:
                            raise ValueError(mode)
                        for attempt in range(3):
                            try:
                                row = measure(command, run_env, pattern, events, args.cycles > 1,
                                              resident_pid=pid, status_marker=marker, expected_outputs=expected,
                                              sample_vm=sample_vm)
                                break
                            except AttributionError:
                                if attempt == 2:
                                    raise
                                print(f"Retrying attribution for {a} {mode} round {turn}", file=sys.stderr)
                            except RuntimeError as error:
                                raise RuntimeError(f"{a} {mode} round {turn}: {error}") from error
                        if args.compare_env or args.control_env:
                            row["guest_overrides"] = profile
                        if shared is not None:
                            row["shared_prefix"] = shared
                        if args.compare_sampler:
                            row["sample_vm"] = sample_vm
                        print(json.dumps(dict(agent=a, mode=mode, round=turn, cycles=args.cycles, **row)), flush=True)
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    main()
