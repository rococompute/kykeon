module Host_lwt = Lwt
module L=Kernel_lifecycle
module A=Kernel_lifecycle
module R=Ocaml_kernel_lifecycle_reference
module P=Kernel_process
open R
let effects={
 A.process=(fun p->{L.lifecycle_pid=p.process_state.P.proc_pid;lifecycle_ppid=p.process_state.P.proc_ppid;
  lifecycle_status=p.process_state.P.proc_status;lifecycle_vfork=p.process_state.P.proc_vfork_waiter});
 thread=(fun t->{L.lifecycle_alive=t.alive;lifecycle_clear_tid=t.clear_tid;lifecycle_owner=t.proc;
  lifecycle_mask=t.sigmask;lifecycle_pending=t.pending;lifecycle_interrupt=t.interrupt});
 threads=(fun p->p.process_state.P.proc_threads);write_threads=R.set_threads;
 alive=R.set_alive;pending=R.set_pending;interrupt=(fun f->f());
 translate=R.Guest.tr;waiters=(fun a->R.Hashtbl.find_opt R.futexes a);
 futex_remove=(fun a->R.Hashtbl.remove R.futexes a);futex_store=(fun a values->R.Hashtbl.replace R.futexes a values);
 wake=(fun w->R.Lwt.wakeup_later w());write32=R.Guest.set_u32;
 clear_vfork=(fun p->R.set_vfork_waiter p None);
 with_translation=(fun p f->R.Guest.with_space p.process_state.P.proc_gspace f);
 status=(fun p status->R.set_status p(Some status));
 close_descriptors=(fun p->R.Hashtbl.iter(fun _ f->R.obj_close f.obj)p.process_state.P.proc_fds);
 reset_descriptors=(fun p->R.Hashtbl.reset p.process_state.P.proc_fds);
 release_maps=R.release_all;leave_images=R.leave_fixed;drop_space=R.drop_space;
 processes=(fun f->R.Hashtbl.iter(fun _ p->f p)R.procs);parent=R.set_ppid;
 init_pid=(fun()-> !(R.init_pid));init_exit=(fun status->R.Lwt.wakeup_later R.init_exit_u status);
 find_process=(fun pid->R.Hashtbl.find_opt R.procs pid);
 sigaction=(fun p signo->R.Hashtbl.find_opt p.process_state.P.proc_sigact signo);notify=R.notify
}
let checked=ref 0
let same label expected actual=incr checked;if expected<>actual then begin
 Printf.eprintf "Lifecycle mismatch %s #%d\n" label !checked;
 let dump(result,events,_,_,_,_)=Printf.eprintf "result=%s\n"(match result with Ok n->string_of_int n|Error m->m);
  List.iter(fun(name,values,space)->Printf.eprintf "%s [%s] space=%s\n"name(String.concat ","(List.map string_of_int values))(match space with None->"none"|Some n->string_of_int n))events in
 dump expected;dump actual;failwith "lifecycle policy differs"end
let make_proc pid parent status=
 let p={R.process_state=P.initial pid None(Stdlib.Hashtbl.create 8)(Stdlib.Hashtbl.create 8)}in
 let s=P.with_ppid p.process_state parent in
 let s=P.with_status s status in let s=P.with_gspace s(Some(pid*100))in
 let s=P.with_maps s[pid,4096]in let s=P.with_fixed s[pid]in
 let s=P.with_hvm s(Some())in let s=P.with_owned_space s(Some((pid,100),4096))in
 p.process_state<-P.with_space s(pid*10);p
let make_thread p tid alive clear mask pending interrupt=
 let t={R.tid;proc=p;clear_tid=clear;alive;sigmask=mask;pending;interrupt=None}in
 if interrupt then t.interrupt<-Some(fun()->R.emit "interrupt" [tid]);t
let snapshot p=
 let s=p.process_state in
 let fds=Stdlib.Hashtbl.fold(fun n f acc->(n,f.obj)::acc)s.P.proc_fds[]|>List.sort compare in
 s.proc_pid,s.proc_ppid,s.proc_status,Option.map(fun w->w.R.wid)s.proc_vfork_waiter,
 List.map(fun t->t.tid)s.proc_threads,fds,s.proc_maps,s.proc_fixed,s.proc_space,s.proc_gspace,s.proc_hvm,s.proc_owned_space
