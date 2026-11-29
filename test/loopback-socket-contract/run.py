#!/usr/bin/env python3
"""Compare the native socket contract with the same probe inside Kykeon."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import shlex
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
from linux_payload import runtime_libraries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sysroot", type=Path)
    parser.add_argument("output_parent", type=Path)
    parser.add_argument("--guest-probe", type=Path,
                        help="precompiled Linux ARM64 probe when the host is not Linux ARM64")
    args = parser.parse_args()
    native_linux = platform.system() == "Linux" and platform.machine() in ("aarch64", "arm64")
    if not native_linux and args.guest_probe is None:
        parser.error("this host requires --guest-probe with a compiled Linux ARM64 probe")
    run = Path(tempfile.mkdtemp(prefix="loopback-contract.", dir=args.output_parent.resolve()))
    print(f"Socket contract results: {run}", flush=True)
    probe = run / "probe"
    nonpie = ["-no-pie"] if platform.system() == "Linux" else []
    subprocess.run(["cc", "-O2", "-Wall", "-Wextra", "-Werror", *nonpie,
                    HERE / "probe.c", "-o", probe], check=True)
    with (run / "host.log").open("wb") as log:
        subprocess.run(["timeout", "10", probe], stdout=log, stderr=subprocess.STDOUT, check=True)
    with tempfile.TemporaryDirectory(dir=run) as temporary:
        stage = Path(temporary)
        guest = stage / "home/agent/probe"
        guest.parent.mkdir(parents=True)
        payload = args.guest_probe.resolve() if args.guest_probe else probe
        shutil.copy2(payload, guest)
        closure = runtime_libraries(guest.parent, args.sysroot.resolve(), "/home/agent")
        hashes = {"/home/agent/probe": hashlib.sha256(payload.read_bytes()).hexdigest()}
        for path, source in closure.items():
            destination = stage / path.lstrip("/")
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, destination)
            hashes[path] = hashlib.sha256(destination.read_bytes()).hexdigest()
        (run / "elf-closure.json").write_text(json.dumps(hashes, indent=2) + "\n")
        subprocess.run([ROOT / "scripts/mkrootfs.sh", run / "rootfs.tar",
                        "--from-stage", stage], check=True)
    command = [str(ROOT / "scripts/run.sh"), str(run / "rootfs.tar"),
               "--stdin-null", "--console=raw", "--timeout=10", "--cwd=/home/agent",
               "--allow=127.0.0.1/32", "--cmd=/home/agent/probe",
               "--ipv4=192.0.2.1/32", "--ipv4-only=true"]
    image = Path(os.environ.get("KYKEON_IMAGE", ROOT / "unikernel/dist/agent.hvt"))
    (run / "command.txt").write_text(
        f"image sha256 {hashlib.sha256(image.read_bytes()).hexdigest()}\n{shlex.join(command)}\n")
    with (run / "guest.log").open("wb") as log:
        status = subprocess.run(["timeout", "--kill-after=3", "15", *command],
                                stdout=log, stderr=subprocess.STDOUT).returncode
    (run / "exit-status.txt").write_text(f"{status}\n")
    console = (run / "guest.log").read_bytes().split(b"----- screen (final) -----", 1)[0]
    passed = any(line.strip() == b"Loopback socket contract passed" for line in console.splitlines())
    return 0 if status == 0 and passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
