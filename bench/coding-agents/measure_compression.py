"""Measure transparent compression on temporary copies of pinned executables."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import time
from storage_usage import file_usage


def measure_copy(source):
    with tempfile.TemporaryDirectory() as temp:
        if Path(temp).stat().st_dev != source.stat().st_dev:
            raise ValueError("Set TMPDIR to a scratch directory on the source volume")
        copy = Path(temp) / "copy"
        start = time.monotonic()
        subprocess.run(["/usr/bin/ditto", "--hfsCompression", source, copy], check=True)
        elapsed = time.monotonic() - start
        with source.open("rb") as original, copy.open("rb") as compact:
            sha = hashlib.file_digest(original, "sha256").hexdigest()
            if hashlib.file_digest(compact, "sha256").hexdigest() != sha:
                raise ValueError(f"compression changed the contents of {source}")
        return dict(file=str(source), before=file_usage(source), after=file_usage(copy),
                    sha256=sha, compression_seconds=elapsed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", type=Path, nargs="+")
    for source in parser.parse_args().files:
        print(json.dumps(measure_copy(source)), flush=True)
