from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys

root = Path(sys.argv[1]).resolve()
receipts = sorted((root / "build").glob("soma-*.json"))
number_of_sources = number_of_products = number_of_contracts = 0
for path in receipts:
    receipt = json.loads(path.read_text())
    number_of_contracts += len(receipt["properties"])
    for key, directory in (("source", root / "soma"), ("products", root / "unikernel/lx")):
        for name, expected in receipt[key].items():
            actual = sha256((directory / name).read_bytes()).hexdigest()
            assert actual == expected, (path, key, name)
    number_of_sources += len(receipt["source"])
    number_of_products += len(receipt["products"])
print(f"{len(receipts)} receipts, {number_of_sources} source hashes, "
      f"{number_of_products} products, {number_of_contracts} local contracts")

tracked = subprocess.check_output(
    ["git", "-C", str(root), "ls-files", "-z", "--", "unikernel"]
).decode().strip("\0").split("\0")
production = [path for path in map(Path, tracked)
              if path.suffix in (".ml", ".mli") and "test" not in path.parts]
def handwritten_lines(path):
    in_catalog = False
    count = 0
    for line in (root / path).read_text().splitlines():
        if path == Path("unikernel/lx/shell.ml"):
            if line.startswith("(* BEGIN SOMA GENERATED SHELL CATALOG:"):
                assert not in_catalog
                in_catalog = True
            if line.startswith("(* END SOMA GENERATED SHELL CATALOG:"):
                assert in_catalog
                in_catalog = False
                continue
        if not in_catalog and line.strip():
            count += 1
    assert not in_catalog
    return count


lines = sum(map(handwritten_lines, production))
adapters = sum(path.name.endswith("_adapter.ml") for path in production)
print(f"{lines} handwritten production lines in {len(production)} files with {adapters} adapter{"s" if adapters != 1 else ""}")
