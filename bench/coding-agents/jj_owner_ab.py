"""Compare a normal coding agent with the same agent launched by a resident jj."""
import argparse
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
from unittest.mock import patch

import common
import compare_runtimes


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agent", choices=common.AGENTS)
    parser.add_argument("--cycles", type=int, default=4)
    parser.add_argument("-n", type=int, default=4)
    parser.add_argument("--seed", type=int, default=810351)
    parser.add_argument("--modes", default="kykeon")
    args = parser.parse_args()
    if "kykeon" not in args.modes.split(","):
        parser.error("--modes must include kykeon")
    release = common.ROOT / "unikernel/dist/agent.hvt"
    original = common.ROOT / "scripts/agent.sh"
    measure = compare_runtimes.measure
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp).resolve()
        marker = directory / "control.hvt"
        subprocess.run(["cp", "-c", release, marker], check=True)
        launcher = directory / "agent.sh"
        source = original.read_text()
        root_assignment = 'here=$(cd "$(dirname "$0")/.." && pwd -P)'
        insertion = "esc() {"
        if source.count(root_assignment) != 1 or source.count(insertion) != 1:
            raise RuntimeError("cannot identify the checkout and final guest command in the launcher")
        launcher.write_text(source.replace(root_assignment, "here=" + shlex.quote(str(common.ROOT))).replace(
            insertion, '''if [ "$TEST_JJ_PARENT" = 1 ]; then
  case "$agent" in grok|codex|claude|muse) cmd=/usr/bin/$cmd ;; esac
  cmd="/usr/bin/jj util exec -- $cmd"
fi
''' + insertion))
        launcher.chmod(0o700)

        def measure_owner(command, env, *measure_args, **kwargs):
            if Path(command[0]) != original:
                return measure(command, env, *measure_args, **kwargs)
            candidate = Path(env["KYKEON_IMAGE"]) != marker
            row = measure([launcher, *command[1:]], dict(env, KYKEON_IMAGE=str(release),
                          TEST_JJ_PARENT=str(int(candidate))), *measure_args, **kwargs)
            row["jj_parent"] = candidate
            return row

        options = ["compare_runtimes", "--baseline-image", str(marker), "--modes", args.modes,
                   "--cycles", str(args.cycles), "-n", str(args.n), "--seed", str(args.seed)]
        if args.agent in ("pi", "opencode"):
            for setting in ("useConcurrentGC=false", "useConcurrentJIT=false", "thresholdForOptimizeAfterWarmUp=8000"):
                options.extend(["--env", "BUN_JSC_" + setting])
        with patch.object(compare_runtimes, "measure", measure_owner), patch.object(sys, "argv", [*options, args.agent]):
            compare_runtimes.main()


if __name__ == "__main__":
    main()
