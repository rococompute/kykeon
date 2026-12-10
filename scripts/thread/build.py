"""Build the thread client for Kykeon's 40-bit ARM64 guest address space."""

import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def build(output):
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
    with tempfile.TemporaryDirectory() as directory:
        patched = Path(directory) / "malloc.go"
        patched.write_text(text)
        overlay = Path(directory) / "overlay.json"
        overlay.write_text(json.dumps({"Replace": {str(source): str(patched)}}))
        subprocess.run(
            ["go", "build", "-overlay", str(overlay), "-trimpath",
             "-ldflags=-s -w -T 0x4001000", "-o", output,
             str(Path(__file__).with_name("client.go"))],
            env=dict(os.environ, GOOS="linux", GOARCH="arm64", CGO_ENABLED="0"),
            check=True,
        )


if __name__ == "__main__":
    build(sys.argv[1])