let thread_snapshot t=t.tid,t.proc.process_state.P.proc_pid,t.alive,t.clear_tid,t.sigmask,t.pending,Option.is_some t.interrupt
let waiter id={R.wid=id;deliver=(fun()->())}
let capture ?failure kind status handler parent_status mask pending clear vfork init mode limit original=
 Stdlib.Hashtbl.clear R.procs;Stdlib.Hashtbl.clear R.futexes;
 let p=make_proc 2 1 status and parent=make_proc 1 0 parent_status and child=make_proc 3 2 None in
 let dead=make_proc 4 2(Some 19)in
 let t=make_thread p 20(kind land 1=0)clear 0[]false in
 let other=make_thread p (if kind land 2=0 then 21 else 20) true 0 0[]false in
 let a=make_thread parent 10 true 0 mask pending true and b=make_thread parent 11 true 0(mask lxor 65536)[]true in
 p.process_state<-P.with_threads p.process_state[t;other;t];
 parent.process_state<-P.with_threads parent.process_state(if kind land 2=0 then[a;b]else[]);
 List.iter(fun pr->Stdlib.Hashtbl.replace R.procs pr.process_state.P.proc_pid pr)[p;child;dead];
 if kind land 4=0 then Stdlib.Hashtbl.replace R.procs 1 parent;
 Option.iter(fun data->Stdlib.Hashtbl.replace parent.process_state.P.proc_sigact 17 data)handler;
 if vfork then p.process_state<-P.with_vfork_waiter p.process_state(Some(waiter 88));
 List.iter(fun(n,obj)->Stdlib.Hashtbl.replace p.process_state.P.proc_fds n{R.obj})[0,91;1,92;2,91];
 let last=waiter 31 in
 let waits=[other,(if kind land 4=0 then waiter 33 else last);t,waiter 32;other,last]in
 List.iter(fun address->Stdlib.Hashtbl.replace R.futexes address waits)[clear+200;clear+700;700;0];
 R.events:=[];R.failure:=failure;R.index:=0;R.woken:=[];R.closed:=[];R.translation:=Some 700;R.init_pid:=init;
 R.after_write:=(if mode=1 then(fun()->t.clear_tid<-0)else if mode=2 then(fun()->t.proc<-child)else(fun()->()));
 R.after_pending:=(if mode=3 then(fun()->a.sigmask<-a.sigmask lor 65536;b.sigmask<-b.sigmask lor 65536)
  else if mode=4 then(fun()->a.interrupt<-None;b.interrupt<-None)else(fun()->()));
 R.after_wake:=(if mode=5 then(fun()->p.process_state<-P.with_vfork_waiter p.process_state None)else(fun()->()));
 let run()=match kind lsr 3 with
 |0->if original then(R.proc_exit p 37;0)else(A.perform effects(L.process_exit(==)p 37);0)
 |1->if original then(R.thread_exit t;0)else(A.perform effects(L.thread_exit(==)t(L.Lifecycle_done()));0)
 |2->if original then(R.release_vfork p;0)else(A.perform effects(L.release_vfork p(L.Lifecycle_done()));0)
 |_->if original then R.futex_wake clear limit else A.perform effects(L.futex_wake clear limit(fun n->L.Lifecycle_done n))
 in
 let result=try Ok(run())with R.Fault->Error "fault"|Failure m->Error m in
 let processes=List.map snapshot[p;parent;child;dead]in
 let threads=List.map thread_snapshot[t;other;a;b]in
 let futexes=Stdlib.Hashtbl.fold(fun address waits acc->(address,List.map(fun(t,w)->t.tid,w.R.wid)waits)::acc)R.futexes[]|>List.sort compare in
 let state=processes,threads,futexes,!(R.closed),!(R.woken)in
 result,List.rev !(R.events),state,!(R.translation),!(R.init_pid),!(R.index)
let check ?failure kind status handler parent_status mask pending clear vfork init mode limit=
 let capture original=capture ?failure kind status handler parent_status mask pending clear vfork init mode limit original in
 same(Printf.sprintf "kind=%d clear=%d mode=%d"kind clear mode)(capture true)(capture false)
