#!/usr/bin/env python3
"""Deleting a required invariant must block publication of generated products."""
import hashlib
import importlib.util
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("generation", ROOT / "soma/generate-allocator.py")
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)
CASES = {
    "allocator": "invalid_reservation_has_no_plan",
    "kernel_mapping": "mmap_requires_valid_rounded_length",
    "boot_policy": "restricted_egress_monotone",
    "kernel_transport": "denied_datagram_never_reaches_send",
    "workspace_protocol": "accepted_workspace_path_is_clean",
}


def main():
    with tempfile.TemporaryDirectory(prefix="kykeon-invariant-gate-") as temporary:
        for module, theorem in CASES.items():
            root = Path(temporary) / module
            source = root / "soma"
            output = root / "output"
            source.mkdir(parents=True)
            output.mkdir()
            (root / "build").mkdir()
            names = {name + suffix for name in [*generation.DEPENDENCIES.get(module, []), module]
                     for suffix in (".soma", ".exp")}
            names.update(generation.FOREIGN_SOURCES.get(module, ()))
            names.add("generate-allocator.py")
            for name in names:
                shutil.copyfile(ROOT / "soma" / name, source / name)
            proof = source / (module + ".exp")
            text, count = re.subn(r"\bTheorem " + theorem + r"\b", "Theorem removed_invariant", proof.read_text())
            assert count == 1, (module, theorem, count)
            proof.write_text(text)
            product = generation.MODULES[module][0]
            for name in (product + ".ml", product + ".mli", "uint63.ml"):
                (output / name).write_bytes(b"previously checked product\n")
            before = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in output.iterdir()}
            environment = dict(os.environ)
            environment.setdefault("SOMA", str(ROOT.parent / "soma/_build/install/default/bin/soma"))
            result = subprocess.run(["python3", str(source / "generate-allocator.py"), "--module", module,
                                     "--output", str(output)], env=environment, text=True, capture_output=True)
            assert result.returncode != 0, module + " accepted a deleted invariant"
            assert "proof audit failed: missing=" in result.stderr and theorem in result.stderr, result.stderr
            after = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in output.iterdir()}
            assert before == after, module + " published unchecked products"
            print("PASS:", module, "rejects deleted", theorem, "before publication", flush=True)


if __name__ == "__main__":
    main()
