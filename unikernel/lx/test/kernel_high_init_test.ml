module O=Ocaml_kernel_high_init_reference
module B=Kernel_high_bindings
open O
let checked=ref 0
let result f=try `Return(f())with Guest.Fault->`Fault|Injected n->`Injected n|exn->`Other(Printexc.to_string exn)
let mkstate pid root high window={Process.proc_pid=pid;proc_space=root;proc_owned_space=None;proc_hvm=high;proc_gspace=window}
let high owner=
 let pages=Hashtbl.create 16 in
 let state=Memory.space_initial Guest.high_base owner pages in
 {high_state={state with Memory.space_resv=[5,7;11,13];space_next_va=12345;space_chunks=[17,19];space_cur=23;space_spare=[29]}}
let window lo hi delta={Guest.lo;hi;delta;page=(fun a->a+1);cow_lo=37;cow_hi=41}
let summary_high h=
 let s=h.high_state in s.Memory.space_resv,s.space_chunks,s.space_cur,s.space_cur_end,s.space_spare,s.space_next_va,s.space_owner,s.space_cow,
 Hashtbl.length s.space_pages,Option.map Hashtbl.length s.space_parent_pages
let run ?(parent_window=0) original operation root has_high has_window parent_high new_root readonly_root mutation fault=
 O.events:=[];O.ordinal:=0;O.fault:=None;O.hook:=(fun _->());
 Guest.next_root:=new_root;Guest.readonly_root:=readonly_root;Mem.hi:=0x9000;
 Mem.next_alloc:=(if parent_window=2 then None else Some 0x5000);
 let existing=high 101 and inherited=high 103 in
 let p={process_state=mkstate 107 root(if has_high then Some existing else None)(if has_window then Some(window 43 47 53)else None)}in
 let parent_gspace=if parent_window=0 then None else Some(window 211 223 227)in
 let parent=if mutation=8 then p else{process_state=mkstate 109 113(if parent_high then Some inherited else None)parent_gspace}in
 let state_before=p.process_state and parent_before=parent.process_state in
 let saved_window=ref None and reentered=ref false in
 O.hook:=(fun name->match mutation,name with
 |1,"root"|1,"readonly"->p.process_state<-{p.process_state with Process.proc_pid=127;proc_gspace=Some(window 59 61 67)}
 |2,"table"->p.process_state<-{p.process_state with Process.proc_pid=131;proc_gspace=Some(window 71 73 79)}
 |3,"set_high"->p.process_state<-{p.process_state with Process.proc_gspace=Some(window 83 89 97)}
 |4,"set_owned"->parent.process_state<-{parent.process_state with Process.proc_hvm=Some existing}
 |5,"fork"->inherited.high_state<-{inherited.high_state with Memory.space_resv=[137,139]}
 |6,"set_window"->saved_window:=p.process_state.Process.proc_gspace
 |9,"table" when not !reentered->reentered:=true;ignore(if original then O.ensure_hvm p else B.ensure_hvm p)
 |7,"root"|7,"readonly"->Guest.next_root:=0;Guest.readonly_root:=0
 |_ ->());
 O.events:=[];O.ordinal:=0;O.fault:=fault;
 let answer=if operation=0 then result(fun()->let h=(if original then O.ensure_hvm p else B.ensure_hvm p)in `High(summary_high h,h==existing,h==inherited))
 else result(fun()->`Bool(if original then O.make_cow_child ~parent p else B.make_cow_child ~parent p))in
 O.fault:=None;O.hook:=(fun _->());
 let current=p.process_state in
 let callback=Option.map(fun w->p.process_state<-{p.process_state with Process.proc_space=149};w.Guest.page 151)current.Process.proc_gspace in
 let source_shared=match current.Process.proc_hvm,parent_before.Process.proc_hvm with
 |Some h,Some before->(match h.high_state.Memory.space_parent_pages with Some pages->pages==before.high_state.Memory.space_pages|None->false)
 |_ ->false in
 let window=Option.map(fun w->w.Guest.lo,w.hi,w.delta,w.cow_lo,w.cow_hi)current.Process.proc_gspace in
 answer,List.rev !(O.events),current.Process.proc_pid,current.proc_space,current.proc_owned_space,Option.map summary_high current.proc_hvm,window,callback,
 (current==state_before),(parent.process_state==parent_before),source_shared,Option.map(fun w->w==Option.get state_before.Process.proc_gspace)!saved_window
let check ?(parent_window=0) operation root has_high has_window parent_high new_root readonly_root mutation fault=
 let old=run ~parent_window true operation root has_high has_window parent_high new_root readonly_root mutation fault
 and fresh=run ~parent_window false operation root has_high has_window parent_high new_root readonly_root mutation fault in
 incr checked;if old<>fresh then failwith(Printf.sprintf"high init #%d op=%d root=%d high=%b window=%b parent=%b parent-window=%d new=%d ro=%d mutation=%d fault=%s" !checked operation root has_high has_window parent_high parent_window new_root readonly_root mutation(match fault with None->"none"|Some n->string_of_int n))
