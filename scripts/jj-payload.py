#!/usr/bin/env python3
"""Fetch/check the pinned jj (Jujutsu) for kykeon images.

Every agent image ships jj at /usr/bin/jj when this payload is present: the
dummy shell runs it as a real guest program, and `git` there answers
"Use `jj` not `git`".  jj's git support is built in (gitoxide), so the
static musl build needs nothing else in the guest; only `jj git fetch` and
`jj git push` would want a git executable.

  python3 scripts/jj-payload.py fetch   # download, verify, unpack
  python3 scripts/jj-payload.py check   # exit 0 and print the binary's path
"""
import argparse
import hashlib
import io
import json
from pathlib import Path
import sys
import tarfile
import urllib.request

HERE = Path(__file__).resolve().parents[1]
VERSION = "0.47.1"
ASSET = f"jj-v{VERSION}-aarch64-unknown-linux-musl.tar.gz"
URL = f"https://github.com/jj-vcs/jj/releases/download/v{VERSION}/{ASSET}"
SHA256 = "0f300e1576de8dabe0a9dedf0b87ae44f8accea5cf54d9a342a51061c1fb1bcd"
PAYLOAD = HERE / "payloads/dl/jj" / VERSION


def check():
    binary = PAYLOAD / "jj"
    manifest = PAYLOAD / "KYKEON-PAYLOAD.json"
    if not binary.is_file() or not manifest.is_file():
        raise SystemExit(f"jj-payload: no jj {VERSION} at {PAYLOAD}; run python3 scripts/jj-payload.py fetch")
    if json.loads(manifest.read_text()).get("version") != VERSION:
        raise SystemExit(f"jj-payload: {manifest} is not for jj {VERSION}; run python3 scripts/jj-payload.py fetch")
    with open(binary, "rb") as f:
        if f.read(4) != b"\x7fELF":
            raise SystemExit(f"jj-payload: {binary} is not an ELF executable")
    print(binary)


def fetch():
    with urllib.request.urlopen(URL) as r:
        data = r.read()
    digest = hashlib.sha256(data).hexdigest()
    if digest != SHA256:
        raise SystemExit(f"jj-payload: {ASSET} has sha256 {digest}, expected {SHA256}")
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as t:
        member = next((m for m in t.getmembers() if m.isfile() and Path(m.name).name == "jj"), None)
        if member is None:
            raise SystemExit(f"jj-payload: no jj executable in {ASSET}")
        body = t.extractfile(member).read()
    PAYLOAD.mkdir(parents=True, exist_ok=True)
    binary = PAYLOAD / "jj"
    tmp = binary.with_suffix(".tmp")
    tmp.write_bytes(body)
    tmp.chmod(0o755)
    tmp.replace(binary)
    (PAYLOAD / "KYKEON-PAYLOAD.json").write_text(json.dumps({"version": VERSION, "url": URL, "sha256": SHA256}, indent=2) + "\n")
    print(binary)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("action", choices=["fetch", "check"])
    args = ap.parse_args()
    fetch() if args.action == "fetch" else check()


if __name__ == "__main__":
    sys.exit(main())
