"""Restore a hash-verified generated snapshot into its exact Kykeon checkout."""
import argparse
import hashlib
from pathlib import Path
import subprocess
import tarfile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("snapshot")
parser.add_argument("checkout", type=Path)
args = parser.parse_args()
assets = Path(__file__).resolve().parents[1] / "assets"
manifest = dict((name, (revision, sha, int(size))) for name, revision, sha, size in
                map(str.split, (assets / "MANIFEST").read_text().splitlines()))
revision, sha, size = manifest[args.snapshot]
checkout = args.checkout.resolve()
actual = subprocess.check_output(["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()
if actual != revision:
    parser.error(f"checkout is {actual}; snapshot requires {revision}")
archive = assets / f"{args.snapshot}.tar.gz"
if archive.stat().st_size != size or hashlib.sha256(archive.read_bytes()).hexdigest() != sha:
    parser.error("archive size or checksum differs")
with tarfile.open(archive, "r:gz") as tar:
    files = []
    for member in tar:
        relative = Path(member.name)
        destination = checkout / relative
        allowed = (relative.parts[:2] == ("unikernel", "lx")
                   or relative == Path("unikernel/dune-project")
                   or (len(relative.parts) == 2 and relative.parts[0] == "build"
                       and relative.name.startswith("soma-") and relative.suffix == ".json"))
        if not member.isfile() or not allowed or ".." in relative.parts                 or not destination.resolve().is_relative_to(checkout):
            parser.error(f"unexpected archive entry {member.name}")
        value = tar.extractfile(member).read()
        if destination.exists() and destination.read_bytes() != value:
            parser.error(f"would overwrite differing file {destination}")
        files.append((destination, value))
for destination, value in files:
    if not destination.exists():
        destination.parent.mkdir(parents=True, exist_ok=True)
        with destination.open("xb") as stream:
            stream.write(value)
print(f"Restored {len(files)} generated files for {actual}")
