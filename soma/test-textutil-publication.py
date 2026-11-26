#!/usr/bin/env python3
"""Reject stale or corrupt checked facade artifacts before publishing Textutil."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shlex
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("generation", ROOT / "soma/generate-allocator.py")
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    receipt = json.loads((ROOT / "build/soma-textutil_public_types.json").read_text())
    runtime = json.loads((ROOT / "build/soma-textutil_root_runtime.json").read_text())
    for case in ("source", "values", "modules", "inventory"):
        with tempfile.TemporaryDirectory(prefix="kykeon-publication-gate-") as temporary:
            root = Path(temporary)
            source = root / "soma"
            output = root / "output"
            source.mkdir()
            output.mkdir()
            (root / "build").mkdir()
            for name in receipt["source"].keys() | runtime["source"].keys():
                (source / name).write_bytes((ROOT / "soma" / name).read_bytes())
            for name, expected in receipt["products"].items():
                data = (ROOT / "unikernel/lx" / name).read_bytes()
                assert hashlib.sha256(data).hexdigest() == expected, name
                (output / name).write_bytes(data)
            checked = json.loads(json.dumps(receipt))
            if case == "source":
                path = source / "textutil_publication.definition"
                path.write_bytes(path.read_bytes() + b"\n(* stale Source *)\n")
                expected = "Stale checked publication Source"
            else:
                kind = "module_aliases" if case in ("modules", "inventory") else "value_reexports"
                manifest = "textutil_public_types_native_" + kind + ".manifest"
                lines = (output / manifest).read_text().splitlines()
                row = shlex.split(lines[1])
                if case == "inventory":
                    # Keep byte authentication valid; the declared public API
                    # must still match the expected whole-scope inventory.
                    row[6] = "unexpected_public_name"
                    lines[1] = " ".join(json.dumps(field) for field in row)
                    data = ("\n".join(lines) + "\n").encode()
                    (output / manifest).write_bytes(data)
                    checked["products"][manifest] = hashlib.sha256(data).hexdigest()
                    expected = "Unexpected checked native publication scope"
                else:
                    path = output / row[4]
                    path.write_bytes(path.read_bytes() + b"\ncorrupt publication\n")
                    expected = "Checked publication product provenance differs"
            (root / "build/soma-textutil_public_types.json").write_text(json.dumps(checked))
            (output / "textutil.ml").write_bytes(b"previously checked facade\n")
            before = hashes(output)
            generation.ROOT = root
            os.environ.setdefault("SOMA", str(ROOT.parent / "soma/_build/install/default/bin/soma"))
            try:
                generation.generate(output, "textutil_root_runtime")
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + " accepted unchecked publication")
            assert before == hashes(output), case + " wrote products before rejecting publication"
            assert not (root / "build/soma-textutil_root_runtime.json").exists()
            print("PASS:", case, "rejected before publication; previous outputs unchanged", flush=True)


if __name__ == "__main__":
    main()
