#!/usr/bin/env python3
"""Fetch and validate the pinned Linux ARM64 artifacts for reference runs."""

import argparse
import base64
import hashlib
import json
from pathlib import Path
import shutil
import tarfile
import tempfile
from urllib.request import urlopen

from linux_payload import elf_info


def fetch_artifact(spec, directory):
    directory.mkdir()
    archive = directory / "artifact"
    with urlopen(spec["url"], timeout=30) as response, archive.open("wb") as output:
        shutil.copyfileobj(response, output)
    with archive.open("rb") as source:
        if "sha256" in spec:
            actual = hashlib.file_digest(source, "sha256").hexdigest()
            expected = spec["sha256"]
        else:
            digest = hashlib.file_digest(source, "sha512").digest()
            actual = "sha512-" + base64.b64encode(digest).decode("ascii")
            expected = spec["integrity"]
    if actual != expected:
        raise ValueError(f"checksum mismatch for {spec['url']}")
    with tarfile.open(archive) as source:
        source.extractall(directory, filter="data")
    archive.unlink()
    root = directory / spec["archiveRoot"]
    executable = root / spec["entrypoint"]
    if "needed" in spec:
        info = elf_info(executable)
        if info is None or info[:2] != (spec["interpreter"], spec["needed"]):
            raise ValueError(f"unexpected ELF closure for {executable}")
    return root


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="new directory for verified artifacts")
    args = parser.parse_args()
    destination = args.destination.absolute()
    if destination.exists() or destination.is_symlink():
        parser.error(f"destination already exists: {destination}")
    manifest = Path(__file__).with_name("typescript-toolchain.json")
    specs = json.loads(manifest.read_text())
    with tempfile.TemporaryDirectory(dir=destination.parent) as temporary:
        staging = Path(temporary) / "toolchain"
        staging.mkdir()
        roots = {
            key: fetch_artifact(specs[key], staging / key)
            for key in ("node", "typescriptJavaScript", "typescriptLauncher", "typescriptNative")
        }
        dependency = specs["typescriptNative"]["launcherDependency"]
        link = roots["typescriptLauncher"] / "node_modules" / dependency
        link.parent.mkdir(parents=True)
        link.symlink_to(Path("../../../../typescriptNative") / roots["typescriptNative"].name)
        shutil.copyfile(manifest, staging / manifest.name)
        staging.rename(destination)


if __name__ == "__main__":
    main()
