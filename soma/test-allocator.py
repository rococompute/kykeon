#!/usr/bin/env python3
"""Compare the checked/extracted allocator against the original OCaml policy.

Only fake Guest operations run on the host. No VM, broker, model or C code runs.
"""
import os
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def main():
    with tempfile.TemporaryDirectory(prefix="kykeon-soma-mem-test-") as temporary:
        work = Path(temporary)
        subprocess.run(["python3", str(ROOT / "soma/generate-allocator.py"), "--output", str(work)], check=True)
        for source in (ROOT / "soma/tests").glob("*.ml"):
            shutil.copyfile(source, work / source.name)
        # Mem now uses its generated Native runtime. Include those checked
        # dependencies so the original public-API/history tests still run.
        for module in ("mem_runtime", "mem_public"):
            receipt = json.loads((ROOT / "build" / ("soma-" + module + ".json")).read_text())
            for name in receipt["products"]:
                if name.endswith((".ml", ".mli")) and name != "uint63.ml":
                    shutil.copyfile(ROOT / "unikernel/lx" / name, work / name)
        toolchain = ["opam", "exec", "--switch=" + os.environ.get("KYKEON_SWITCH", "kykeon"), "--", "ocamlfind"]
        files = sorted(p.name for p in work.iterdir() if p.suffix in (".ml", ".mli"))
        order = subprocess.check_output(toolchain + ["ocamldep", "-package", "lwt.unix", "-sort", *files],
                                        cwd=work, text=True).split()
        for compiler in ("ocamlopt", "ocamlc"):
            command = toolchain + [compiler, "-thread", "-package", "lwt.unix", "-linkpkg", "-w", "-a",
                                   *order, "-o", "allocator-test"]
            subprocess.run(command, cwd=work, check=True)
            subprocess.run([str(work / "allocator-test")], cwd=work, check=True)

        # A false proof must fail checking, and admitted/gradual evidence must
        # fail the assumption audit. Previously published products survive.
        for label, addition in [
            ("false", "Theorem false_certificate : False. Proof. exact I. Qed.\n"),
            ("admitted", "Theorem false_certificate : False. Admitted.\n"),
            ("gradual", "Definition unchecked_certificate : False := unk.\n"),
        ]:
            case = work / label
            source = case / "soma"
            source.mkdir(parents=True)
            for name in ("allocator.soma", "allocator.exp", "generate-allocator.py", "artifact_origin.py"):
                shutil.copyfile(ROOT / "soma" / name, source / name)
            with (source / "allocator.exp").open("a") as proof:
                proof.write("\n" + addition)
            output = case / "output"
            output.mkdir()
            prior = b"previously checked product\n"
            for name in ("uint63.ml", "allocator_policy.ml", "allocator_policy.mli"):
                (output / name).write_bytes(prior)
            environment = dict(os.environ)
            environment.setdefault("SOMA", str(ROOT.parent / "soma/_build/install/default/bin/soma"))
            result = subprocess.run(["python3", str(source / "generate-allocator.py"), "--output", str(output)],
                                    env=environment, text=True, capture_output=True)
            assert result.returncode != 0, f"{label} proof unexpectedly accepted"
            assert all(p.read_bytes() == prior for p in output.iterdir()), f"{label} proof published products"
            if label in ("admitted", "gradual"):
                expected = "untrusted assumptions" if label == "admitted" else "gradual evidence is not permitted"
                assert expected in result.stderr, result.stderr
        print("PASS: false, admitted and gradual evidence rejected before product publication.")


if __name__ == "__main__":
    main()
