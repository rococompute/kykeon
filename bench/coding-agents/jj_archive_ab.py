"""Compare full and stripped jj in fresh Kykeon archives on the same APFS volume."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from unittest.mock import patch

import common
import compare_runtimes as runtimes


def prepare_tree(tree, inputs, jj_dir, executable):
    tree.mkdir()
    subprocess.run(["cp", "-cRp", common.ROOT / "scripts", tree / "scripts"], check=True)
    for name in ("broker", "unikernel"):
        (tree / name).symlink_to(common.ROOT / name)
    (tree / "build").mkdir()
    (tree / "build/local-solo5").symlink_to(common.ROOT / "build/local-solo5")
    deployed = tree / "payloads/dl"
    for name in inputs:
        target = deployed / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.symlink_to(common.ROOT / "payloads/dl" / name)
    installed = deployed / "jj" / jj_dir.name
    installed.mkdir(parents=True)
    shutil.copy2(jj_dir / "KYKEON-PAYLOAD.json", installed)
    subprocess.run(["cp", "-cp", executable, installed / "jj"], check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("agent", choices=common.AGENTS)
    parser.add_argument("--strip-tool", default="llvm-strip")
    parser.add_argument("-n", type=int, default=3)
    parser.add_argument("--seed", type=int, default=68152)
    args = parser.parse_args()
    inventory = common.BENCH / "shell-byte-code-inputs.jsonl"
    groups = {row["group"]: row["inputs"] for row in map(json.loads, inventory.read_text().splitlines())}
    inputs = list(groups[args.agent])
    if args.agent in ("pi", "opencode"):
        inputs.extend(groups["pi_opencode_runtime"])
    jj_dir = common.ROOT / "payloads/dl" / groups["jj"][0]
    image = common.ROOT / "unikernel/dist/agent.hvt"
    measure = runtimes.measure
    with tempfile.TemporaryDirectory() as temp:
        base = Path(temp).resolve()
        marker = base / "marker.hvt"
        subprocess.run(["cp", "-c", image, marker], check=True)
        compact = base / "jj"
        subprocess.run([args.strip_tool, "--strip-all", "-o", compact, jj_dir / "jj"], check=True)
        prepare_tree(base / "full", inputs, jj_dir, jj_dir / "jj")
        prepare_tree(base / "stripped", inputs, jj_dir, compact)

        def measure_jj(command, env, *measure_args, **kwargs):
            variant = "full" if env["KYKEON_IMAGE"] == str(marker) else "stripped"
            tree = base / variant
            row = measure([tree / "scripts/agent.sh", *command[1:]], dict(env, KYKEON_IMAGE=str(image)),
                          *measure_args, **kwargs)
            archive = (tree / "build" / (args.agent + "-archive") / "prefix.tar").stat()
            row.update(jj_variant=variant, prefix_logical=archive.st_size, prefix_allocated=archive.st_blocks * 512)
            return row

        options = ["compare_runtimes", "--modes", "kykeon", "--cycles", "4", "-n", str(args.n),
                   "--seed", str(args.seed), "--baseline-image", str(marker), args.agent]
        with patch.object(runtimes, "measure", measure_jj), patch.object(sys, "argv", options):
            runtimes.main()


if __name__ == "__main__":
    main()
