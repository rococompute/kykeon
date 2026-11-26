#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")"&&pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$here"/{platform.ml,check.ml} "$work/"
cp "$here"/../../{soma_nat.ml,soma_effect.ml,soma_handles.ml,uint63.ml,soma_word64.ml,float64.ml} "$work/"
for suffix in before after;do
 printf '%s\n' 'module Make()=struct' >"$work/$suffix.ml"
 if [ "$suffix" = before ];then cat "$here/before.txt" >>"$work/$suffix.ml";else cat "$here/../../boot_outer_coordinator.rendered" >>"$work/$suffix.ml";fi
 printf '%s\n' 'end' >>"$work/$suffix.ml"
done
python3 - "$here/../.." "$work" <<'PY'
from pathlib import Path
import sys,shlex
root=Path(sys.argv[1]);out=Path(sys.argv[2])
for name in ['native_variants.manifest','native_static_data.manifest']:
 for row in (root/('boot_outer_coordinator_'+name)).read_text().splitlines()[1:]:
  f=shlex.split(row)[3];(out/f).write_bytes((root/f).read_bytes())
PY
cd "$work"
for compiler in ocamlc ocamlopt;do
 ocamlfind "$compiler" -package lwt.unix,cstruct -w -a -c soma_nat.ml soma_effect.ml soma_handles.ml uint63.ml soma_word64.ml float64.ml platform.ml soma_variant_*.ml soma_data_*.ml
 objects=$(ocamldep -sort soma_nat.ml soma_effect.ml soma_handles.ml uint63.ml soma_word64.ml float64.ml platform.ml soma_variant_*.ml soma_data_*.ml)
 if [ "$compiler" = ocamlc ];then objects=${objects//.ml/.cmo};else objects=${objects//.ml/.cmx};fi
 ocamlfind "$compiler" -package lwt.unix,cstruct -linkpkg -w -a -open Platform -o "check-$compiler" $objects before.ml after.ml check.ml
 ./"check-$compiler"
done
