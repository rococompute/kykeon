#!/usr/bin/env bash
# Actual published guest code: exhaustive usable offsets in the last int page.
set -euo pipefail
products=$1
native=$2
work=$(mktemp -d)
trap 'rc=$?; if [ "$rc" -ne 0 ]; then tail -n 30 "$work"/*.log 2>/dev/null || true; fi; rm -rf "$work"; exit "$rc"' EXIT
cp "$products"/{guest_memory.ml,guest_memory.mli} "$work/"
cp "$native"/{soma_nat.ml,soma_effect.ml,soma_handles.ml,uint63.ml,soma_word64.ml,float64.ml} "$work/"
cd "$work"
cat >check.ml <<'ML'
module P=Guest_memory
let checked=ref 0
let calls=ref 0
let native:unit P.intrinsics={current=(fun()->Some());native_lo=(fun()->0);native_hi=(fun()->0);
 native_delta=(fun()->0);native_cow_lo=(fun()->0);native_cow_hi=(fun()->0);
 native_page=(fun() _->incr calls;0)}
let check start amount=
 let stop=start+amount in
 let expected=min amount(4096-(start land 4095))in
 (match P.checked_page_piece start stop with Some(_,count)->assert(count=expected)|None->assert false);
 calls:=0;
 (match P.step native(P.Pieces((),start,stop,start,(fun _ _ _->()),fun()->P.Done P.Memory_unit))with
 |P.Apply(_,physical,offset,count,next)->
  assert(!calls=1 && physical=start land 4095 && offset=0 && count=expected);
  assert(count>0 && count<=amount);
  (match next()with P.Pieces(_,_,_,position,_,_)->assert(position=start+count && position<=stop)|_->assert false)
 |_->assert false);
 incr checked
let ()=
 assert(Sys.int_size=63);
 for offset=0 to 4094 do
  let start=max_int-4095+offset in
  List.iter(check start)[1;min 17(max_int-start);max_int-start]
 done;
 for offset=0 to 4095 do List.iter(check(0x2_0000_0000+offset))[1;17;4096;8193]done;
 assert(P.checked_page_piece max_int max_int=None);
 assert(P.checked_page_piece (-1) 1=None);
 Printf.printf "PASS: %d actual page-piece boundaries, bounded counts and next positions; every final-page offset; the prior 1-byte/4096-byte overrun now returns 1\n" !checked
ML
for backend in ocamlopt ocamlc; do
 ocamlfind "$backend" -w -a -package lwt -linkpkg soma_nat.ml soma_effect.ml soma_handles.ml uint63.ml soma_word64.ml float64.ml guest_memory.mli guest_memory.ml check.ml -o "check-$backend" >"$backend.log" 2>&1
 "./check-$backend"
done
