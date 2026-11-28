#!/usr/bin/env python3
"""Compare the checked/extracted allocator against the original OCaml policy.

Only fake Guest operations run on the host. No VM, broker, model or C code runs.
"""
import os
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile
import tomllib

ROOT = Path(__file__).resolve().parents[1]


def main():
    plan_path = ROOT / "kykeon.build.toml"
    plan_hash = hashlib.sha256(plan_path.read_bytes()).hexdigest()
    plan = tomllib.loads(plan_path.read_text())["build"]
    products = ROOT / plan["directory"]
    available = {}
    for name, node in {**plan.get("unit", {}), **plan.get("publish", {})}.items():
        output = Path(node["output"])
        if len(output.parts) == 1 and output.suffix in {".ml", ".mli"}:
            module = output.stem[:1].upper() + output.stem[1:]
            available.setdefault(module, []).append((name, output.name))
    toolchain = ["opam", "exec", "--switch=" + os.environ.get("KYKEON_SWITCH", "kykeon"), "--", "ocamlfind"]
    configured = os.environ.get("SOMA", str(ROOT.parent / "soma/_build/install/default/bin/soma"))
    soma = shutil.which(configured) or configured
    with tempfile.TemporaryDirectory(prefix="kykeon-soma-mem-test-") as temporary:
        work = Path(temporary)
        for source in (ROOT / "soma/tests").glob("*.ml"):
            shutil.copyfile(source, work / source.name)
        # Compute the host dependency closure with OCaml's parser, preserving
        # the frozen Guest mock and oracles. Product ownership comes from the
        # native graph/receipts, never the removed Python policy dictionaries.
        seen = {p.stem[:1].upper() + p.stem[1:] for p in work.glob("*.ml")}
        pending = ["Allocator_policy", "Mem", "Mem_runtime"]
        while pending:
            module = pending.pop()
            if module in seen:
                continue
            seen.add(module)
            files = []
            for owner, filename in available[module]:
                receipt = tomllib.loads((products / ".receipts" / (owner + ".toml")).read_text())
                path = products / filename
                assert receipt["config-sha256"] == plan_hash, "run make soma-products before testing"
                assert receipt["output"] == filename and receipt["sha256"] == hashlib.sha256(path.read_bytes()).hexdigest()
                shutil.copyfile(path, work / filename)
                files.append(filename)
            modules = subprocess.check_output(toolchain + ["ocamldep", "-modules", "-one-line", *files], cwd=work, text=True)
            for line in modules.splitlines():
                pending.extend(name for name in line.partition(":")[2].split() if name in available and name not in seen)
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
            for name in ("allocator.soma", "allocator.exp"):
                shutil.copyfile(ROOT / "soma" / name, source / name)
            with (source / "allocator.exp").open("a") as proof:
                proof.write("\n" + addition)
            output = case / "output"
            output.mkdir()
            prior = b"previously checked product\n"
            for name in ("uint63.ml", "prog.ml", "prog.mli"):
                (output / name).write_bytes(prior)
            environment = dict(os.environ)
            environment.update(SOMA_REQUIRE_VERIFICATION="1", SOMA_SOURCE_ONLY_OCAML="1")
            result = subprocess.run([soma, "extract", "allocator.soma", "-o", str(output)], cwd=source,
                                    env=environment, text=True, capture_output=True)
            assert result.returncode != 0, f"{label} proof unexpectedly accepted"
            assert all(p.read_bytes() == prior for p in output.iterdir()), f"{label} proof published products"
            if label in ("admitted", "gradual"):
                expected = "untrusted assumptions" if label == "admitted" else "gradual evidence is not permitted"
                assert expected in result.stderr, result.stderr
        print("PASS: false, admitted and gradual evidence rejected before product publication.")


if __name__ == "__main__":
    main()
