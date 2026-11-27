#!/usr/bin/env python3
"""Reject typed but incompatible Cmd facade inventories before publication."""
import hashlib
import importlib.util
import os
from pathlib import Path
import tempfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("generation", ROOT / "soma/generate-allocator.py")
generation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generation)


def hashes(directory):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.iterdir() if p.is_file()}


def main():
    for case in ("types", "values", "projection"):
        with tempfile.TemporaryDirectory(prefix="kykeon-cmd-publication-") as temporary:
            root = Path(temporary)
            source = root / "soma"
            output = root / "output"
            source.mkdir()
            output.mkdir()
            (root / "build").mkdir()
            module = "cmd_public_facade"
            names = {name + suffix for name in [*generation.DEPENDENCIES[module], module]
                     for suffix in (".soma", ".exp")}
            names.update(generation.FOREIGN_SOURCES[module])
            for name in names:
                (source / name).write_bytes((ROOT / "soma" / name).read_bytes())
            definition = source / "cmd_publication.definition"
            text = definition.read_text()
            if case == "types":
                text = text.replace('As "arg" From', 'As "argument" From')
                expected = "Unexpected checked Cmd public type declarations"
            elif case == "values":
                text = text.replace("Reexport Binding lines :=", "Reexport Binding line_list :=")
                main_source = source / "cmd_public_facade.soma"
                main_source.write_text(main_source.read_text().replace("public_arg,lines,", "public_arg,line_list,"))
                expected = "Unexpected checked native publication scope"
            else:
                text = text.replace('As "(_, getopt)"', 'As "(_, parser)"')
                expected = "Unexpected checked Cmd publication inventory"
            assert text != definition.read_text(), case
            definition.write_text(text)
            (output / "cmd.ml").write_bytes(b"previously checked Cmd facade\n")
            (output / "uint63.ml").write_bytes(b"previously checked support module\n")
            before = hashes(output)
            generation.ROOT = root
            os.environ.setdefault("SOMA", str(ROOT.parent / "soma/_build/install/default/bin/soma"))
            try:
                generation.generate(output, module)
            except RuntimeError as error:
                assert expected in str(error), (case, error)
            else:
                raise AssertionError(case + " accepted an incompatible public inventory")
            assert before == hashes(output), case + " wrote unchecked products"
            assert not (root / "build/soma-cmd_public_facade.json").exists()
            print("PASS:", case, "typed inventory rejected before publication; all previous outputs unchanged", flush=True)


if __name__ == "__main__":
    main()
