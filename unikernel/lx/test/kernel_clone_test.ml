(* Differential execution of the production clone interpreter against the
   pre-migration do_clone body. The oracle owns primitives, never decisions. *)
module C=Kernel_clone
module Frozen=Kernel_clone_adapter
module R=Ocaml_kernel_clone_reference
module P=Kernel_process
open R
let frozen_effects={
 Frozen.parent=(fun t->t.proc);copy_context=(fun t->Guest.ctx_copy t.ctx);register=Guest.set;
 new_thread=(fun p tid ctx->R.new_thread ?tid p ctx);
 copy_mask=(fun source target->R.set_mask target source.sigmask);
 copy_altstack=(fun source target->R.set_altstack target source.altstack);
 thread_id=(fun t->t.tid);process_id=(fun p->p.process_state.P.proc_pid);
 write32=Guest.set_u32;write_child32=(fun p address value -> R.emit "write-child32" [p.process_state.P.proc_pid; address; value] []);clear_tid=R.set_clear;spawn=(fun t-> !(R.spawn_thread_ref)t);
 new_process=(fun p->R.new_proc ~parent:p());
 inherit_field=(fun source target->function
 |C.Inherit_exe->R.set_exe target source.process_state.P.proc_exe
 |C.Inherit_cmdline->R.set_cmdline target source.process_state.P.proc_cmdline
 |C.Inherit_env->R.set_env target source.process_state.P.proc_env
 |C.Inherit_umask->R.set_umask target source.process_state.P.proc_umask
 |C.Inherit_brk_low->R.set_brk_lo target source.process_state.P.proc_brk_lo
 |C.Inherit_brk->R.set_brk target source.process_state.P.proc_brk
 |C.Inherit_brk_high->R.set_brk_hi target source.process_state.P.proc_brk_hi);
 descriptors=(fun source target->R.Hashtbl.iter(fun n f->R.Descriptor_runtime.perform(R.fd_effects target)(R.Descriptor.copy_entry n f))source.process_state.P.proc_fds);
 cow_state=(fun p->let s=p.process_state in
  let low,high,borrowed=match s.P.proc_hvm with None->0,0,false|Some h->let lo,hi=h.high_state.Memory.space_cow in lo,hi,Option.is_some h.high_state.Memory.space_parent_pages in
  {C.clone_has_high=Option.is_some s.proc_hvm;clone_translation=Option.map(fun g->g.Guest.lo,g.Guest.hi)s.proc_gspace;
   clone_space=s.proc_space;clone_cow_low=low;clone_cow_high=high;clone_borrowed_pages=borrowed});
 make_cow=(fun parent child->R.make_cow_child ~parent child);stack_pointer=(fun t i->Guest.get t.ctx i);
 maps=(fun p->p.process_state.P.proc_maps);peek=Guest.peek;waiter=R.Lwt.wait;
 store_waiter=(fun p waiter->R.set_vfork_waiter p(Some waiter));
 await=(fun q->R.emit "await" [q.qid][];q.promise);poke=Guest.poke
}
let generated_effects (frozen : (_, _, _, _, _) Frozen.effects) = {
  C.parent=frozen.parent;
  copy_context=frozen.copy_context;
  register=frozen.register;
  new_thread=frozen.new_thread;
  copy_mask=frozen.copy_mask;
  copy_altstack=frozen.copy_altstack;
  thread_id=frozen.thread_id;
  process_id=frozen.process_id;
  write32=frozen.write32;
  write_child32=frozen.write_child32;
  clear_tid=frozen.clear_tid;
  spawn=frozen.spawn;
  allocate_process=frozen.new_process;
  inherit_field=frozen.inherit_field;
  descriptors=frozen.descriptors;
  cow_state=frozen.cow_state;
  make_cow=frozen.make_cow;
  stack_pointer=frozen.stack_pointer;
  maps=frozen.maps;
  peek=frozen.peek;
  waiter=frozen.waiter;
  store_waiter=frozen.store_waiter;
  await=frozen.await;
  poke=frozen.poke;
}
let effects = generated_effects frozen_effects
type config={flags:int;newsp:int;sp:int;maps:(int*int)list;cow:int;cow_success:bool;wait:int;mode:int;fds:int;ptid:int;ctid:int;tls:int}
let checked=ref 0
let base={flags=0;newsp=0;sp=0x4800;maps=[0x1000,0x8000];cow=0;cow_success=false;wait=0;mode=0;fds=3;ptid=0x7710;ctid=0x7720;tls=0x123456}
let configure_cow p kind=
 let high lo hi borrowed={high_state={Memory.space_cow=(lo,hi);space_parent_pages=borrowed}}in
 let h,g,space=match kind with
 |0->None,None,0 |1->None,Some{Guest.lo=17;hi=19},0 |2->None,None,88
 |3->Some(high 0 0 None),Some{Guest.lo=17;hi=17},88
 |4->Some(high 0 0 None),None,0
 |5->Some(high 0 0 None),Some{Guest.lo=17;hi=19},0
 |6->Some(high 1 0 None),Some{Guest.lo=17;hi=17},0
 |7->Some(high 0 1 None),Some{Guest.lo=17;hi=17},0
 |8->Some(high 0 0(Some 0)),Some{Guest.lo=17;hi=17},0
 |9->Some(high min_int max_int None),Some{Guest.lo=min_int;hi=max_int},0
 |_->None,Some{Guest.lo=0x10000;hi=0x12000},88 in
 p.process_state<-{p.process_state with P.proc_hvm=h;proc_gspace=g;proc_space=space}
