"""Compare two packers on identical cached payloads, host setup or complete guest turns."""
import argparse
import json
import os
import random
import re
import shlex
import subprocess
import tempfile
import time
from pathlib import Path

from common import BENCH, FLAGS, ROOT, env, start_server
from compare_launch import EXPECTED, measure


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"unexpected script layout while replacing {old!r}")
    return text.replace(old, new)


def make_launcher(folder, scripts, host_only):
    folder.mkdir()
    current = ROOT / "scripts"
    for name in ("pack-agent-root.py", "pi-payload.py", "opencode-payload.py", "prime-payload.py"):
        text = (scripts / name).read_text()
        # Resolve the same installed tools, ELF index and APFS prefix for both packers.
        if name == "pack-agent-root.py":
            text = replace_once(text, "SCRIPTS = Path(__file__).resolve().parent",
                                f"SCRIPTS = Path({str(current)!r})\nsys.path.insert(1, str(SCRIPTS))")
        else:
            text = replace_once(text, "HERE = Path(__file__).resolve().parents[1]",
                                f"HERE = Path({str(ROOT)!r})")
        path = folder / name
        path.write_text(text)
        path.chmod(0o700)

    text = (current / "agent.sh").read_text()
    text = replace_once(text, 'here=$(cd "$(dirname "$0")/.." && pwd -P)', f"here={shlex.quote(str(ROOT))}")
    text = text.replace("$here/scripts/pack-agent-root.py", str(folder / "pack-agent-root.py"))
    if host_only:
        text = replace_once(text, 'exec "$@"\n', "exit 0\n")
    launcher = folder / "launch"
    launcher.write_text(text)
    launcher.chmod(0o700)
    return launcher


def measure_host(command, environment):
    start = time.perf_counter()
    with subprocess.Popen(command, env=environment, stdout=subprocess.DEVNULL) as process:
        _, status, usage = os.wait4(process.pid, 0)
        process.returncode = os.waitstatus_to_exitcode(status)
        if process.returncode:
            raise subprocess.CalledProcessError(process.returncode, command)
    return dict(total=time.perf_counter() - start, cpu=usage.ru_utime + usage.ru_stime,
                maxrss=usage.ru_maxrss)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous_scripts", type=Path, help="directory with the four previous packer scripts")
    parser.add_argument("--host-only", action="store_true")
    parser.add_argument("--pairs", type=int, default=6)
    parser.add_argument("--seed", type=int, default=38614)
    args = parser.parse_args()
    if args.pairs <= 0 or args.pairs % 2:
        parser.error("use a positive even pair count for equal first-position coverage")
    tender = (ROOT / "build/local-solo5/tenders/hvt/solo5-hvt").resolve()
    pattern = "^" + re.escape(str(tender)) + " "
    environment = dict(env(ROOT / "unikernel/dist/agent.hvt"), KYKEON_HVT=str(tender))
    rng = random.Random(args.seed)
    with tempfile.TemporaryDirectory(dir=ROOT / "build") as tmp:
        directory = Path(tmp)
        launchers = {mode: make_launcher(directory / mode, scripts, args.host_only)
                     for mode, scripts in [("control", args.previous_scripts), ("direct", ROOT / "scripts")]}
        commands = json.loads((BENCH / "steps.json").read_text())
        steps = []
        expected = []
        for folder in ("bench", "bench2", "bench3", "bench4"):
            steps.extend(cmd.replace("bench", folder) for cmd in commands)
            expected.extend(value.replace("bench", folder) for value in EXPECTED)
        step_file = directory / "steps.json"
        step_file.write_text(json.dumps(steps))
        events = directory / "events"
        server = start_server(events, steps=step_file)
        try:
            agents = ["pi", "prime", "opencode"]
            reverse_order = {}
            for agent in agents:
                order = [False, True] * (args.pairs // 2)
                rng.shuffle(order)
                reverse_order[agent] = [rng.randrange(2), *order]
            for turn in range(args.pairs + 1):
                rng.shuffle(agents)
                for agent in agents:
                    modes = ["control", "direct"]
                    if reverse_order[agent][turn]:
                        modes.reverse()
                    for mode in modes:
                        command = [launchers[mode], agent, "--run-dir", directory, "--console", "screen",
                                   "--stdin-null", "--timeout", "100", "--", *FLAGS[agent]]
                        if args.host_only:
                            row = measure_host(command, environment)
                        else:
                            row = measure(command, environment, pattern, events, phase_memory=True,
                                          expected_outputs=expected)
                        print(json.dumps(dict(agent=agent, mode=mode, round=turn, **row)), flush=True)
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    main()
