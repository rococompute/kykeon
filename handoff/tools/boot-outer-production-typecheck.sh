#!/usr/bin/env bash
set -euo pipefail
root=/home/zucc/rococompute
repo=$(realpath "$1")
target=$(mktemp -d "$root/.coordination/lx-production-typecheck.XXXXXXXX")
echo "Standalone production interfaces from $(git -C "$repo" rev-parse HEAD) in $target"
python3 - "$repo" "$target" <<'PY'
import json, subprocess, sys
from collections import Counter
from pathlib import Path

repo, dest = map(Path, sys.argv[1:])
source = repo / "unikernel/lx"
names = set()
tracked = subprocess.check_output(["git", "ls-files", "-z", "--", "unikernel/lx"], cwd=repo).decode()
names.update(Path(p).name for p in tracked.split("\0") if Path(p).parent == Path("unikernel/lx"))
for receipt in (repo / "build").glob("soma-*.json"):
    names.update(json.loads(receipt.read_text())["products"])
for name in sorted(names):
    if Path(name).suffix in {".ml", ".mli"} and Path(name).stem != "shell_catalog":
        if not (source / name).is_file():
            raise FileNotFoundError(source / name)
        (dest / name).symlink_to(source / name)
print(f"{len(list(dest.iterdir()))} real implementation/interfaces linked")
PY
cd "$target"
printf '(lang dune 3.13)\n(name kykeon_production_typecheck)\n' >dune-project
cat >dune <<'DUNE'
(library
 (name lx)
 (libraries lwt unix cstruct fmt logs ipaddr ptime re digestif)
 (flags (:standard -w -32-27-26-37-69)))
DUNE
cat >mirage_mtime.mli <<'MLI'
val elapsed_ns : unit -> int64
MLI
cat >mirage_ptime.mli <<'MLI'
val now : unit -> Ptime.t
MLI
cat >mirage_sleep.mli <<'MLI'
val ns : int64 -> unit Lwt.t
MLI
cat >mirage_crypto_rng.mli <<'MLI'
val generate : int -> string
MLI
sed -i '/(libraries lwt unix/a\ (modules_without_implementation mirage_mtime mirage_ptime mirage_sleep mirage_crypto_rng)' dune
opam exec --switch=kykeon-host -- dune build --profile release -j2 @check
echo "All production lx typechecks passed at $(git -C "$repo" rev-parse HEAD)"

if [[ ${2:-} == --outer ]]; then
    mkdir "$target/outer"
    cp "$root/.coordination/boot-outer-typecheck.TJNrCgQc/"{duration,mirage_block,mirage_runtime,mirage_sleep,tcpip}.mli "$target/outer/"
    cp "$repo"/unikernel/{boot_outer_arguments,boot_outer_net,boot_outer_setup,boot_outer_services,boot_outer_execution,boot_outer_logging,unikernel}.ml "$target/outer/"
    cp "$repo/unikernel/lx/test/ocaml_boot_outer_reference.ml" "$target/outer/frozen_outer.ml"
    cat > "$target/outer/outer_api.ml" <<'ML'
module Original_abi : module type of Frozen_outer = Unikernel
ML
    cd "$target/outer"
    opam exec --switch=kykeon-host -- ocamlfind ocamlc -package lwt,cstruct,fmt,logs,ipaddr,ptime,cmdliner \
      -I "$target/_build/default/.lx.objs/byte" -c \
      duration.mli mirage_block.mli mirage_runtime.mli mirage_sleep.mli tcpip.mli boot_outer_arguments.ml boot_outer_net.ml boot_outer_setup.ml boot_outer_services.ml boot_outer_execution.ml boot_outer_logging.ml unikernel.ml frozen_outer.ml outer_api.ml
    echo "Production outer boot typechecks at $(git -C "$repo" rev-parse HEAD)"
fi
