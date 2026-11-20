#!/usr/bin/env python3
"""Stage Debian ARM64 libraries for Pi in Kykeon; never install host packages."""
import argparse
import hashlib
import io
import json
import lzma
from pathlib import Path, PurePosixPath
import posixpath
import tarfile
import tempfile
import urllib.request

HERE = Path(__file__).resolve().parents[1]
BASE = "https://deb.debian.org/debian/"
INDEX = BASE + "dists/trixie/main/binary-arm64/Packages.xz"
PACKAGES = {"libc6", "libgcc-s1", "libstdc++6", "libatomic1", "zlib1g",
            "libxcb1", "libxau6", "libxdmcp6", "libbsd0", "libmd0"}


def download(url):
    with urllib.request.urlopen(url, timeout=120) as response:
        return response.read()


def package_records(index):
    records = {}
    for block in lzma.decompress(index).decode().split("\n\n"):
        fields = dict(line.split(": ", 1) for line in block.splitlines() if ": " in line and not line.startswith(" "))
        if fields.get("Package") in PACKAGES and fields.get("Architecture") == "arm64":
            records[fields["Package"]] = fields
    missing = PACKAGES - records.keys()
    if missing:
        raise ValueError("Debian index is missing: " + ", ".join(sorted(missing)))
    return records


def deb_data(blob):
    if blob[:8] != b"!<arch>\n":
        raise ValueError("not a Debian ar archive")
    pos = 8
    while pos + 60 <= len(blob):
        header = blob[pos:pos + 60]
        if header[58:60] != b"`\n":
            raise ValueError("invalid Debian ar header")
        size = int(header[48:58])
        name = header[:16].decode().strip().rstrip("/")
        if size < 0 or pos + 60 + size > len(blob):
            raise ValueError("truncated Debian ar member")
        if name.startswith("data.tar"):
            return blob[pos + 60:pos + 60 + size]
        pos += 60 + size + size % 2
    raise ValueError("Debian package has no data archive")


def extract_libraries(blob, root):
    with tarfile.open(fileobj=io.BytesIO(deb_data(blob))) as tar:
        members = []
        for member in tar.getmembers():
            path = PurePosixPath(member.name)
            if path.is_absolute() or ".." in path.parts:
                raise ValueError("unsafe Debian archive path")
            parts = path.parts
            if not (parts and (parts[0] in ("lib", "lib64") or parts[:2] in (("usr", "lib"), ("usr", "lib64")))):
                continue
            if not (member.isfile() or member.isdir() or member.issym() or member.islnk()):
                raise ValueError("unexpected Debian library entry")
            if member.issym() and member.linkname.startswith("/"):
                # Linux / is the staged root, not the host /. Keep data_filter's
                # escape checks, using an equivalent relative link in the sysroot.
                member.linkname = posixpath.relpath(member.linkname.lstrip("/"), str(path.parent))
            members.append(member)
        tar.extractall(root, members=members, filter="data")


def merged_usr(root):
    # Debian's base-files normally supplies these links, not the library debs.
    # The guest loader asks for /lib/ld-linux-aarch64.so.1 even on merged-/usr.
    for name in ("lib", "lib64"):
        target = root / name
        if (root / "usr" / name).is_dir() and not target.exists() and not target.is_symlink():
            target.symlink_to("usr/" + name)


def fetch(destination):
    if destination.exists():
        raise ValueError(f"destination already exists: {destination}; choose --destination for another runtime")
    destination.parent.mkdir(parents=True, exist_ok=True)
    records = package_records(download(INDEX))
    with tempfile.TemporaryDirectory(prefix=".pi-runtime-", dir=destination.parent) as tmp:
        root = Path(tmp) / "root"
        root.mkdir()
        manifest = []
        for name, record in sorted(records.items()):
            filename = record["Filename"]
            if not filename.startswith("pool/") or ".." in PurePosixPath(filename).parts:
                raise ValueError("invalid Debian package URL")
            blob = download(BASE + filename)
            digest = hashlib.sha256(blob).hexdigest()
            if digest != record["SHA256"]:
                raise ValueError(f"checksum mismatch for {name}")
            extract_libraries(blob, root)
            manifest.append({"package": name, "version": record["Version"], "url": BASE + filename, "sha256": digest})
            print(f"staged {name} {record['Version']} (arm64)")
        merged_usr(root)
        (root / "KYKEON-RUNTIME.json").write_text(json.dumps({"index": INDEX, "packages": manifest}, indent=2) + "\n")
        root.rename(destination)
    print(f"ARM64 runtime at {destination}; run python3 scripts/pi-payload.py check")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--destination", type=Path, default=HERE / "payloads/dl/pi/runtime")
    args = parser.parse_args()
    try:
        fetch(args.destination)
    except (OSError, ValueError, lzma.LZMAError, tarfile.TarError) as exc:
        parser.exit(2, f"pi-runtime: {exc}\n")
