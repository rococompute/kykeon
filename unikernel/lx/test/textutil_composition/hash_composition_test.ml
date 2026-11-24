open Hash_fixture
module Old=Ocaml_hash_reference
module Frozen=Hash_production
module New=struct
 let hash_sort lines=Textutil_sort_command.hash_sort Hashtbl.hash List.map List.sort compare List.map lines
end
module Public=Textutil_sort_command_native
let checks=ref 0
let check label condition=incr checks;if not condition then raise(Driver_failure label)
let observe f=try `Value(f())with Fault n->`Fault n|Invalid_argument text->`Invalid text
let run cap hash values=reset();remaining:=cap;let result=observe(fun()->hash values)in let events=List.rev !events in reset();result,events
let differential values=
 for cap=(-1)to 50 do
  let cap=if cap<0 then None else Some cap in
  let original=run cap Old.hash_sort values in
  check"hash pair/map/compare fault trace"
   (original=run cap Frozen.hash_sort values&&original=run cap New.hash_sort values)
 done
let generic()=
 List.iter differential [ [];[1];[3;1;2];[1;1;1];[max_int;min_int;0;-1;max_int] ];
 List.iter differential [ [];["a";"b";"a"];["\000\255";"";"z";"z"] ];
 let first=ref 1 and second=ref 1 and third=ref 2 in
 let values=[first;second;third;first]in
 let original=Old.hash_sort values and actual=New.hash_sort values in
 check"generic borrowed ref payload/order"(List.for_all2(==)original actual);
 let functions=[(fun x->x+1);(fun x->x+2)]in
 let result hash=try ignore(hash functions);`Success with Invalid_argument text->`Invalid text in
 check"generic functional payload comparison errors"
  (result Old.hash_sort=result New.hash_sort&&result Old.hash_sort=result Public.hash_sort);
 let function_payload x=x in
 let originals=Old.hash_sort[function_payload]and actuals=New.hash_sort[function_payload]in
 check"singleton functional payload identity"(List.hd originals==List.hd actuals);
 let event=Fault 17 in
 let hash _=raise event in
 let catches call=try ignore(call());false with actual->actual==event in
 check"Source primitive hash exception identity"(catches(fun()->Textutil_sort_command.hash_sort hash List.map List.sort Stdlib.compare List.map[1]));
 check"Source primitive comparator exception identity"(catches(fun()->Textutil_sort_command.hash_sort(fun _->0)List.map List.sort(fun _ _->raise event)List.map[1;2]));
 let original=List.init 300(fun i->Bytes.to_string(Bytes.of_string(string_of_int(i mod 31))))in
 check"string physical alias/tie ordering"
  (List.for_all2(==)(Old.hash_sort original)(New.hash_sort original)&&
   List.for_all2(==)(Old.hash_sort original)(Public.hash_sort original));
 (* With equal hashes the whole pair comparison must use payload order. *)
 check"Source equal-hash payload tie break"(Textutil_sort_command.hash_sort(fun _->0)List.map List.sort Stdlib.compare List.map["z";"a";"m"]=["a";"m";"z"])
let input:Obj.t Weak.t=Weak.create 1
let collect()=Gc.full_major();Gc.full_major()
let[@inline never] invoke hash()=
 let values=List.init 32(fun n->ref n)in Weak.set input 0(Some(Obj.repr values));hash values
let phases hash=
 reset();let phases=ref[]in
 hook:=(fun phase->if phase="map:0"||phase="sort"||phase="map:1"then(collect();phases:=(phase,Weak.check input 0)::!phases));
 ignore(invoke hash());reset();List.rev !phases
let lifetime()=
 let original=phases Old.hash_sort and actual=phases New.hash_sort in
 check"hash sort per-phase genuine tail-caller input GC"(original=actual&&original=phases Frozen.hash_sort);
 Printf.printf"hash sort input GC: old=%s Source=%s\n%!"
 (String.concat","(List.map(fun(_,b)->string_of_bool b)original))(String.concat","(List.map(fun(_,b)->string_of_bool b)actual))
let large()=
 let values=List.init 200000(fun n->n mod 173)in
 let measured hash=
  reset();collect();let before=Gc.allocated_bytes()in let result=hash values in
  let bytes=Gc.allocated_bytes()-.before in reset();result,bytes in
 let old,old_bytes=measured Old.hash_sort and actual,new_bytes=measured New.hash_sort in
 check"large native TMC collectors/order"(old=actual);
 check"large hash composition allocation bounded"(abs_float(old_bytes-.new_bytes)<4096.);
 Printf.printf"hash sort 200k: old %.0fB Source %.0fB\n%!"old_bytes new_bytes;
 let raw lines=Native_list.map snd(Native_list.sort Stdlib.compare
   (Native_list.map(fun line->Native_hashtbl.hash line,line)lines))in
 let old,old_bytes=measured raw and actual,new_bytes=measured Public.hash_sort in
 check"public large hash ordering and constant extra allocation"
  (old=actual&&abs_float(old_bytes-.new_bytes)<4096.);
 Printf.printf"public hash sort 200k: raw %.0fB Source %.0fB\n%!"old_bytes new_bytes
let ()=
 generic();lifetime();large();
 Printf.printf"hash composition: %d strict comparisons/contracts passed (%s)\n%!"!checks(match Sys.backend_type with Native->"native"|Bytecode->"bytecode"|Other s->s)