let ()=
 let words=[min_int;-1;0;1;4096;max_int]in
 for operation=0 to 1 do List.iter(fun root->List.iter(fun has_high->List.iter(fun has_window->List.iter(fun parent_high->
 List.iter(fun new_root->List.iter(fun readonly_root->for mutation=0 to 9 do
 check operation root has_high has_window parent_high new_root readonly_root mutation None;
 for fault=0 to 9 do check operation root has_high has_window parent_high new_root readonly_root mutation(Some fault)done
 done)words)words)[false;true])[false;true])[false;true])words done;
 (* A parent with a private window: copied window, failed copy allocation,
    and every prefix fault of the copy, table and ownership steps. *)
 List.iter(fun parent_window->List.iter(fun has_high->List.iter(fun parent_high->
  List.iter(fun readonly_root->for mutation=0 to 9 do
  check ~parent_window 1 0 has_high false parent_high 7 readonly_root mutation None;
  for fault=0 to 11 do check ~parent_window 1 0 has_high false parent_high 7 readonly_root mutation(Some fault)done
  done)words)[false;true])[false;true])[1;2];
 Printf.printf"PASS: %d kernel high-init outcome/state/order/mutation/identity/fault comparisons matched\n%!" !checked
let reset()=O.events:=[];O.ordinal:=0;O.fault:=None;O.hook:=(fun _->());Guest.next_root:=7;Guest.readonly_root:=13;Mem.hi:=0x9000
let assert_case name value=incr checked;if not value then failwith name
let ()=
 (* A million reservations are borrowed, never traversed or rebuilt. *)
 let ranges=List.init 1000000(fun n->n,n+1)in
 let shared_pages=Stdlib.Hashtbl.create 16 in Stdlib.Hashtbl.add shared_pages 1 2;
 let run original=
  reset();let parent_high={high_state={(Memory.space_initial Guest.high_base 157 shared_pages) with Memory.space_resv=ranges;space_next_va=max_int}}in
  let parent={process_state=mkstate 163 167(Some parent_high)None}and child={process_state=mkstate 173 0 None None}in
  Gc.full_major();let bytes=Gc.allocated_bytes()and time=Sys.time()in
  let answer=if original then O.make_cow_child ~parent child else B.make_cow_child ~parent child in
  let allocated=Gc.allocated_bytes()-.bytes and elapsed=Sys.time()-.time in
  let h=Option.get child.process_state.Process.proc_hvm in
  assert_case"fork reservation sharing"(answer&&h.high_state.Memory.space_resv==ranges);
  assert_case"fork parent page sharing"(Option.get h.high_state.Memory.space_parent_pages==shared_pages);
  assert_case"fork next address preserved"(h.high_state.Memory.space_next_va=max_int);
  assert_case"fork fresh own page table"(h.high_state.Memory.space_pages!=shared_pages);
  Printf.printf"High-init %s fork with1M reservations: %.0f allocated bytes,%.6f CPU seconds\n%!"(if original then"native"else"Source")allocated elapsed;
  assert_case"fork no parent-sized copy"(allocated<16384.)in
 run true;run false
let[@inline never] callback_fixture original weak=
 reset();let p={process_state=mkstate 179 0 None None}in
 ignore(if original then O.ensure_hvm p else B.ensure_hvm p);
 Weak.set weak 0(Some p);(Option.get p.process_state.Process.proc_gspace).Guest.page
let[@inline never] borrowed_fixture original weak=
 reset();let h=high 181 in let parent={process_state=mkstate 191 193(Some h)None}in
 let child={process_state=mkstate 197 0 None None}in
 Weak.set weak 0(Some(Obj.repr parent));Weak.set weak 1(Some(Obj.repr h));Weak.set weak 2(Some(Obj.repr h.high_state));
 ignore(if original then O.make_cow_child ~parent child else B.make_cow_child ~parent child);child
let ()=
 List.iter(fun original->
  let weak=Weak.create 1 in let callback=ref(Some(callback_fixture original weak))in
  Gc.full_major();assert_case"page callback retains owner"(Weak.check weak 0);
  assert_case"retained callback remains usable"((Option.get !callback)211=7 lxor 211);
  callback:=None;Gc.full_major();assert_case"released callback frees owner cycle"(not(Weak.check weak 0));
  let weak=Weak.create 3 in let child=borrowed_fixture original weak in
  Gc.full_major();for index=0 to 2 do assert_case"borrowed pages release parent/old state"(not(Weak.check weak index))done;
  assert_case"borrowed child remains valid"(Option.is_some child.process_state.Process.proc_hvm)
 )[true;false];
 Printf.printf"PASS: %d final kernel high-init comparisons including reentrancy,1M sharing and Weak/GC lifetimes\n%!" !checked

