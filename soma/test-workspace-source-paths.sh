#!/usr/bin/env bash
# Test-only client of the real native graph's published workspace API.
set -euo pipefail
products=$1
native=$2
work=$(mktemp -d)
trap 'rc=$?; if [ "$rc" -ne 0 ]; then tail -n 30 "$work"/*.log 2>/dev/null || true; fi; rm -rf "$work"; exit "$rc"' EXIT
cp "$products"/{workspace_protocol.ml,workspace_protocol.mli,workspace_protocol_bindings.ml} "$work/"
cp "$native"/{soma_nat.ml,soma_effect.ml,soma_handles.ml,uint63.ml,soma_word64.ml,float64.ml} "$work/"
cd "$work"
cat >check.ml <<'ML'
let checked=ref 0
let reference path =
 let parts=String.split_on_char '/' path in
 if path="" || String.contains path '\000' || List.exists(fun p->p=""||p="."||p="..")parts
 then None else Some parts
let result path = try Some(Workspace_protocol.parts path) with Failure message ->
 assert(message="invalid workspace path");None
let check path =
 let expected=reference path and actual=result path in assert(expected=actual);
 (match actual with
 | None -> ()
 | Some parts -> assert(String.concat "/" parts=path);
   if List.length parts=1 then assert(List.hd parts==path));
 incr checked
let rec exhaustive depth prefix =
 check prefix;
 if depth>0 then List.iter(fun c->exhaustive(depth-1)(prefix^String.make 1 c))['\000';'/';'.';'a';'\255']
let () =
 exhaustive 6 "";
 List.iter check ["simple";"a/b/c";"a//b";"a/.hidden";"a/../b";"..";"a\000b";"\255/\128";"a/\000/b"];
 let random=Random.State.make[|199;11;2026|] in
 for _=1 to 10000 do
  check(String.init(Random.State.int random 128)(fun _->Char.chr(Random.State.int random 256)))
 done;
 let large=String.make 2000000 'x' in let start=Sys.time() in check large; assert(Sys.time()-.start<15.);
 let fields=["workspace-v1";"a/b";"420";"file";"\000\255payload";"directory";"493";"directory";""] in
 let wire=Workspace_protocol.encode_wire fields in
 assert(Workspace_protocol.decode_wire wire=fields);
 let entries=Workspace_protocol.entries wire in
 assert(List.length entries=2);
 let file=List.hd entries in
 assert(file.Workspace_protocol.path="a/b" && file.Workspace_protocol.mode=420 && file.Workspace_protocol.data=Some "\000\255payload");
 let bad=Workspace_protocol.encode_wire ["workspace-v1";"a/../b";"420";"file";"payload"] in
 (try ignore(Workspace_protocol.entries bad);failwith "accepted traversal" with Failure message ->assert(message="invalid workspace path"));
 Printf.printf "PASS: %d workspace paths, binary bytes, identity, traversal/NUL rejection and wire/entry integration\n" !checked
ML
for backend in ocamlopt ocamlc; do
 ocamlfind "$backend" -w -a -package lwt -linkpkg soma_nat.ml soma_effect.ml soma_handles.ml uint63.ml soma_word64.ml float64.ml workspace_protocol_bindings.ml workspace_protocol.mli workspace_protocol.ml check.ml -o "check-$backend" >"$backend.log" 2>&1
 "./check-$backend"
done