let handler word=let b=Bytes.make 8 '\000'in Bytes.set_int64_le b 0 word;Bytes.to_string b
let ()=
 for lo=0 to 255 do for hi=0 to 255 do
  let text=Bytes.make 8 '\000'in Bytes.set text 0(Char.chr lo);Bytes.set text 7(Char.chr hi);
  let data=Bytes.to_string text in
  incr checked;if L.sigchld_handled(Some data)<>(Int64.compare(String.get_int64_le data 0)1L>0)then failwith "SIGCHLD handler signed comparison differs"
 done done;
 let handlers=[None;Some "";Some "short";Some(handler 0L);Some(handler 1L);Some(handler 2L);Some(handler Int64.min_int);Some(handler Int64.max_int)]in
 List.iter(fun kind->List.iter(fun status->List.iter(fun h->List.iter(fun parent_status->List.iter(fun mask->
  List.iter(fun clear->List.iter(fun vfork->List.iter(fun mode->
    check kind status h parent_status mask[17;9]clear vfork 1 mode 2;
    check kind status h parent_status mask[]clear vfork 2 mode 0;
    List.iter(fun failure->check ~failure kind status h parent_status mask[]clear vfork 1 mode 2)[0;1;2;3;4;5;7;9;12;15;20;25;30]
  )[0;1;2;3;4;5])[false;true])[0;4096]) [0;65536]) [None;Some 0]) handlers) [None;Some 0]) [0;1;2;4;8;16;24];
 let rng=Random.State.make[|0x4c494645;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do
  let kind=Random.State.int rng 32 and value=word()in
  let data=Some(String.init(Random.State.int rng 36)(fun _->Char.chr(Random.State.int rng 256)))in
  let h=Option.get data in incr checked;
  let old=String.length h>=8 && Int64.compare(String.get_int64_le h 0)1L>0 in
  if L.sigchld_handled data<>old then failwith "random SIGCHLD handler differs";
  check kind(if Random.State.int rng 4=0 then Some value else None)data None(word())[]value(Random.State.bool rng)
    (Random.State.int rng 5)(Random.State.int rng 6)(word())
 done;
 let p=make_proc 2 1 None in
 let dead=make_thread p 1 false 0 0[]false in
 let threads=List.init 250000(fun _->dead)in
 R.failure:=None;R.events:=[];
 List.iter R.thread_exit threads;
 let expected= !(R.events)in
 A.perform effects(L.exit_threads(==)threads);
 incr checked;if !(R.events)<>expected then failwith "large thread cleanup differs";
 Printf.printf "PASS: %d lifecycle/futex/handler comparisons match original OCaml, including translated cleanup, wake order, reparenting, SIGCHLD masking, state changes and fault prefixes.\n" !checked

let frozen_effects (effects : (_, _, _, _) L.effects) = {
  Kernel_lifecycle_adapter.process = effects.process;
  thread = effects.thread;
  threads = effects.threads;
  set_threads = effects.write_threads;
  alive = effects.alive;
  pending = effects.pending;
  interrupt = effects.interrupt;
  translate = effects.translate;
  waiters = effects.waiters;
  futex_remove = effects.futex_remove;
  futex_store = effects.futex_store;
  wake = effects.wake;
  write32 = effects.write32;
  clear_vfork = effects.clear_vfork;
  with_translation = effects.with_translation;
  status = effects.status;
  close_descriptors = effects.close_descriptors;
  reset_descriptors = effects.reset_descriptors;
  release_maps = effects.release_maps;
  leave_images = effects.leave_images;
  drop_space = effects.drop_space;
  processes = effects.processes;
  parent = effects.parent;
  init_pid = effects.init_pid;
  init_exit = effects.init_exit;
  find_process = effects.find_process;
  sigaction = effects.sigaction;
  notify = effects.notify
}

let () =
  let run frozen fail_inside =
    let process = make_proc 8 0 None in
    let borrowed = Bytes.to_string (Bytes.make 8192 'l') in
    let reason = Failure "nested lifecycle call" in
    let events = ref [] in
    let note event = events := event :: !events in
    let effects = { effects with
      L.with_translation = (fun owner body ->
        if owner != process then failwith "changed scoped process identity";
        note "enter";
        Fun.protect body ~finally:(fun () -> note "restore"));
      processes = (fun callback -> note "iterate"; callback process; callback process; note "end");
      notify = (fun () -> note "notify"; if fail_inside then raise reason);
    } in
    let inside = L.Lifecycle_processes ((fun owner ->
      if owner != process then failwith "changed iteration process identity";
      L.Lifecycle_notify (L.Lifecycle_done ())), L.Lifecycle_done ()) in
    let next = L.Lifecycle_init_pid (fun _ -> note "outside"; L.Lifecycle_done borrowed) in
    let plan = L.Lifecycle_with_translation (process, inside, next) in
    let outcome =
      try
        let result = if frozen then Kernel_lifecycle_adapter.perform (frozen_effects effects) plan
          else L.perform effects plan in
        if result != borrowed then failwith "changed lifecycle result identity";
        true
      with thrown when thrown == reason -> false
    in
    outcome, List.rev !events
  in
  List.iter (fun fail_inside ->
    let expected = run true fail_inside in
    if run false fail_inside <> expected then failwith "frozen lifecycle scope differs"
  ) [false; true];
  print_endline "PASS: exact frozen lifecycle translation/iteration scopes, result aliases and exception identity matched."

let () =
  let module O = Kernel_proc_layout.Layout in
  let module S = Kernel_process in
  let module Hashtbl = Stdlib.Hashtbl in
  let descriptors = Hashtbl.create 4 and signals = Hashtbl.create 4 in
  let process : O.proc = { process_state = S.initial 11 None descriptors signals } in
  let thread : O.thread =
    { tid = 12; proc = process; ctx = 0; alive = true; clear_tid = 13;
      sigmask = 14; altstack = (0,2,0); pending = [15]; interrupt = None } in
  let futexes = Hashtbl.create 4 and procs = Hashtbl.create 4 in
  let _, init_waiter = Host_lwt.wait () and _, waiter = Host_lwt.wait () in
  let init_pid = ref 1 and seen = ref [] in
  let effects =
    Kernel_lifecycle_provider.make futexes procs init_waiter init_pid
      (fun address -> address + 9) (fun _ callback -> callback ())
      (fun obj -> seen := obj :: !seen)
      ignore ignore ignore (fun () -> ()) in
  Hashtbl.add procs 11 process;
  assert (Option.get (effects.find_process 11) == process);
  let pending = [17; 18] and threads = [thread] in
  effects.pending thread pending;
  effects.alive thread false;
  effects.write_threads process threads;
  assert ((effects.thread thread).lifecycle_pending == pending);
  assert (not (effects.thread thread).lifecycle_alive);
  assert ((effects.thread thread).lifecycle_owner == process);
  assert (effects.threads process == threads);
  effects.parent process 19;
  effects.status process 20;
  let snapshot = effects.process process in
  assert (snapshot.lifecycle_pid = 11 && snapshot.lifecycle_ppid = 19 &&
    snapshot.lifecycle_status = Some 20);
  process.process_state <- S.with_vfork_waiter process.process_state (Some waiter);
  assert (Option.get (effects.process process).lifecycle_vfork == waiter);
  effects.clear_vfork process;
  assert ((effects.process process).lifecycle_vfork = None);
  let entries = [thread, waiter] in
  effects.futex_store 31 entries;
  assert (Option.get (effects.waiters 31) == entries);
  effects.futex_remove 31;
  assert (effects.waiters 31 = None);
  let object_ : Kernel_objects.Layout.obj =
    { k = Null; fl = 0; pos = 0; refs = 1; opath = "" } in
  Hashtbl.add descriptors 8 { Kernel_objects.Layout.obj = object_; cloexec = false };
  effects.close_descriptors process;
  assert (List.hd !seen == object_ && Hashtbl.mem descriptors 8);
  effects.reset_descriptors process;
  assert (Hashtbl.length descriptors = 0);
  let action = Bytes.to_string (Bytes.of_string "signal") in
  Hashtbl.add signals 4 action;
  assert (Option.get (effects.sigaction process 4) == action);
  init_pid := 122;
  assert (effects.init_pid () = 122 && effects.translate 5 = 14);
  Printf.printf "PASS: actual lifecycle fields borrow live process, wait queue, fd and signal storage.\n"

(* An indefinitely blocked futex must release its wait when its process exits.
   Otherwise the next owner of the address can wake the dead thread instead. *)
let () =
  let process = make_proc 8 0 None in
  let thread = make_thread process 12 true 0 0 [] false in
  let interruptions = ref 0 in
  thread.interrupt <- Some (fun () ->
    assert (not thread.alive);
    incr interruptions);
  process.process_state <- P.with_threads process.process_state [thread];
  A.perform effects (L.thread_exit (==) thread (L.Lifecycle_done ()));
  A.perform effects (L.thread_exit (==) thread (L.Lifecycle_done ()));
  assert (!interruptions = 1);
  assert (process.process_state.P.proc_threads = [])
