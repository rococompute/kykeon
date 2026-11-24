module O=Ocaml_mem_runtime_reference
module P=Mem_runtime
module A=Mem_runtime_adapter
module Range=Allocator_policy
let effects={P.user_memory=O.Guest.user_memory;hi=O.get_hi;put_hi=O.set_hi;free=O.get_free;put_free=O.set_free;
 initial=O.Policy.initial;round_down=O.round_down;round_up=O.round_up;bounds=O.Guest.set_bounds;reserve=O.Policy.reserve_at;
 zero=(fun r->O.Guest.raw_memset r.Range.start 0 r.len);allocation=O.Policy.allocation;free_in=O.Policy.reserve_free_in;
 window_message=(fun start stop low->O.Printf.sprintf "solo5 user memory [0x%x, 0x%x) does not cover 0x%x"start stop low)}
let checked=ref 0
let range start len dirty:Range.range={start;len;dirty}
let run ?fault ?(mutate=0) ?(reserve=0) ?(allocate=0) ?(forced=false) original op region initial high start length=
 O.events:=[];O.ordinal:=0;O.failure:=fault;O.hook:=(fun _->());O.user_region:=region;O.free:=initial;O.hi:=high;
 let remaining=[range 0x500000 4096 false]and zeroes=[range 0x200000 4096 true;range 0x201000 4096 true]and taken=[0x200000,8192]in
 O.remaining:=remaining;O.zeroes:=zeroes;O.taken:=taken;O.reserve_mode:=reserve;O.allocation_mode:=allocate;O.free_in_mode:=forced;
 let once=ref false in
 O.hook:=(fun name->match mutate,name with
 |1,"get-free"->O.hi:=0x900000|2,"put-free"->O.hi:=0x800000|3,"zero"->O.free:=[range 17 23 true]
 |4,"up"->O.free:=[range 0x200000 0x600000 false];O.hi:=0xa00000
 |5,"allocation"->O.free:=[range 0x300000 0x10000 true]
 |6,"initial"->O.hi:=0x700000|7,"down"->O.hi:=123
 |8,"zero" when not !once->once:=true;O.hi:=17;O.free:=[range 1 2 false]
 |9,"free-written"->raise O.Fault|10,"hi-written"->raise O.Fault
 |_->());
 let result=try Ok(if original then match op with
 |0->O.init();P.Unit|1->P.Boolean(O.reserve_at start length)|2->P.Address(O.alloc ~align:start length)
 |_->P.Pairs(O.reserve_free_in start length)
 else let action=match op with
 |0->P.init O.lo|1->P.reserve_at O.lo start length(fun value->P.Done(P.Boolean value))|2->P.alloc O.lo start length
 |_->P.reserve_free_in start length in P.run effects action)
 with error->Error(match error with O.Fault->"fault"|_->Printexc.to_string error)in
 let published= !O.free==remaining in
 let returned=match result with Ok(P.Pairs pairs)->pairs==taken|_->false in
 result,List.rev !(O.events),!O.hi,!O.free,published,returned
let check ?fault ?mutate ?reserve ?allocate ?forced op region initial high start length=
 let expected=run ?fault ?mutate ?reserve ?allocate ?forced true op region initial high start length
 and actual=run ?fault ?mutate ?reserve ?allocate ?forced false op region initial high start length in
 incr checked;if expected<>actual then begin
  Printf.eprintf "Mem mismatch op=%d high=%d start=%d length=%d fault=%s\n"op high start length(match fault with None->"none"|Some value->string_of_int value);
  List.iter(fun(label,(_,events,_,_,_,_))->Printf.eprintf "%s\n"label;List.iter(fun(name,args)->Printf.eprintf "%s %s\n"name(String.concat ","(List.map string_of_int args)))events)["old",expected;"Source",actual];failwith "Mem policy differs"
 end;
 let _,events,_,_,_,_=expected in List.length events
let long_zeroes amount=
 O.observing:=false;O.failure:=None;
 let initial=[range 0x200000 0x600000 true]and remaining=[range 0x500000 4096 false]in
 O.remaining:=remaining;O.zeroes:=List.init amount(fun _->range 0x200000 4096 true);O.reserve_mode:=2;
 let run original=
  O.free:=initial;O.hi:=0x800000;let count=ref 0 in
  O.hook:=(fun name->if name="zero"then begin if !O.free!=initial then failwith "free list published before all zeroes";incr count end);
  let result=if original then O.reserve_at 0x200000 4096 else P.run_boolean effects(P.reserve_at O.lo 0x200000 4096(fun value->P.Done(P.Boolean value)))in
  if not result|| !count<>amount|| !O.free!=remaining then failwith "long zero plan result/identity/order changed"in
 run true;run false;O.observing:=true;O.hook:=(fun _->());
 Printf.printf "PASS: %d zero-plan entries preserve publication order/list identity with bounded stack.\n%!"amount
