#!/usr/bin/env python3
"""Stage a standalone Node probe for a model-free Kykeon smoke."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import tempfile

from linux_payload import elf_info, runtime_libraries


HERE = Path(__file__).resolve().parents[1]
GUEST_NODE = "/opt/kykeon/typescript"


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def prepare(toolchain, sysroot, run):
    manifest = HERE / "scripts/typescript-toolchain.json"
    if digest(manifest) != digest(toolchain / manifest.name):
        raise ValueError("verified toolchain manifest differs from the checkout")
    spec = json.loads(manifest.read_text())["node"]
    source = toolchain / "node" / spec["archiveRoot"] / spec["entrypoint"]
    if digest(source) != spec["entrypointSha256"]:
        raise ValueError("Node executable checksum differs from the pinned artifact")
    info = elf_info(source)
    if info is None or info[:2] != (spec["interpreter"], spec["needed"]):
        raise ValueError("Node executable differs from the pinned ELF layout")
    guest_dir = f"{GUEST_NODE}/node-{spec['version']}/bin"
    guest_path = f"{guest_dir}/node"
    with tempfile.TemporaryDirectory(dir=run) as temporary:
        root = Path(temporary)
        node = root / guest_path.lstrip("/")
        node.parent.mkdir(parents=True)
        shutil.copy2(source, node)
        libraries = runtime_libraries(node.parent, sysroot, guest_dir)
        files = {guest_path: digest(node)}
        for path, source in sorted(libraries.items()):
            destination = root / path.lstrip("/")
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
            files[path] = digest(destination)
        (run / "elf-closure.json").write_text(json.dumps(files, indent=2) + "\n")
        probe = HERE / "test/typescript/node-probe.mjs"
        subprocess.run(
            [HERE / "scripts/mkrootfs.sh", run / "rootfs.tar", f"{root}=/",
             f"{probe}=/home/agent/node-probe.mjs"],
            check=True, env={**os.environ, "TMPDIR": str(run)},
        )
    return guest_path, spec["version"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("toolchain", type=Path)
    parser.add_argument("sysroot", type=Path, help="Linux ARM64 library sysroot")
    parser.add_argument("output_parent", type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--stage-only", action="store_true")
    mode.add_argument("--version-only", action="store_true")
    args = parser.parse_args()
    run = Path(tempfile.mkdtemp(prefix="typescript-guest.", dir=args.output_parent.resolve()))
    print(f"Guest experiment: {run}", flush=True)
    node, version = prepare(args.toolchain.resolve(), args.sysroot.resolve(), run)
    if args.stage_only:
        return 0

    arguments = "--version" if args.version_only else "/home/agent/node-probe.mjs"
    expected = f"v{version}" if args.version_only else "Node runtime probe passed"
    command = [
        str(HERE / "scripts/run.sh"), str(run / "rootfs.tar"),
        "--stdin-null", "--console=raw", "--timeout=20", "--cwd=/home/agent",
        f"--cmd={node}\\ {arguments}",
    ]
    image = Path(os.environ.get("KYKEON_IMAGE", HERE / "unikernel/dist/agent.hvt"))
    image_id = digest(image)
    (run / "command.txt").write_text(f"image sha256 {image_id}\n{shlex.join(command)}\n")
    with (run / "console.log").open("wb") as log:
        try:
            status = subprocess.run(
                ["timeout", "--kill-after=5", "30", *command],
                stdout=log, stderr=subprocess.STDOUT,
            ).returncode
        except OSError as error:
            log.write(f"{error}\n".encode())
            raise
    (run / "exit-status.txt").write_text(f"{status}\n")
    if status != 0 or not any(
        line.strip() == expected.encode()
        for line in (run / "console.log").read_bytes().splitlines()
    ):
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
