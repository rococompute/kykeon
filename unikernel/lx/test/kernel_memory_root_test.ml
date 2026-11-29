open Kernel_proc_layout.Layout
module M = Kernel_memory
module P = Kernel_process
module Frozen = Kernel_memory_root_frozen

let require label condition = if not condition then failwith label
let checks = ref 0
let events = ref []
let ordinal = ref 0
let failure = ref None
let injected = Failure "memory-root primitive"
let allocated = ref (Some 0x400000)
let mapped = ref true
let fresh = ref 7
let borrowed = ref 13
let weak_observations = ref []
let observed_owner = Weak.create 1
let observe_record = ref (fun () -> ())

let record name values =
  events := (name, values) :: !events;
  Gc.full_major ();
  weak_observations := Weak.check observed_owner 0 :: !weak_observations;
  (!observe_record) ();
  let index = !ordinal in incr ordinal;
  if Some index = !failure then raise injected

let () =
  Mem.allocator := (fun alignment length ->
    record (if alignment=None then "allocate-default" else "allocate-aligned")
      [Option.value ~default:0 alignment;length]; !allocated);
  Mem.releaser := (fun address length -> record "release-low" [address;length]);
  Guest.memory_clear := (fun address byte length -> record "clear" [address;byte;length]);
  Guest.memory_copy := (fun destination source length -> record "copy" [destination;source;length]);
  Guest.memory_map := (fun root page frame -> record "map" [root;page;frame]; !mapped);
  Guest.memory_unmap := (fun root page -> record "unmap" [root;page]);
  Guest.memory_new := (fun lo hi delta -> record "new" [lo;hi;delta]; !fresh);
  Guest.memory_borrow := (fun lo hi delta low high -> record "borrow" [lo;hi;delta;low;high]; !borrowed)

let allocate, ((frame,(page,release)),(ensure,child)) =
  Kernel_memory_root.providers (fun () -> assert false)

let table rows =
  let value = Hashtbl.create 8 in
  List.iter (fun (key,data) -> Hashtbl.replace value key data) rows; value
let rows table = List.sort compare (Hashtbl.fold (fun key data tail -> (key,data)::tail) table [])
let high mode pid =
  let state = M.space_initial Guest.high_base pid (table (if mode land 4=0 then [] else [Guest.high_base,0x500000])) in
  {high_state={state with
    M.space_cur=(if mode land 1=0 then 0 else 0x600000);
    space_cur_end=(if mode land 1=0 then 0 else 0x602000);
    space_spare=(if mode land 2=0 then [] else [0x700000]);
    space_chunks=[0x400000,0x200000];
    space_resv=[Guest.high_base,0x10000];
    space_parent_pages=(if mode land 8=0 then None else Some (table [Guest.high_base,0x800000]))}}
let process mode pid =
  let process_state = P.initial pid None (Hashtbl.create 4) (Hashtbl.create 4) in
  {process_state={process_state with P.proc_space=(if mode land 1=0 then 0 else 7);
    proc_hvm=(if mode land 2=0 then None else Some (high mode pid))}}
let high_view high =
  let s = high.high_state in
  (s.M.space_resv, rows s.space_pages, s.space_chunks, s.space_cur,s.space_cur_end,
   s.space_spare,s.space_next_va,s.space_owner,s.space_cow,Option.map rows s.space_parent_pages)
let process_view owner =
  let s=owner.process_state in
  (s.P.proc_space,s.proc_owned_space,Option.map high_view s.proc_hvm,
   Option.map (fun g -> g.Guest.lo,g.hi,g.delta,g.cow_lo,g.cow_hi) s.proc_gspace)
let result call = try Ok (call ()) with error ->
  if error==injected then Error "exact injected exception"
  else if error==Guest.Fault then Error "exact guest fault"
  else Error (Printexc.to_string error)

