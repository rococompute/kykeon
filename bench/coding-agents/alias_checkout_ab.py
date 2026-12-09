"""Measure per-launch costs when reaching a checkout through a directory symlink."""
import argparse
import contextlib
import io
import json
from pathlib import Path
import random
import shutil
import subprocess
import sys
import tempfile

import common
import compare_runtimes
from storage_usage import file_usage


def measure_workspace(command, *args, **kwargs):
    result = measure_turn(command, *args, **kwargs)
    directory = Path(command[command.index("--run-dir") + 1])
    result["workspace"] = file_usage(directory / f"{command[1]}-run.tar")
    return result


measure_turn = compare_runtimes.measure


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("control", type=Path, help="previous agent.sh")
    parser.add_argument("--rounds", type=int, default=5)
    parser.add_argument("--seed", type=int, default=1127)
    args = parser.parse_args()
    original = common.ROOT
    compare_runtimes.measure = measure_workspace
    rng = random.Random(args.seed)
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp).resolve()
        common.HOME_ = directory / "fixture"
        for variant in ("before", "after"):
            root = directory / variant
            root.mkdir()
            subprocess.run(["cp", "-cRp", original / "scripts", root / "scripts"], check=True)
            if variant == "before":
                shutil.copy2(args.control, root / "scripts/agent.sh")
            (root / "payloads").symlink_to(original / "payloads")
            (root / "broker").symlink_to(original / "broker")
            (root / "unikernel").symlink_to(original / "unikernel")
            (root / "build").mkdir()
            (root / "build/local-solo5").symlink_to(original / "build/local-solo5")
            (directory / (variant + "-alias")).symlink_to(root)
        for turn in range(args.rounds + 1):
            agents = ["codex", "claude"]
            rng.shuffle(agents)
            for agent in agents:
                variants = ["before", "after"]
                rng.shuffle(variants)
                for variant in variants:
                    root = directory / (variant + "-alias")
                    compare_runtimes.ROOT = root
                    sys.argv = ["compare_runtimes", "--modes", "kykeon", "-n", "0", "--cycles", "1", agent]
                    with contextlib.redirect_stdout(io.StringIO()) as output:
                        compare_runtimes.main()
                    row = json.loads(output.getvalue())
                    prefix = root / "build" / (agent + "-archive") / "prefix.tar"
                    row.update(variant=variant, round=turn, cached_prefix=file_usage(prefix))
                    print(json.dumps(row), flush=True)


if __name__ == "__main__":
    main()