let make_parent c=
 let p={process_state=P.initial 7 None(Stdlib.Hashtbl.create 8)()}in
 p.process_state<-{p.process_state with P.proc_ppid=3;proc_cwd="/parent";proc_exe="/bin/parent";
 proc_cmdline=["parent";"a\000b"];proc_env=["X=Y";"Z=\255"];proc_umask=0o027;
 proc_brk_lo=0x100;proc_brk=0x300;proc_brk_hi=0x700;proc_sigreturn_pc=0x777;
 proc_status=Some 19;proc_reaped=true;proc_maps=c.maps;proc_fmaps=[13,17];proc_pgid=31;
 proc_fixed=[23];proc_owned_space=Some((11,12),13)};
 configure_cow p c.cow;
 let shared={oid=81;refs=2}and other={oid=82;refs=1}in
 List.iteri(fun i n->if i<c.fds then Stdlib.Hashtbl.replace p.process_state.P.proc_fds n {obj=(if i=1 then other else shared);cloexec=(i mod 2=0)})[0;4;9];
 let ctx={Guest.id=9;registers=Array.init 40(fun i->i*31+7)}in ctx.registers.(Guest.r_sp)<-c.sp;
 let t={tid=8;proc=p;ctx;sigmask=0x1234;altstack=(0x6650,1,0x5000);clear_tid=0x7730}in
 p.process_state<-P.with_threads p.process_state[t];p,t
let fd_snapshot fds=Stdlib.Hashtbl.fold(fun n f acc->(n,f.obj.oid,f.obj.refs,f.cloexec)::acc)fds[]|>List.sort compare
let process_snapshot p=
 let s=p.process_state in
 (s.P.proc_pid,s.proc_ppid,fd_snapshot s.proc_fds,s.proc_cwd,s.proc_exe,s.proc_cmdline,s.proc_env,
  s.proc_brk_lo,s.proc_brk,s.proc_brk_hi,s.proc_sigreturn_pc,List.map(fun t->t.tid)s.proc_threads,
  s.proc_status,s.proc_reaped,Option.map(fun q->q.qid)s.proc_vfork_waiter,s.proc_maps,s.proc_fmaps,
  s.proc_umask,s.proc_pgid,s.proc_fixed,s.proc_space,Option.map(fun g->g.Guest.lo,g.hi)s.proc_gspace,
  s.proc_owned_space,Option.map(fun h->h.high_state.Memory.space_cow,h.high_state.Memory.space_parent_pages)s.proc_hvm)
