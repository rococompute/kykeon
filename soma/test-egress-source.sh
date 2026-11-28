#!/usr/bin/env bash
# Test-only client of the Source entry used by boot_outer_services.
set -euo pipefail
native=$1
work=$(mktemp -d)
trap 'rc=$?; if [ "$rc" -ne 0 ]; then tail -n 30 "$work"/*.log 2>/dev/null || true; fi; rm -rf "$work"; exit "$rc"' EXIT
cp "$native"/{soma_nat.ml,soma_effect.ml,soma_handles.ml,uint63.ml,soma_word64.ml,float64.ml,soma_bindings.ml,prog.ml,prog.mli} "$work/"
cd "$work"
cat >check.ml <<'ML'
let checked=ref 0
let prefix_text text=if String.contains text '/' then text else text^"/32"
let reference entries =
 let rules=List.map(fun text->match String.split_on_char ':' text with
  |[address;port]->let number=int_of_string port in
    let prefix=Ipaddr.V4.Prefix.of_string_exn(prefix_text address) in prefix,Some number
  |_->Ipaddr.V4.Prefix.of_string_exn(prefix_text text),None)entries in
 fun address port->entries=[] || match Ipaddr.V4.of_string address with
 |Error _->false
 |Ok address->List.exists(fun(prefix,required)->Ipaddr.V4.Prefix.mem address prefix &&
   match required with None->true|Some number->number=port)rules
let capture f=try Ok(f())with error->Error error
let error_shape=function
 |Ipaddr.Parse_error(message,input)->"ip",message,input
 |Failure message->"failure",message,""
 |error->"other",Printexc.to_string error,""
let ports=[-1;0;22;80;443;65535;65536;min_int;max_int]
let random=Random.State.make[|0x454752;2026;71|]
let random_ip()=String.concat "."(List.init 4(fun _->string_of_int(Random.State.int random 256)))
let queries=["";"::1";"1.2.3.4";"10.0.0.0";"10.255.255.255";"11.0.0.0";
 "127.0.0.1";"0.0.0.0";"255.255.255.255";"192.168.1.1";"001.2.3.4";
 "1.2.3.4/32";"1.2.3.4\000";"1.2.3.4:443";" 1.2.3.4";
 "9223372036854775808.0.0.1";"18446744073709551617.2.3.4";
 String.make 2000 '9'^".0.0.1"] @ List.init 300(fun _->random_ip()) @
 List.init 200(fun _->String.init(Random.State.int random 40)(fun _->Char.chr(Random.State.int random 256)))
let configuration entries =
 let old=capture(fun()->reference entries) and actual=capture(fun()->Prog.policy entries) in
 (match old,actual with
 |Error before,Error after->
   if error_shape before<>error_shape after then failwith("configuration fault mismatch: "^String.concat ","entries);
   assert(Printexc.exn_slot_id before=Printexc.exn_slot_id after);
   (match before,after,entries with
    |Ipaddr.Parse_error(_,a),Ipaddr.Parse_error(_,b),[entry]->assert((a==entry)=(b==entry))
    |_->()); incr checked
 |Ok before,Ok after->List.iter(fun address->List.iter(fun port->
   let expected=before address port and observed=after address port in
   if expected<>observed then failwith("egress mismatch: "^String.concat ","entries^" query "^String.escaped address);
   incr checked)ports)queries
 |_->failwith("configuration phase mismatch: "^String.concat ","entries));
 match actual with
 |Error first->(match capture(fun()->Prog.policy entries)with Error second->assert(first!=second)|_->assert false)
 |_->()
let () =
 List.iter configuration [ [];["1.2.3.4"];["1.2.3.4:443"];["10.0.0.1/8";"127.0.0.1:22"];
  ["0.0.0.0/0"];["255.255.255.255/32"];["0.0.0.0/0:-1"];["0.0.0.0/0:"^string_of_int min_int];
  ["1.2.3.4:+443"];["1.2.3.4:0x1bb"];["1.2.3.4:4_43"];
  ["1.2.3.4/00032"];["9223372036854775808.0.0.1/9223372036854775840"];
  ["bad:nope"];["bad:443"];[""];["1.2.3.4:"];[":80"];["1.2.3.4:80:90"];
  ["999.000.0.0"];["999.0.0.0junk"];["1.2.3.4/999junk"];["1.2.3.4/33"];
  ["1.2.3.4\000"];["1.2.3.4/32\000"];["::1"];["1.2.3.4";"bad:nope"];["bad";"1.2.3.4:nope"] ];
 for width=0 to 32 do configuration["10.11.12.13/"^string_of_int width] done;
 List.iter(fun byte->configuration[String.make 1(Char.chr byte)])(List.init 256 Fun.id);
 let allow=Prog.policy [] in assert(allow(String.make 2000000 'x')0);
 Printf.printf "PASS: %d concrete Source egress decisions/configuration faults; all widths, signed ports, binary/wrapped inputs and exception identity/phase\n" !checked
ML
for backend in ocamlopt ocamlc; do
 ocamlfind "$backend" -w -a -package lwt,ipaddr -linkpkg soma_nat.ml soma_effect.ml soma_handles.ml uint63.ml soma_word64.ml float64.ml soma_bindings.ml prog.mli prog.ml check.ml -o "check-$backend" >"$backend.log" 2>&1
 "./check-$backend"
done
