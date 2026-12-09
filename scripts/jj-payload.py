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
import json
from pathlib import Path
import sys

from linux_payload import JJ_PAYLOAD as PAYLOAD, JJ_VERSION as VERSION, checked_jj

ASSET = f"jj-v{VERSION}-aarch64-unknown-linux-musl.tar.gz"
URL = f"https://github.com/jj-vcs/jj/releases/download/v{VERSION}/{ASSET}"
SHA256 = "0f300e1576de8dabe0a9dedf0b87ae44f8accea5cf54d9a342a51061c1fb1bcd"


def check():
    try:
        print(checked_jj(PAYLOAD))
    except (OSError, ValueError) as exc:
        raise SystemExit(f"jj-payload: {exc}") from exc


def fetch():
    from linux_payload import compress_install_file
    import hashlib
    import io
    import tarfile
    import tempfile
    import urllib.request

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
    with tempfile.TemporaryDirectory(dir=PAYLOAD) as stage:
        tmp = Path(stage) / "jj"
        tmp.write_bytes(body)
        tmp.chmod(0o755)
        compress_install_file(tmp)
        manifest = Path(stage) / "KYKEON-PAYLOAD.json"
        manifest.write_text(json.dumps({"version": VERSION, "url": URL, "sha256": SHA256}, indent=2) + "\n")
        tmp.replace(binary)
        manifest.replace(PAYLOAD / manifest.name)
    print(binary)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("action", choices=["fetch", "check"])
    args = ap.parse_args()
    fetch() if args.action == "fetch" else check()


if __name__ == "__main__":
    sys.exit(main())