let thread_snapshot t=t.tid,t.proc.process_state.P.proc_pid,t.ctx.id,Array.to_list t.ctx.registers,t.sigmask,t.altstack,t.clear_tid
let promise_state p=match Real_lwt.state p with Real_lwt.Sleep->`Sleep|Real_lwt.Return n->`Return n|Real_lwt.Fail R.Fault->`Fail "fault"|Real_lwt.Fail e->`Fail(Printexc.to_string e)
let status=function Error m->`Throw m|Ok p->(promise_state p:>[`Sleep|`Return of int|`Fail of string|`Throw of string])
let capture ?failure c original=
 R.events:=[];R.index:=0;R.failure:=failure;R.hook:=(fun _->());R.processes:=[];R.threads:=[];R.next:=100;
 R.Lwt.next:=0;R.Lwt.pending:=[];R.cow_reply:=c.cow_success;
 R.spawn_immediate:=(c.wait=1 || c.wait=3);R.spawn_fails:=(c.wait=2 || c.wait=3);R.ids_after_spawn:=(c.mode=1);
 let p,t=make_parent c in
 let mutate_fields()=p.process_state<-{p.process_state with P.proc_exe="changed";proc_cmdline=["changed"];
  proc_env=["CHANGED=1"];proc_umask=0o077;proc_brk_lo=31;proc_brk=32;proc_brk_hi=33}in
 let fired=ref false in
 R.hook:=(fun event->match c.mode,event with
 |2,"process.new"->mutate_fields()
 |3,"exe"->mutate_fields()
 |4,"thread.new"->t.sigmask<-0x7654;t.altstack<-(7,8,9)
 |5,"mask"->t.altstack<-(17,18,19)
 |6,"cow.make"->p.process_state<-P.with_maps p.process_state[0,0x10000];t.ctx.registers.(Guest.r_sp)<-0x6500
 |7,"clear-tid"->configure_cow p 2;p.process_state<-P.with_maps p.process_state[]
 |8,"wait.create"->p.process_state<-P.with_maps p.process_state[];t.ctx.registers.(Guest.r_sp)<-0
 |9,"spawn" when not !fired->fired:=true;mutate_fields();t.ctx.registers.(Guest.r_sp)<-0
 |10,"write32" when not !fired->fired:=true;List.iter(fun child->child.process_state<-{child.process_state with P.proc_pid=121})!(R.processes);List.iter(fun child->child.tid<-122)!(R.threads)
 |11,"fds.iterate"->Stdlib.Hashtbl.replace p.process_state.P.proc_fds 22{obj={oid=83;refs=1};cloexec=true}
 |12,"await"|13,"release"->List.iter(fun child->child.process_state<-{child.process_state with P.proc_pid=133})!(R.processes)
 |14,"altstack"->configure_cow p 2
 |15,"register.read"->p.process_state<-P.with_maps p.process_state[0,0x10000]
 |_->());
 let run () =
  match original with
  | `Original -> R.do_clone t c.flags c.newsp c.ptid c.tls c.ctid
  | `Frozen -> Frozen.perform frozen_effects (C.begin_clone Guest.r_sp Guest.r_tpidr t c.flags c.newsp c.ptid c.tls c.ctid)
  | `Generated -> C.launch effects Guest.r_sp Guest.r_tpidr t c.flags c.newsp c.ptid c.tls c.ctid in
 let result=try Ok(Real_lwt.with_value R.scope_key(Some 700)run)with R.Fault->Error "fault"|e->Error(Printexc.to_string e)in
 let before=status result in
 let prior=List.rev !(R.events)in
 (* Resolve outside the caller's address-space scope. The continuation must
    restore captured bytes while retaining scope 700, even on delayed wake. *)
 let release_result=try Real_lwt.with_value R.scope_key(Some 999)(fun()->
  List.iter R.release !(R.processes));None with R.Fault->Some "fault"|e->Some(Printexc.to_string e)in
 let after=status result in
 let states=List.map process_snapshot(p::List.rev !(R.processes)),List.map thread_snapshot(t::List.rev !(R.threads))in
 let distinct=List.map(fun child->child.process_state.P.proc_fds != p.process_state.P.proc_fds)!(R.processes)in
 let entries=List.map(fun child->Stdlib.Hashtbl.fold(fun n f acc->
  (n,match Stdlib.Hashtbl.find_opt p.process_state.P.proc_fds n with None->false,false|Some parentfd->f!=parentfd,f.obj==parentfd.obj)::acc)child.process_state.P.proc_fds[]|>List.sort compare)!(R.processes)in
 let pending=List.map(fun q->q.qid,match Real_lwt.state q.promise with Real_lwt.Sleep->`Sleep|Real_lwt.Return()->`Return|Real_lwt.Fail R.Fault->`Fail|Real_lwt.Fail _->`Other)!(R.Lwt.pending)in
 before,prior,after,List.rev !(R.events),states,distinct,entries,pending,release_result
