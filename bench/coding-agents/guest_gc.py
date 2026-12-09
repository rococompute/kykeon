"""Compare Mirage OCaml collector settings on complete, checked agent sessions."""
import argparse
import json
import random
import re
import shlex
import tempfile
from pathlib import Path

from common import AGENTS, BENCH, FLAGS, ROOT, env, start_server
from compare_launch import EXPECTED, measure


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agents", nargs="+", choices=AGENTS)
    parser.add_argument("--rounds", type=int, default=4, help="measured rounds after warm-up")
    parser.add_argument("--cycles", type=int, default=4, help="12 shell commands per cycle")
    parser.add_argument("--seed", type=int, default=929311)
    parser.add_argument("--parameter", choices=["minor-heap-size", "space-overhead"],
                        default="minor-heap-size")
    parser.add_argument("--values", nargs="+", type=int, help="candidate settings to compare with the release default")
    args = parser.parse_args()
    values = args.values or ([65536, 1048576] if args.parameter == "minor-heap-size" else [40, 240])
    if min(args.rounds, args.cycles, *values) <= 0:
        parser.error("rounds, cycles and settings must be positive")
    if len(set(values)) != len(values):
        parser.error("duplicate candidate settings")

    tender = (ROOT / "build/local-solo5/tenders/hvt/solo5-hvt").resolve()
    image = ROOT / "unikernel/dist/agent.hvt"
    pattern = "^" + re.escape(str(tender)) + " "
    randomizer = random.Random(args.seed)
    commands = json.loads((BENCH / "steps.json").read_text())
    with tempfile.TemporaryDirectory(dir=ROOT / "build") as temp:
        directory = Path(temp)
        steps = []
        expected = []
        for cycle in range(args.cycles):
            name = "bench" if cycle == 0 else f"bench{cycle + 1}"
            steps.extend(cmd.replace("bench", name) for cmd in commands)
            expected.extend(value.replace("bench", name) for value in EXPECTED)
        step_file = directory / "steps.json"
        step_file.write_text(json.dumps(steps))
        events = directory / "events"
        server = start_server(events, steps=step_file)
        try:
            for turn in range(args.rounds + 1):
                agents = args.agents.copy()
                randomizer.shuffle(agents)
                for agent in agents:
                    settings = [None, *values]
                    randomizer.shuffle(settings)
                    for setting in settings:
                        wrapper = directory / "tender"
                        flag = f" --{args.parameter}={setting}" if setting else ""
                        wrapper.write_text(f'#!/bin/sh\nexec {shlex.quote(str(tender))} "$@"{flag}\n')
                        wrapper.chmod(0o700)
                        command = [ROOT / "scripts/agent.sh", agent, "--run-dir", directory,
                                   "--stdin-null", "--console", "screen", "--timeout", "100",
                                   "--", *FLAGS[agent]]
                        row = measure(command, dict(env(image), KYKEON_HVT=str(wrapper)),
                                      pattern, events, phase_memory=True, expected_outputs=expected)
                        print(json.dumps(dict(agent=agent, mode=str(setting or "control"),
                                              parameter=args.parameter, round=turn,
                                              cycles=args.cycles, **row)), flush=True)
        finally:
            server.terminate()
            server.wait()


if __name__ == "__main__":
    main()
