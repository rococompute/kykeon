#!/usr/bin/env python3
"""Stage a Node or Next.js smoke for a model-free Kykeon guest."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile

from linux_payload import elf_info, runtime_libraries


HERE = Path(__file__).resolve().parents[1]
GUEST_NODE = "/opt/kykeon/typescript"
GUEST_NEXT = "/home/agent/next-app"


def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def install_next_fixture(root, node, npm_cli, cache, run):
    app = root / GUEST_NEXT.lstrip("/")
    fixture = HERE / "test/typescript/next"
    shutil.copytree(
        fixture, app,
        ignore=shutil.ignore_patterns("node_modules", ".next", "next-env.d.ts", "*.tsbuildinfo"),
    )
    with (run / "next-offline-install.log").open("wb") as log:
        subprocess.run(
            [node, npm_cli, "ci", "--offline", "--ignore-scripts", "--no-audit",
             "--fund=false", "--cache", cache],
            cwd=app, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=90,
            env={**os.environ, "npm_config_update_notifier": "false"},
        )
    return app


def prepare(toolchain, sysroot, run, next_cache=None):
    manifest = HERE / "scripts/typescript-toolchain.json"
    if digest(manifest) != digest(toolchain / manifest.name):
        raise ValueError("verified toolchain manifest differs from the checkout")
    spec = json.loads(manifest.read_text())["node"]
    distribution = toolchain / "node" / spec["archiveRoot"]
    source = distribution / spec["entrypoint"]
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
        if next_cache is not None:
            app = install_next_fixture(
                root, source, distribution / spec["npmEntrypoint"], next_cache, run,
            )
            libraries.update(runtime_libraries(app, sysroot, GUEST_NEXT))
        files = {guest_path: digest(node)}
        for path, source in sorted(libraries.items()):
            destination = root / path.lstrip("/")
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
            files[path] = digest(destination)
        (run / "elf-closure.json").write_text(json.dumps(files, indent=2) + "\n")
        for directory in ("home/agent", "tmp", "usr/bin"):
            (root / directory).mkdir(parents=True, exist_ok=True)
        for probe in ("node-probe.mjs", "node-loopback-probe.mjs"):
            shutil.copyfile(HERE / "test/typescript" / probe, root / "home/agent" / probe)
        subprocess.run(
            [HERE / "scripts/mkrootfs.sh", run / "rootfs.tar", "--from-stage", root], check=True,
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
    mode.add_argument("--loopback-only", action="store_true", help="check guest TCP isolation")
    mode.add_argument("--next-worker-probe", action="store_true", help="check nested Next.js workers")
    mode.add_argument("--next-typecheck", action="store_true", help="type-check the Next.js fixture")
    parser.add_argument("--next-cache", type=Path, help="prepared npm cache for the Next.js fixture")
    args = parser.parse_args()
    if (args.next_typecheck or args.next_worker_probe) and args.next_cache is None:
        parser.error("Next.js checks require --next-cache")
    if (args.version_only or args.loopback_only) and args.next_cache is not None:
        parser.error("standalone Node probes cannot be combined with --next-cache")
    run = Path(tempfile.mkdtemp(prefix="typescript-guest.", dir=args.output_parent.resolve()))
    print(f"Guest experiment: {run}", flush=True)
    cache = args.next_cache.resolve() if args.next_cache is not None else None
    node, version = prepare(args.toolchain.resolve(), args.sysroot.resolve(), run, cache)
    if args.stage_only:
        return 0

    arguments = "--version" if args.version_only else "/home/agent/node-probe.mjs"
    expected = f"v{version}" if args.version_only else "Node runtime probe passed"
    if args.loopback_only:
        arguments = "/home/agent/node-loopback-probe.mjs"
        expected = "Guest TCP loopback and isolation probe passed"
    guest_timeout = 20
    cwd = "/home/agent"
    guest_command = f"{node}\\ {arguments}"
    if cache is not None:
        guest_timeout = 120
        cwd = GUEST_NEXT
        guest_command = f"/bin/sh\\ {GUEST_NEXT}/run-in-guest.sh\\ {node}"
        expected = "Kykeon Next.js guest smoke passed"
        if args.next_typecheck:
            guest_timeout = 30
            guest_command += r"\ typecheck"
            expected = "Kykeon Next.js guest typecheck passed"
        if args.next_worker_probe:
            guest_timeout = 20
            guest_command = f"{node}\\ {GUEST_NEXT}/worker-ipc.mjs"
            expected = "Next.js IPC worker passed (threads=true)"
    command = [
        str(HERE / "scripts/run.sh"), str(run / "rootfs.tar"),
        "--stdin-null", "--console=raw", f"--timeout={guest_timeout}", f"--cwd={cwd}",
        "--allow=127.0.0.1/32", f"--cmd={guest_command}",
    ]
    if sys.platform == "linux":
        # The offline tender has no DHCP server. Use a documentation address
        # with no gateway so Mirage can start without waiting for a lease.
        command.extend(["--ipv4=192.0.2.1/32", "--ipv4-only=true"])
    image = Path(os.environ.get("KYKEON_IMAGE", HERE / "unikernel/dist/agent.hvt"))
    image_id = digest(image)
    (run / "command.txt").write_text(f"image sha256 {image_id}\n{shlex.join(command)}\n")
    with (run / "console.log").open("wb") as log:
        try:
            status = subprocess.run(
                ["timeout", "--kill-after=5", str(guest_timeout + 10), *command],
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
