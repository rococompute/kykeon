#!/usr/bin/env bash
set -euo pipefail
here=$(cd "$(dirname "$0")"&&pwd)
source_root=$(cd "$here/../.."&&pwd)
work=$(mktemp -d)
trap 'rc=$?;if [ "$rc" -ne 0 ];then tail -n 35 "$work"/*.log 2>/dev/null||true;fi;rm -rf "$work";exit "$rc"' EXIT
cp "$here"/{check.ml,guest_abi_bindings.ml} "$work/"
cp "$here/before.txt" "$work/before.ml"
cp "$source_root/guest.ml" "$work/current.ml"
for name in soma_effect soma_handles soma_nat soma_word64 uint63 float64 guest_memory guest_layout guest_layout_bindings guest_public_runtime guest_public_runtime_bindings;do
 for suffix in ml mli;do
  if [ -f "$source_root/$name.$suffix" ];then cp "$source_root/$name.$suffix" "$work/";fi
 done
done
python3 - "$source_root" "$work" <<'PY'
from pathlib import Path
import hashlib,shlex,shutil,sys
source,work=map(Path,sys.argv[1:])
for manifest in ['guest_layout_native_algebraic.manifest','guest_public_runtime_native_callables.manifest','guest_public_runtime_native_record_aliases.manifest','guest_public_facade_native_binding_initializers.manifest']:
 for row in (source/manifest).read_text().splitlines()[1:]:
  symbol,path,source_hash,file,digest=shlex.split(row)
  assert hashlib.sha256((source/file).read_bytes()).hexdigest()==digest
  shutil.copyfile(source/file,work/file)
PY
cd "$work"
for compiler in ocamlc ocamlopt;do
 files=(soma_nat.ml soma_effect.ml soma_handles.ml uint63.ml soma_word64.ml float64.ml)
 while IFS= read -r file;do files+=("$file");done < <(ocamldep -sort soma_algebraic_*.ml soma_callable_*.ml|tr ' ' '\n'|sed '/^$/d')
 files+=(guest_abi_bindings.ml)
 for name in guest_memory guest_layout_bindings guest_layout guest_public_runtime_bindings guest_public_runtime;do
  if [ -f "$name.mli" ];then files+=("$name.mli");fi
  files+=("$name.ml")
  if [ "$name" = guest_memory ];then files+=(soma_record_*.ml);fi
 done
 files+=(soma_published_*.ml before.ml current.ml check.ml)
 ocamlfind "$compiler" -package lwt.unix,cstruct -linkpkg -w -a -o "check-$compiler" "${files[@]}" >"build-$compiler.log" 2>&1
 ./"check-$compiler"
done
