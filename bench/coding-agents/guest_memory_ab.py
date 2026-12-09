"""Run matched two-size guest RAM comparisons on the Kykeon and QEMU launch paths."""
import argparse
import contextlib
import io
import json
from pathlib import Path
import random
import shlex
import sys
import tempfile

import common
import compare_runtimes


def sized_launcher(directory, memory):
    source = common.ROOT / "scripts/agent.sh"
    text = source.read_text()
    location = 'here=$(cd "$(dirname "$0")/.." && pwd -P)'
    size = "--mem=4096"
    if text.count(location) != 1 or text.count(size) != 1:
        raise ValueError("expected the standard launcher directory and tender RAM arguments")
    output = directory / f"agent-{memory}.sh"
    output.write_text(text.replace(location, "here=" + shlex.quote(str(common.ROOT)))
                      .replace(size, f"--mem={memory}"))
    output.chmod(0o700)
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agents", nargs="+", choices=common.AGENTS)
    parser.add_argument("--memory", type=int, default=3584)
    parser.add_argument("--cycles", type=int, default=4)
    parser.add_argument("--rounds", type=int, default=4)
    parser.add_argument("--seed", type=int, default=46851)
    args = parser.parse_args()
    rng = random.Random(args.seed)
    regular_measure = compare_runtimes.measure
    with tempfile.TemporaryDirectory() as temp:
        launchers = {m: sized_launcher(Path(temp), m) for m in (4096, args.memory)}

        def measure(command, *rest, **kwargs):
            command = list(command)
            if command[0] == common.ROOT / "scripts/agent.sh":
                command[0] = launchers[memory]
            else:
                position = command.index("-m") + 1
                if command[position] != "4096":
                    raise ValueError("unexpected QEMU memory argument")
                command[position] = str(memory)
            try:
                return regular_measure(command, *rest, **kwargs)
            except RuntimeError as error:
                raise RuntimeError(f"{memory} MiB {command[0]}: {error}") from error

        compare_runtimes.measure = measure
        try:
            for turn in range(args.rounds + 1):
                agents = args.agents.copy()
                rng.shuffle(agents)
                for agent in agents:
                    sizes = list(launchers)
                    rng.shuffle(sizes)
                    for memory in sizes:
                        flags = []
                        if agent in ("opencode", "pi"):
                            flags += ["--env", "BUN_JSC_useConcurrentGC=false", "--env", "BUN_JSC_useConcurrentJIT=false"]
                        if agent == "pi":
                            flags += ["--env", "BUN_JSC_thresholdForOptimizeAfterWarmUp=8000"]
                        if agent == "opencode":
                            flags += ["--env", "BUN_JSC_thresholdForOptimizeAfterWarmUp=1000"]
                        sys.argv = ["compare_runtimes", "--modes", "kykeon,microvm", "--seed", str(rng.randrange(2**30)),
                                    "-n", "0", "--cycles", str(args.cycles), *flags, agent]
                        with contextlib.redirect_stdout(io.StringIO()) as buf:
                            compare_runtimes.main()
                        for line in buf.getvalue().splitlines():
                            row = json.loads(line)
                            row.update(round=turn, memory_mib=memory)
                            print(json.dumps(row), flush=True)
        finally:
            compare_runtimes.measure = regular_measure


if __name__ == "__main__":
    main()