let ()=if Array.length Sys.argv=3&&Sys.argv.(1)="--long-zeroes"then begin long_zeroes(int_of_string Sys.argv.(2));exit 0 end
let ()=
 let words=[min_int;min_int+1;-1;0;1;4095;4096;0x200000;0x800000;max_int]in
 let states=[[];[range 0x200000 0x600000 false];[range 0x200000 4096 true;range 0x201000 0x3000 false];
 [range min_int max_int true;range max_int min_int false]]in
 List.iter(fun region->List.iter(fun initial->List.iter(fun high->List.iter(fun start->List.iter(fun length->for op=0 to 3 do
 ignore(check op region initial high start length)
 done)words)words)[0;0x800000;min_int;max_int])states)[None;Some(0,0x800000);Some(0x200000,0x800000);Some(0x200001,0x800000);Some(min_int,max_int)];
 for op=0 to 3 do for mutate=0 to 10 do List.iter(fun reserve->List.iter(fun allocate->
 let initial=[range 0x200000 0x600000 true]in
 let amount=check ~mutate ~reserve ~allocate ~forced:true op(Some(0,0x800000))initial 0x800000 4096 8192 in
 for fault=0 to amount do ignore(check ~fault ~mutate ~reserve ~allocate ~forced:true op(Some(0,0x800000))initial 0x800000 4096 8192)done
 )[0;1;2])[0;1;2]done done;
 Printf.printf "PASS: %d Mem window/plan/zero/publication/alias/error and complete primitive fault-prefix comparisons match frozen OCaml.\n%!" !checked


module Real = Mem_runtime_production
let () =
 let marker = Failure (Bytes.to_string (Bytes.of_string "raw memory provider")) in
 let words = [0;4096;0x200000;0x700000;max_int] in
 let public old operation a b region =
  O.events:=[]; O.ordinal:=0; O.failure:=None; O.user_region:=region;
  O.reserve_mode:=0; O.allocation_mode:=0; O.free_in_mode:=false;
  let high = if old then O.hi else Real.hi and free = if old then O.free else Real.free in
  high:=0x800000; free:=[range 0x200000 0x600000 true];
  O.hook:=(fun event -> if operation=4 && event="zero" then raise marker);
  let result = try Ok (if old then match operation with
    | 0 -> O.init (); P.Unit
    | 1 | 4 -> P.Boolean (O.reserve_at a b)
    | 2 -> P.Address (O.alloc ~align:a b)
    | _ -> P.Pairs (O.reserve_free_in a b)
   else match operation with
    | 0 -> Real.init (); P.Unit
    | 1 | 4 -> P.Boolean (Real.reserve_at a b)
    | 2 -> P.Address (Real.alloc ~align:a b)
    | _ -> P.Pairs (Real.reserve_free_in a b))
   with error -> Error (Printexc.to_string error,error==marker) in
  let is_provider (name,_) = not (List.mem name ["get-hi";"put-hi";"get-free";"put-free"]) in
  result, !high, !free, List.filter is_provider (List.rev !(O.events))
 in
 let count=ref 0 in
 List.iter (fun region -> List.iter (fun a -> List.iter (fun b ->
  for operation=0 to 4 do
   if public true operation a b region <> public false operation a b region then
     failwith "actual Mem public provider, failure identity or state changed";
   incr count
  done) words) words) [None;Some (0,0x800000);Some (0x200001,0x800000)];
 O.hook:=(fun _ -> ());
 Printf.printf "PASS: %d actual Mem entry-point state and raw provider/fault identity comparisons.\n%!" !count

let () =
 let module Frozen = Mem_runtime_frozen in
 let existing = [range 0x200000 0x10000 true] in
 let run hi free (effects : Allocator_policy.range P.effects) total runs is_free release alloc =
  hi := 0x800000;
  free := existing;
  assert (effects.hi () = 0x800000 && effects.free () == existing);
  let before = total (), runs (), is_free 0x200000 4096 in
  let allocated = alloc 4096 in
  release 0x200000 4096;
  assert (effects.free () == !free);
  before, allocated, !hi, !free
 in
 let frozen =
  run Frozen.hi Frozen.free Frozen.effects Frozen.total_free Frozen.runs Frozen.is_free Frozen.release
    (Frozen.alloc ?align:None) in
 let generated =
  run Real.hi Real.free Real.effects Real.total_free Real.runs Real.is_free Real.release
    (Real.alloc ?align:None) in
 assert (frozen = generated);
 Printf.printf "PASS: the public allocator borrows its state cells and preserves default alignment and release.\n%!"
