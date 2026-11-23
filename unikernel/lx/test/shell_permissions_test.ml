module O=Ocaml_shell_permissions_reference
module P=Shell_permissions
let checks=ref 0
let node mode=Vfs.mk(Vfs.File{data=Vfs.Mem{b=Bytes.empty;size=0}})mode
let check n mode=
 n.Vfs.mode<-mode;
 let original=O.perm_bits n and direct=P.perm_bits mode and public=Shell.perm_bits n in
 incr checks;
 if direct<>original||public<>original||String.length public<>9 then begin
  Printf.eprintf "permissions mismatch mode%d old%S Source%S public%S\n"mode original direct public;failwith "permission formatter differs"end
let fresh n original=
 List.iter(fun mode->n.Vfs.mode<-mode;
  let render=if original then O.perm_bits else Shell.perm_bits in
  let a=render n and b=render n in
  if a==b then failwith "permission result string was shared across calls";
  let expected=Bytes.to_string(Bytes.of_string a)in
  Bytes.set(Bytes.unsafe_of_string a)0 'Z';
  if b<>expected||render n<>expected then failwith "mutating one output changed another permission result";
  n.Vfs.mode<-mode lxor 511;
  if render n=expected||b<>expected then failwith "mode read was cached or prior output aliased node storage"
 )[0;1;511;min_int;-1;max_int]
let allocation n count original=
 let render=if original then O.perm_bits else Shell.perm_bits in
 let total=ref 0 in Gc.full_major();let before=Gc.allocated_bytes()in
 for i=0 to count-1 do n.Vfs.mode<-Sys.opaque_identity(i land 511);total:= !total+Char.code(render n).[0]done;
 let amount=Gc.allocated_bytes()-.before in
 if !total=0 then failwith "permission benchmark skipped outputs";
 if amount>float_of_int count*.2048.+.65536. then failwith "permission formatter unbounded allocation regression";
 Printf.printf "permission formatter %s: %d results, %.0f bytes allocated\n%!"(if original then "old"else "Source")count amount
let ()=
 let n=node 0 in
 let high=[0;512;4096;0o7000 land(lnot 511);1 lsl 31;1 lsl 50;min_int;max_int land(lnot 511)]in
 for mode=0 to 511 do List.iter(fun prefix->check n(mode lor prefix))high done;
 List.iter(check n)[min_int;min_int+1;-1;0;1;max_int-1;max_int];
 let rng=Random.State.make[|0x5045524d;0x42495453|]in
 for _=1 to 10000 do
  let bits=Int64.logor(Int64.shift_left(Int64.of_int(Random.State.bits rng))33)(Int64.of_int(Random.State.bits rng))in
  check n(Int64.to_int bits)
 done;
 fresh n true;fresh n false;
 allocation n 100000 true;allocation n 100000 false;
 Printf.printf "PASS: %d raw/public permission-word comparisons, fresh-output aliases and high-bit independence match frozen OCaml.\n%!" !checks