let print_status=function `Sleep->"Sleep"|`Return n->"Return "^string_of_int n|`Fail s->"Fail "^s|`Throw s->"Throw "^s
let dump(before,_,after,events,_,_,_,_,release_result)=
 Printf.eprintf "before=%s after=%s release=%s\n"(print_status before)(print_status after)(Option.value ~default:"ok" release_result);
 List.iter(fun(name,values,strings,scope)->Printf.eprintf " %s [%s] [%s] scope=%s\n"name(String.concat ","(List.map string_of_int values))(String.concat ","(List.map String.escaped strings))(match scope with None->"none"|Some n->string_of_int n))events
let check ?failure c=
 let expected=capture ?failure c `Original in let actual=capture ?failure c `Generated in
 if capture ?failure c `Frozen <> actual then failwith "generated clone differs from frozen adapter";
 incr checked;
 (* Process CHILD_SETTID now belongs to the child's address space. The
    frozen executor still checks the order of the generated action. *)
 let changed = c.flags land R.clone_child_settid <> 0 && c.flags land R.clone_thread = 0 in
 if not changed && expected<>actual then begin
  Printf.eprintf "Clone mismatch #%d flags=%#x newsp=%d sp=%d cow=%d success=%b wait=%d mode=%d fds=%d failure=%s\n" !checked c.flags c.newsp c.sp c.cow c.cow_success c.wait c.mode c.fds (match failure with None->"none"|Some n->string_of_int n);
  dump expected;dump actual;failwith "clone policy differs from original OCaml"
 end;expected
let flags bits=List.fold_left(fun acc(i,flag)->if bits land(1 lsl i)<>0 then acc lor flag else acc)0
 [0,0x100;1,0x400;2,0x4000;3,0x10000;4,0x80000;5,0x100000;6,0x200000;7,0x1000000]
let edges=[0;1;4095;4096;4097;0x4800;max_int;min_int;-1]
let map_cases=[[];[0x1000,0x8000];[0,4096];[0x4800,1];[0x4800,0];[0x4800,-1];
 [0x1000,0x8000;0x4000,0x1000];[0x4000,0x1000;0x1000,0x8000];[max_int-10,30];
 [min_int,4096];[min_int,max_int];[-4096,8192];[0,max_int];[max_int,1]]
let assert_contract label value=incr checked;if not value then failwith("original clone contract: "^label)
let has name events=List.exists(fun(n,_,_,_)->n=name)events
let reference_contracts()=
 let(before,prior,after,events,_,_,_,_,_)=capture base `Original in
 assert_contract "mapped plain fork suspends before release"(before=`Sleep && after=`Return 100);
 assert_contract "saved bytes restored only after release"(not(has "poke" prior)&&has "poke" events);
 assert_contract "restore uses caller translation context"(List.for_all(fun(name,_,_,scope)->name<>"poke"||scope=Some 700)events);
 assert_contract "delayed release runs in distinct context"(List.exists(fun(name,_,_,scope)->name="release"&&scope=Some 999)events);
 let(before,_,after,events,_,_,_,_,_)=capture{base with wait=2} `Original in
 assert_contract "rejected wait fails without restoring bytes"(before=`Sleep && after=`Fail "fault" && not(has "poke" events));
 let(before,_,_,events,_,_,_,_,_)=capture{base with maps=[];cow=2} `Original in
 assert_contract "unmapped plain fork returns immediately"(before=`Return 100 && not(has "await" events)&&not(has "peek" events));
 let(before,_,_,events,_,_,_,_,_)=capture{base with cow=3;cow_success=true} `Original in
 assert_contract "successful COW skips stack and wait"(before=`Return 100&&has "cow.make" events&&not(has "register.read" events)&&not(has "await" events));
 let(before,_,_,events,_,_,_,_,_)=capture{base with flags=R.clone_vm lor R.clone_files} `Original in
 assert_contract "VM waits, copies files, resets altstack, skips COW"(before=`Sleep&&has "fd.copy" events&&not(has "altstack" events)&&not(has "cow.make" events));
 let(before,_,_,events,_,_,_,_,_)=capture{base with flags=R.clone_thread lor R.clone_vfork lor R.clone_vm} `Original in
 assert_contract "thread path returns without process, descriptors, altstack or waiter"(before=`Return 100&&not(has "process.new" events)&&not(has "fd.copy" events)&&not(has "altstack" events)&&not(has "wait.create" events));
 let(before,_,after,events,_,_,_,_,_)=capture{base with mode=13} `Original in
 assert_contract "delayed result reads PID after release"(before=`Sleep&&after=`Return 133&&has "poke" events)
let snapshot_sharing_contract () =
  let source = Bytes.make 4096 'a' in
  let read = Kernel_clone_provider.snapshot_reader (fun _ size -> Bytes.sub_string source 0 size) () in
  let weak = Weak.create 1 in
  let exercise () =
    let first = read 0 4096 in
    assert_contract "identical live blocks share storage" (first == read 4096 4096);
    Bytes.set source 17 'b';
    let changed = read 4096 4096 in
    assert_contract "modified blocks keep independent bytes" (first.[17] = 'a' && changed.[17] = 'b');
    Weak.set weak 0 (Some changed)
  in
  exercise ();
  Gc.full_major ();
  assert_contract "cache releases retired snapshots" (not (Weak.check weak 0));
  ignore (Sys.opaque_identity read)

let snapshot_allocation_contract () =
  let attempts = ref 0 in
  let read_with error times =
    attempts := 0;
    let read _ _ =
      incr attempts;
      if !attempts <= times then raise error else "saved" in
    Kernel_clone_provider.snapshot_reader read () in
  let recover = read_with Out_of_memory 1 in
  assert_contract "snapshot read recovers after one allocation failure"
    (recover 0 5 = "saved" && !attempts = 2);
  let exhausted = read_with Out_of_memory 2 in
  assert_contract "persistent allocation failure stops after one retry"
    (try ignore (exhausted 0 5); false with Out_of_memory -> !attempts = 2);
  let invalid = read_with Not_found 1 in
  assert_contract "unrelated guest faults propagate immediately"
    (try ignore (invalid 0 5); false with Not_found -> !attempts = 1)

let snapshot_collision_contract () =
  let seen = Stdlib.Hashtbl.create 256 in
  let block tag =
    let bytes = Bytes.make 4096 'c' in
    Bytes.set_int32_le bytes 0 (Int32.of_int tag);
    Bytes.unsafe_to_string bytes in
  let rec collision tag =
    let content = block tag in
    let slot = Stdlib.Hashtbl.hash content land 16383 in
    match Stdlib.Hashtbl.find_opt seen slot with
    | Some earlier -> earlier, tag
    | None -> Stdlib.Hashtbl.add seen slot tag; collision (tag + 1) in
  let first, second = collision 0 in
  let read = Kernel_clone_provider.snapshot_reader (fun address _ -> block address) () in
  let a = read first 4096 and b = read second 4096 in
  assert_contract "hash collisions preserve both fork images"
    (String.equal a (block first) && String.equal b (block second) && a <> b)

let window_snapshot_contract () =
  let size = 3 * C.snapshot_chunk + 17 in
  let memory = Bytes.init size (fun i -> Char.chr ((i lxor (i lsr 9)) land 255)) in
  let original = Bytes.copy memory in
  let restore = ref None in
  let guest = {effects with
    peek = (fun address length ->
      assert (length > 0 && length <= C.snapshot_chunk);
      Bytes.sub_string memory address length);
    poke = (fun address data -> Bytes.blit_string data 0 memory address (String.length data))} in
  let capture () =
    let request = C.capture_window 63 0 size (fun write_back ->
      restore := Some write_back; C.Clone_done ()) in
    ignore (Lwt_main.run (C.perform guest request));
    Option.get !restore in
  let outer = capture () in
  Bytes.fill memory 0 size 'x';
  let inner = capture () in
  Bytes.fill memory 0 size 'y';
  ignore (Lwt_main.run (C.perform guest (inner (C.Clone_done ()))));
  assert_contract "nested child restores every parent byte" (Bytes.for_all ((=) 'x') memory);
  ignore (Lwt_main.run (C.perform guest (outer (C.Clone_done ()))));
  assert_contract "outer child restores the unaligned complete window" (Bytes.equal original memory)

let private_window_contract () =
 (* A remapped parent forks copy-on-write: no stack or window snapshot, no
    wait; the child owns a copy of the window (see kernel_high_init_test). *)
 let before,_,_,events,_,_,_,_,_=capture {base with cow=10;cow_success=true} `Generated in
 assert_contract "private window forks copy-on-write without a wait"
   (before=`Return 100 && has "cow.make" events && not (has "peek" events) && not (has "await" events));
 (* Without the copy (no memory for it), the serialized fallback still saves
    and restores the window around the wait. *)
 let before,prior,after,events,_,_,_,_,_=capture {base with cow=10;maps=[]} `Generated in
 assert_contract "private window alone requires a wait" (before=`Sleep && after=`Return 100);
 assert_contract "private snapshot precedes release and restores in caller scope"
   (List.exists (fun (name,args,_,_) -> name="peek" && args=[0x10000;0x2000]) prior
    && not (has "poke" prior)
    && List.exists (fun (name,args,_,scope) ->
      name="poke" && args=[0x10000] && scope=Some 700) events);
 let start,_,_,events,_,_,_,_,_=capture {base with cow=3;cow_success=true;flags=R.clone_child_settid} `Generated in
 assert_contract "COW child TID uses the child's memory"
   (start=`Return 100 && not (has "write32" events)
    && List.exists (fun (name,args,_,_) ->
      name="write-child32" && args=[100;base.ctid;100]) events)
let ()=
 snapshot_sharing_contract ();
 snapshot_collision_contract ();
 snapshot_allocation_contract ();
 window_snapshot_contract ();
 private_window_contract ();
 reference_contracts();
 for bits=0 to 255 do
  for cow=0 to 9 do for wait=0 to 3 do
   List.iter(fun cow_success->List.iter(fun newsp->ignore(check{base with flags=flags bits;cow;wait;cow_success;newsp}))[0;0xabc0])[false;true]
  done done;
  List.iter(fun sp->List.iter(fun maps->ignore(check{base with flags=flags bits;sp;maps;cow=2}))map_cases)edges;
  for mode=0 to 15 do for wait=0 to 3 do
   ignore(check{base with flags=flags bits;mode;wait;cow=3;cow_success=(mode mod 2=0);fds=mode mod 4})
  done done;
  (* Every primitive prefix for all flag combinations; include a saved stack,
     delayed wait, successful COW and mutation of fields/IDs while in flight. *)
  List.iter(fun c->let (_,_,_,events,_,_,_,_,_)=check c in
   List.iteri(fun failure _->ignore(check ~failure c))events)
   [{base with flags=flags bits;wait=0;mode=10};{base with flags=flags bits;wait=1;mode=3};
    {base with flags=flags bits;cow=3;cow_success=true;wait=2;mode=1}]
 done;
 let rng=Random.State.make[|0x434c4f4e;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 12000 do
  let sp=word()in let maps=if Random.State.bool rng then [sp-17,43;word(),word()]else[word(),word();word(),word()]in
  ignore(check{flags=word();sp;maps;newsp=word();ptid=word();ctid=word();tls=word();cow=Random.State.int rng 10;
    cow_success=Random.State.bool rng;wait=Random.State.int rng 4;mode=Random.State.int rng 16;fds=Random.State.int rng 4})
 done;
 Printf.printf "PASS: %d clone/fork/vfork differential comparisons match original OCaml: all flag combinations, inheritance/defaults, descriptor identity, COW, stack/wrap, register/TID order, scoped delayed/rejected waits, mutation hooks and every primitive fault prefix.\n" !checked

let with_await await =
  { frozen_effects with
    waiter=(fun () -> failwith "standalone await must not allocate a waiter");
    await }

let[@inline never] borrowed_wait generated phase =
  let token = Weak.create 1 and saved_stack = Weak.create 1 in
  let observations = ref [] and writes = ref [] in
  let probe stage =
    Gc.full_major ();
    observations := (stage, Weak.check token 0, Weak.check saved_stack 0) :: !observations in
  let pending, wake = Real_lwt.task () in
  let await borrowed =
    probe "await provider";
    (match Weak.get token 0 with Some actual when actual == borrowed -> ()
     | _ -> failwith "clone changed the borrowed wait handle");
    match phase with `Ready -> Real_lwt.return_unit | `Wake | `Cancel -> pending in
  let poke address data =
    probe "restore";
    (match Weak.get saved_stack 0 with Some original when original == data -> ()
     | _ -> failwith "clone copied or pruned the captured stack bytes");
    writes := (address, data.[0], Real_lwt.get R.scope_key) :: !writes in
  let ops = { (with_await await) with poke } in
  let[@inline never] launch () =
    let borrowed = Bytes.create 1031 in
    let data = Bytes.to_string (Bytes.make 257 's') in
    Weak.set token 0 (Some borrowed);
    Weak.set saved_stack 0 (Some data);
    let initial = C.Clone_await (borrowed, C.Clone_poke (4096, data, C.Clone_done 31)) in
    if generated then C.perform (generated_effects ops) initial else Frozen.perform ops initial in
  let promise = Real_lwt.with_value R.scope_key (Some 33) launch in
  probe "entry returned";
  let mutate () =
    match Weak.get saved_stack 0 with
    | Some data -> Bytes.set (Bytes.unsafe_of_string data) 0 'w'
    | None -> failwith "sleeping clone lost captured stack bytes" in
  let expect state =
    match state, Real_lwt.state promise with
    | `Sleep, Real_lwt.Sleep
    | `Return, Real_lwt.Return 31
    | `Cancelled, Real_lwt.Fail Real_lwt.Canceled -> ()
    | _ -> failwith "clone wait changed its promise phase" in
  (match phase with
   | `Ready -> expect `Return
   | `Wake ->
     expect `Sleep;
     mutate ();
     Real_lwt.with_value R.scope_key (Some 72) (fun () -> Real_lwt.wakeup wake ());
     expect `Return
   | `Cancel ->
     expect `Sleep;
     Real_lwt.cancel promise;
     expect `Cancelled;
     (match Real_lwt.state pending with Real_lwt.Fail Real_lwt.Canceled -> ()
      | _ -> failwith "clone did not cancel the provider promise"));
  let expected = match phase with
    | `Ready -> [4096, 's', Some 33]
    | `Wake -> [4096, 'w', Some 33]
    | `Cancel -> [] in
  if !writes <> expected then failwith "clone restored stack bytes at the wrong time or context";
  probe "settled";
  List.rev !observations

let exact_exception_phases () =
  let error = Failure (Bytes.to_string (Bytes.of_string "clone primitive fault")) in
  let invoke generated ops =
    let initial = C.Clone_await ((), C.Clone_poke (1, "saved", C.Clone_done 0)) in
    if generated then C.perform (generated_effects ops) initial else Frozen.perform ops initial in
  List.iter (fun generated ->
    let failed_await = with_await (fun () -> raise error) in
    let threw =
      try ignore (invoke generated failed_await); false with actual -> actual == error in
    if not threw then failwith "await provider exception must throw synchronously";
    List.iter (fun ready ->
      let pending, wake = Real_lwt.task () in
      let ops = { (with_await (fun () -> if ready then Real_lwt.return_unit else pending))
        with poke=(fun _ _ -> raise error) } in
      let result = invoke generated ops in
      if not ready then begin
        if not (Real_lwt.is_sleeping result) then failwith "clone restore did not suspend";
        Real_lwt.wakeup wake ();
      end;
      match Real_lwt.state result with
      | Real_lwt.Fail actual when actual == error -> ()
      | _ -> failwith "clone restore changed exception identity or rejection phase"
    ) [false; true]
  ) [false; true]

let () =
  List.iter (fun phase ->
    let old = borrowed_wait false phase and actual = borrowed_wait true phase in
    if old <> actual then begin
      let display trace = String.concat ", " (List.map (fun (stage, token, data) ->
        Printf.sprintf "%s=%b/%b" stage token data) trace) in
      Printf.eprintf "Frozen clone %s\nGenerated clone %s\n" (display old) (display actual);
      failwith "clone waiter or stack Weak lifetime differs"
    end
  ) [`Ready; `Wake; `Cancel];
  exact_exception_phases ();
  print_endline "PASS: clone borrowed waiter/stack aliases and Weak phases, saved Lwt scope, cancellation and exact exceptions"

let () =
  let module O = Kernel_proc_layout.Layout in
  let module S = Kernel_process in
  let make id : O.proc =
    { process_state = S.initial id None (Stdlib.Hashtbl.create 4) (Stdlib.Hashtbl.create 4) } in
  let source = make 31 and target = make 32 in
  let args = [Bytes.to_string (Bytes.of_string "argv")] in
  let env = [Bytes.to_string (Bytes.of_string "ENV=borrowed")] in
  let original = source.process_state in
  let inherited =
    original |> fun state -> S.with_exe state "program" |> fun state ->
    S.with_cmdline state args |> fun state -> S.with_env state env |> fun state ->
    S.with_umask state 0o321 |> fun state -> S.with_brk_lo state 400 |> fun state ->
    S.with_brk state 500 |> fun state -> S.with_brk_hi state 600 in
  source.process_state <- inherited;
  let context = 7 in
  let stack = (91,0,8192) in
  let thread owner : O.thread =
    { tid = 121; proc = owner; ctx = context; clear_tid = 0; alive = true;
      sigmask = 17; altstack = stack; pending = []; interrupt = None } in
  let first = thread source and next = thread target in
  let called = ref None in
  let spawn = ref (fun _ -> assert false) in
  let effects = Kernel_clone_provider.make
    ((+) 10) (fun _ _ _ -> ()) (fun _ _ _ -> next) spawn
    (fun _ -> target) (fun _ _ _ -> assert false) (fun _ _ -> true) ( + ) in
  List.iter (effects.inherit_field source target)
    [C.Inherit_exe; C.Inherit_cmdline; C.Inherit_env; C.Inherit_umask;
     C.Inherit_brk_low; C.Inherit_brk; C.Inherit_brk_high];
  let copied = target.process_state in
  assert (copied.S.proc_exe = "program" && copied.proc_cmdline == args && copied.proc_env == env);
  assert (copied.proc_umask = 0o321 && copied.proc_brk_lo = 400 &&
    copied.proc_brk = 500 && copied.proc_brk_hi = 600 && copied.proc_pid = 32);
  first.sigmask <- 321;
  effects.copy_mask first next;
  effects.copy_altstack first next;
  assert (next.sigmask = 321 && next.altstack == first.altstack);
  assert (effects.parent first == source && effects.thread_id first = 121 &&
    effects.copy_context first = 17 && effects.stack_pointer first 5 = 12);
  spawn := (fun value -> called := Some value);
  effects.spawn next;
  assert (Option.get !called == next);
  let map = [1024,4096] in
  let parent_pages = Stdlib.Hashtbl.create 4 and pages = Stdlib.Hashtbl.create 4 in
  let memory = Kernel_memory.space_initial 16384 31 parent_pages in
  let high : O.hvm =
    { high_state = Kernel_memory.space_fork 16384 32 450 650 pages (Some memory) } in
  let guest = { Guest_layout.Layout.lo = 442; hi = 750; delta = 2;
    page = Fun.id; cow_lo = 450; cow_hi = 650 } in
  let with_cow = copied |> fun state -> S.with_space state 43 |> fun state ->
    S.with_gspace state (Some guest) |> fun state -> S.with_hvm state (Some high) |> fun state ->
    S.with_maps state map in
  target.process_state <- with_cow;
  let read = effects.cow_state target in
  assert (read.clone_has_high && read.clone_space = 43 &&
    read.clone_translation = Some (442,750) && read.clone_cow_low = 450 &&
    read.clone_cow_high = 650 && read.clone_borrowed_pages);
  assert (effects.maps target == map);
  Printf.printf "PASS: checked clone providers read and mutate the original process, thread, and COW storage.\n"
