"""Cross-build the static Linux thread client for a Kykeon guest."""

import argparse

import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


def arm64_overlay(directory):
    goroot = subprocess.check_output(["go", "env", "GOROOT"], text=True).strip()
    source = Path(goroot) / "src/runtime/malloc.go"
    # Stock linux/arm64 reserves allocator tables for a 48-bit heap. The
    # guest maps addresses below Guest_layout.high_top (1 << 40). Its
    # low mmap window also backs anonymous reservations, so those unused
    # table entries can crowd out the very first heap arena beside Codex.
    text, count = re.subn(
        r"(?m)^(\s*heapAddrBits\s*=)[^\n]+$", r"\g<1> 40", source.read_text()
    )
    if count != 1:
        raise RuntimeError("unsupported Go runtime: expected one heapAddrBits declaration")
    patched = directory / "malloc.go"
    patched.write_text(text)
    overlay = directory / "overlay.json"
    overlay.write_text(json.dumps({"Replace": {str(source): str(patched)}}))
    return overlay


def build(output, arch="aarch64"):
    if os.environ.get("KYKEON_RUNTIME_BIN"):
        shutil.copy2(Path(__file__).resolve().parents[2] / "libexec" / arch / "thread", output)
        return
    goarch = {"aarch64": "arm64", "x86_64": "amd64"}[arch]
    with tempfile.TemporaryDirectory() as directory:
        options = ["-overlay", str(arm64_overlay(Path(directory)))] if arch == "aarch64" else []
        subprocess.run(
            ["go", "build", *options, "-trimpath", "-ldflags=-s -w -T 0x4001000",
             "-o", output, str(Path(__file__).with_name("client.go"))],
            env=dict(os.environ, GOOS="linux", GOARCH=goarch, CGO_ENABLED="0"),
            check=True,
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--arch", choices=("aarch64", "x86_64"), default="aarch64")
    args = parser.parse_args()
    build(args.output, args.arch)
