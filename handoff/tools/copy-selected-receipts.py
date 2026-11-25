import argparse
import json
import os
from hashlib import sha256
from pathlib import Path
from tempfile import NamedTemporaryFile

parser = argparse.ArgumentParser()
parser.add_argument("source", type=Path)
parser.add_argument("destination", type=Path)
parser.add_argument("modules", nargs="+")
parser.add_argument("--schema-list", action="store_true")
args = parser.parse_args()

def verify(path, expected):
    data = path.read_bytes()
    if sha256(data).hexdigest() != expected:
        raise SystemExit(f"Receipt hash mismatch for {path}")
    return data

def install(path, data):
    if path.is_file() and path.read_bytes() == data:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.", delete=False) as handle:
        handle.write(data)
        outside = handle.name
    os.chmod(outside, 0o644)
    os.replace(outside, path)

for module in args.modules:
    relative = Path("build") / f"soma-{module}.json"
    receipt = (args.source / relative).read_bytes()
    manifest = json.loads(receipt)
    for name, digest in manifest["source"].items():
        verify(args.destination / "soma" / name, digest)
    for name, digest in manifest["products"].items():
        path = Path("unikernel/lx") / name
        install(args.destination / path, verify(args.source / path, digest))
    install(args.destination / relative, receipt)
    print(f"{module} verified and installed from the exact host-tested revision")

if args.schema_list:
    directory = args.destination / "unikernel/lx"
    patterns = (
        "soma_variant_*.ml", "soma_owned_*.ml", "soma_callable_*.ml",
        "soma_algebraic_*.ml", "*_bindings.ml",
    )
    modules = sorted({
        path.stem[:1].upper() + path.stem[1:]
        for pattern in patterns
        for path in directory.glob(pattern)
    })
    index = ("(" + " ".join(map(json.dumps, modules)) + ")\n").encode()
    install(directory / "native_schema_modules.sexp", index)