let () =
  let module Layout = Kernel_proc_layout.Layout in
  let module Process = Kernel_process in
  let module Source = Kernel_high_provider in
  let old_table = Stdlib.Hashtbl.create 2 in
  let signals = Stdlib.Hashtbl.create 2 in
  let owner : Layout.proc = { process_state = Process.initial 31 None old_table signals } in
  let boundary = ref 0x16000 in
  let fault = Failure "original fresh high fault" in
  let sizes = ref [] and roots = ref [] in
  let table capacity =
    sizes := capacity :: !sizes;
    owner.process_state <- { owner.process_state with proc_pid = 79 };
    Stdlib.Hashtbl.create capacity in
  let allocate lo hi delta = roots := [lo; hi; delta] :: !roots; 0x8000 in
  let readonly lo hi delta a b = roots := [lo; hi; delta; a; b] :: !roots; 0xc000 in
  let page process address =
    assert (process == owner);
    address + process.process_state.proc_pid in
  let copies = ref [] and releases = ref [] in
  let ops = Source.make_operations 0x20000 0x4000 (fun () -> !boundary)
      allocate readonly table page fault
      (fun length -> Some (0x40000 + length))
      (fun destination source length -> copies := [destination; source; length] :: !copies)
      (fun address length -> releases := [address; length] :: !releases) in
  assert (ops.allocate_root () = 0x8000 && ops.allocate_readonly 0x1000 0x2000 = 0xc000);
  assert (!roots = [[0; 0; 0; 0x1000; 0x2000]; [0; 0; 0]]);
  assert (ops.allocation_fault () == fault && ops.read_low () = 0x4000 && ops.read_limit () = 0x16000);
  boundary := 0x28000;
  assert (ops.read_limit () = 0x28000);
  ops.store_root owner 0x8000;
  ops.store_owned owner 0x8000;
  let fresh = ops.make_initial owner in
  assert (fresh.high_state.space_owner = 79 && !sizes = [1024]);
  ops.store_high owner fresh;
  assert (ops.read_root owner = 0x8000 && Option.get (ops.read_high owner) == fresh);
  assert (owner.process_state.proc_owned_space = Some ((0x8000, 0), 0));
  ops.store_window owner 0x4000 0x10000 0 0x8000 0xc000;
  let window = Option.get (ops.read_window owner) in
  assert (ops.view_window window = ((0x4000, 0x10000), 0));
  assert (window.cow_lo = 0x8000 && window.cow_hi = 0xc000 && window.page 11 = 90);
  assert (owner.process_state.proc_fds == old_table);
  assert (ops.allocate_private 0x2000 = Some 0x42000);
  ops.copy_memory 0x42000 0x13000 0x2000;
  ops.release_memory 0x42000 0x2000;
  assert (!copies = [[0x42000; 0x13000; 0x2000]] && !releases = [[0x42000; 0x2000]]);
  assert (ops.allocate_private_table 0x10000 0x12000 0x42000 0x4000 0x16000 = 0xc000);
  assert (List.hd !roots = [0x10000; 0x12000; 0x42000; 0x4000; 0x16000]);
  ops.store_owned_private owner 0xc000 0x42000 0x2000;
  assert (owner.process_state.proc_owned_space = Some ((0xc000, 0x42000), 0x2000));
  print_endline "PASS: high-memory providers borrow the live process and re-read it after the allocating table callback."

(* A parent with a private window forks with its own copy of the window and
   copy-on-write views elsewhere; a failed copy allocation changes nothing. *)
let () =
  reset ();
  let parent = {process_state=mkstate 251 257 None (Some (window 0x10000 0x12000 0x30000))}
  and child = {process_state=mkstate 263 0 None None} in
  Mem.next_alloc := Some 0x50000;
  let answer = B.make_cow_child ~parent child in
  let s = child.process_state in
  assert_case "window fork succeeds" answer;
  assert_case "window fork owns its copy" (s.Process.proc_owned_space = Some ((13, 0x50000), 0x2000));
  assert_case "window fork translates the copy and pages the rest"
    (match s.Process.proc_gspace with
     | Some g -> g.Guest.lo = 0x10000 && g.hi = 0x12000 && g.delta = 0x40000 && g.cow_lo = Mem.lo && g.cow_hi = 0x9000
     | None -> false);
  assert_case "window copied from the parent's frames before the table"
    (List.rev !(O.events) |> List.filter (fun (name, _) -> name = "copy" || name = "readonly")
     = ["copy", [0x50000; 0x40000; 0x2000]; "readonly", [0x10000; 0x12000; 0x50000; Mem.lo; 0x9000]]);
  reset ();
  let child = {process_state=mkstate 269 0 None None} in
  Mem.next_alloc := None;
  assert_case "failed window copy allocation falls back" (not (B.make_cow_child ~parent child));
  assert_case "failed window copy leaves the child alone"
    (child.process_state.Process.proc_space = 0 && child.process_state.Process.proc_gspace = None);
  reset ();
  let child = {process_state=mkstate 271 0 None None} in
  Mem.next_alloc := Some 0x50000; Guest.readonly_root := 0;
  assert_case "failed window table releases the copy" (not (B.make_cow_child ~parent child));
  assert_case "failed window table frees exactly the copy"
    (List.mem ("release", [0x50000; 0x2000]) !(O.events) && child.process_state.Process.proc_space = 0);
  Printf.printf "PASS: private-window fork copies, translates and releases its window\n%!"