let sample original operation mode address length allocation map root readonly limit at =
  events:=[];ordinal:=0;failure:=at;allocated:=allocation;mapped:=map;fresh:=root;borrowed:=readonly;
  weak_observations:=[];Weak.set observed_owner 0 None;Mem.hi:=limit;
  let owner=process mode 61 and parent=process (mode lor 2) 97 and memory=high mode 61 in
  let answer = match operation with
  |0 -> result (fun () -> match (if original then Mem.alloc length else allocate length) with None->0|Some x->x)
  |1 -> Weak.set observed_owner 0 (Some memory);result (fun () -> (if original then Frozen.hvm_frame else frame) memory)
  |2 -> Weak.set observed_owner 0 (Some memory);owner.process_state <- {owner.process_state with P.proc_hvm=Some memory};
    result (fun () -> (if original then Frozen.hvm_page else page) owner address)
  |3 -> Weak.set observed_owner 0 (Some memory);result (fun () -> (if original then Frozen.hvm_release else release) memory 7 address length;0)
  |4 -> result (fun () -> let before=owner.process_state.P.proc_hvm in
    let actual=(if original then Frozen.ensure_hvm else ensure) owner in
    require "ensure publishes exact high-memory owner" (match owner.process_state.P.proc_hvm with Some published->published==actual|None->false);
    require "ensure reuses the existing high-memory object" (match before with None->true|Some old->old==actual);
    if (if original then Frozen.ensure_hvm else ensure) owner==actual then 1 else 0)
  |5 -> result (fun () -> if (if original then Frozen.make_cow_child else child) ~parent owner then 1 else 0)
  |_ -> assert false in
  answer,List.rev !events,List.rev !weak_observations,high_view memory,process_view owner,process_view parent
let same operation mode address length allocation map root readonly limit =
  let run original at=sample original operation mode address length allocation map root readonly limit at in
  let expected=run true None in
  let compare at =
    let before=run true at and after=run false at in incr checks;
    if before<>after then begin
      Printf.eprintf "memory-root mismatch op=%d mode=%d address=%d length=%d fault=%s\n%!"
        operation mode address length (match at with None->"none"|Some n->string_of_int n);
      failwith "concrete checked memory root differs from frozen wiring"
    end in
  compare None;
  let _,trace,_,_,_,_=expected in
  List.iter (fun at -> compare (Some at)) (List.init (List.length trace+1) Fun.id)
let consumed_sample original operation =
  let owner = Weak.create 1 and memory = Weak.create 1 and parent = Weak.create 1 in
  let seen = ref [] in
  let flags () = Weak.check owner 0,Weak.check memory 0,Weak.check parent 0 in
  events:=[];ordinal:=0;failure:=None;allocated:=Some 0x400000;mapped:=true;fresh:=7;borrowed:=13;
  observe_record := (fun () -> seen:=flags () :: !seen);
  let invoke () =
    let h=high 0 61 and p=process 0 61 and ancestor=process 2 97 in
    Weak.set owner 0 (Some p);Weak.set memory 0 (Some h);Weak.set parent 0 (Some ancestor);
    match operation with
    |0 -> ignore ((if original then Frozen.hvm_frame else frame) h)
    |1 -> p.process_state <- {p.process_state with P.proc_hvm=Some h};
      ignore ((if original then Frozen.hvm_page else page) p Guest.high_base)
    |2 -> ignore ((if original then Frozen.ensure_hvm else ensure) p)
    |3 -> ignore ((if original then Frozen.make_cow_child else child) ~parent:ancestor p)
    |_ -> assert false in
  invoke ();Gc.full_major ();
  let after=flags () in
  observe_record := (fun () -> ());
  require "consumed memory/process/parent owners are released after returning" (after=(false,false,false));
  List.rev !seen,after,List.rev !events

let () =
  List.iter (fun mode ->
    List.iter (fun allocation -> List.iter (fun map ->
      List.iter (fun operation ->
        List.iter (fun (address,length) -> same operation mode address length allocation map 7 13 0x9000)
          [Guest.high_base,4096;Guest.high_base+4096,8192]) [0;1;2;3]
    ) [false;true]) [None;Some 0x400000]
  ) (List.init 16 Fun.id);
  List.iter (fun mode -> List.iter (fun root -> List.iter (fun readonly -> List.iter (fun limit ->
    List.iter (fun operation -> same operation mode Guest.high_base 4096 (Some 0x400000) true root readonly limit) [4;5]
  ) [0x9000;0xd000]) [0;13]) [0;7]) (List.init 4 Fun.id);
  require "concrete allocator preserves absent optional alignment"
    (let _=sample false 0 0 0 4096 (Some 0x400000) true 7 13 0x9000 None in
     match !events with [("allocate-default",[0;4096])]->true|_->false);
  List.iter (fun operation ->
    require "actual concrete root preserves consumed native/bytecode owner lifetimes"
      (consumed_sample true operation=consumed_sample false operation)
  ) [0;1;2;3];
  Printf.printf "PASS: consumed frame/page/ensure/fork owners preserve primitive-time Weak observations and are released after return.\n";
  Printf.printf "PASS: %d concrete memory-root allocation/frame/page/release/ensure/fork state, alias, Weak and exact primitive fault-prefix comparisons.\n" !checks
