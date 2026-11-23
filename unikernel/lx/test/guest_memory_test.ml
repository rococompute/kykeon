module O=Ocaml_guest_memory_reference
module P=Guest_memory
module A=Guest_memory_adapter
let checked=ref 0
let native:O.space P.intrinsics={P.current=O.current_space;native_lo=(fun sp->sp.O.lo);native_hi=(fun sp->sp.O.hi);
 native_delta=(fun sp->sp.O.delta);native_cow_lo=(fun sp->sp.O.cow_lo);native_cow_hi=(fun sp->sp.O.cow_hi);native_page=(fun sp address->sp.O.page address)}
let ops={A.strlen=O.raw_strlen}
let observe f=try Ok(f())with O.Fault->Error"fault"|O.Stop->Error"bounded observation"|error->Error(Printexc.to_string error)
let shape sp=Option.map(fun sp->sp.O.lo,sp.hi,sp.delta,sp.cow_lo,sp.cow_hi)sp
let run ?fault ?(rotate=false) ?(change=false) ?(answer=0) original operation fields address length =
 O.events:=[];O.ordinal:=0;O.fault:=fault;O.maximum_events:=100;O.rotating:=rotate;O.raw_answer:=answer;
 let lo,hi,delta,cow_lo,cow_hi=fields in
 let page tag address=O.emit "page"[tag;address];if change then O.active:=None;address+delta+tag*4096 in
 let space:O.space={lo;hi;delta;cow_lo;cow_hi;page=page 0}
 and other:O.space={lo=lo-1;hi=hi+1;delta=delta+1;cow_lo;cow_hi;page=page 1}in
 O.active:=(if operation land 1=0 then None else Some space);O.alternate:=Some other;
 let callback physical offset count=O.emit "callback"[physical;offset;count];
  if change then begin O.active:=Some other;O.emit "nested"[if original then O.tr physical else P.tr native physical]end in
 let result=observe(fun()->match operation/2 with
 |0->`Word(if original then O.xl space address else P.xl native space address)
 |1->`Word(if original then O.tr address else P.tr native address)
 |2->`Word(if original then O.run_end space address else P.run_end native space address)
 |3->(if original then O.pieces address length callback else A.pieces native ops address length callback);`Unit
 |_->`Word(if original then O.strlen address length else A.strlen native ops address length))in
 result,List.rev !(O.events),shape !(O.active)
let check ?fault ?rotate ?change ?answer operation fields address length=
 let old=run ?fault ?rotate ?change ?answer true operation fields address length
 and fresh=run ?fault ?rotate ?change ?answer false operation fields address length in
 incr checked;if old<>fresh then begin
  Printf.eprintf "Guest mismatch op=%d address=%d length=%d fault=%s\n"operation address length(match fault with None->"none"|Some n->string_of_int n);
  List.iter(fun(label,(_,events,_))->Printf.eprintf "%s\n"label;List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int args)))events)["old",old;"Source",fresh];
  failwith "guest memory differs"
 end
let long_traversal count=
 O.observing:=false;
 let pages=ref 0 in let space:O.space={lo=0;hi=0;delta=0;cow_lo=0;cow_hi=0;page=(fun address->incr pages;address)}in
 let run original=
  O.active:=Some space;O.rotating:=false;O.raw_answer:=0;pages:=0;
  let callbacks=ref 0 and total=ref 0 in
  let callback _ offset length=if offset<> !total then failwith "long piece offset changed";incr callbacks;total:= !total+length in
  let length=count*4096 in
  (if original then O.pieces O.high_base length callback else A.pieces native ops O.high_base length callback);
  if !callbacks<>count|| !total<>length|| !pages<>count then failwith "long piece count changed";
  pages:=0;let result=if original then O.strlen O.high_base length else A.strlen native ops O.high_base length in
  if result<>length|| !pages<>count then failwith "long strlen progression changed"in
 run true;run false;O.observing:=true;
 Printf.printf "PASS: %d translated pieces and string-length chunks preserve offsets/results with bounded stack.\n%!"count
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--long"then begin long_traversal(int_of_string Sys.argv.(2));exit 0 end
let ()=
 let words=[min_int;min_int+1;-8193;-4096;-1;0;1;4095;4096;8191;8192;0x2_0000_0000-1;0x2_0000_0000;max_int-4095;max_int]in
 let spaces=[0,8192,0x10000,0,0;4096,8192,-4096,0,16384;
  min_int,max_int,max_int,4096,8192;max_int,min_int,min_int,max_int,min_int;0,0,0,0,0]in
 List.iter(fun fields->List.iter(fun address->List.iter(fun length->for operation=0 to 9 do
  check operation fields address length
 done)words)words)spaces;
 List.iter(fun fields->List.iter(fun operation->List.iter(fun address->List.iter(fun length->List.iter(fun answer->
  check ~rotate:true ~change:true ~answer operation fields address length;
  for fault=0 to 18 do check ~fault ~rotate:true ~change:true ~answer operation fields address length done
 )[0;1;2;3;4])[min_int;-1;0;1;8193;max_int])[4095;8192;0x2_0000_0000;max_int])[3;7;9])spaces;
 let rng=Random.State.make[|0x47554553;0x4d454d|]in
 let word()=if Random.State.bool rng then List.nth words(Random.State.int rng(List.length words))else Random.State.bits rng-Random.State.bits rng in
 for _=1 to 10000 do
  check ~answer:(Random.State.int rng 5) ~rotate:(Random.State.bool rng) ~change:(Random.State.bool rng)
   (Random.State.int rng 10)(word(),word(),word(),word(),word())(word())(word())
 done;
 if P.high_base<>O.high_base||P.high_top<>O.high_top then failwith "guest high address constants changed";
 Printf.printf "PASS: %d Guest translation/piece/string-length comparisons preserve words, space snapshots, callback order, reentry and bounded fault prefixes.\n%!" !checked
