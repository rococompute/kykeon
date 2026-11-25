module F=Kernel_lifecycle_root_frozen
module S=Kernel_lifecycle_root_production
open Kernel_proc_layout.Layout
open Kernel_objects.Layout
let require name value=if not value then failwith name
module type Root=sig
 val futexes:(int,(thread*unit Lwt.u)list)Hashtbl.t
 val lifecycle_effects:(proc,thread,unit Lwt.u,unit->unit)Kernel_lifecycle.effects
 val futex_wake:int->int->int
 val thread_exit:thread->unit
 val release_vfork:proc->unit
 val proc_exit:proc->int->unit
 val creation_stack:int*int*int
 val new_proc:?parent:proc->unit->proc
 val new_thread:?tid:int->proc->int->thread
 val equality_ids:unit->Obj.t list
 val constructor_ids:unit->Obj.t list
 val equality_semantics:thread->thread->unit
 val procs:(int,proc)Hashtbl.t
 val next_pid:int ref
end
let initialize before failure=
 if before then begin F.stages:=[];F.failure:=failure;
  try let module V=F.Build()in Ok(module V:Root),List.rev !F.stages
  with error->if error!=F.fault then Printf.eprintf "original init error: %s\n%!"(Printexc.to_string error);require "original initialization exact fault"(error==F.fault);Error(),List.rev !F.stages
 end else begin S.stages:=[];S.failure:=failure;
  try let module V=S.Build()in Ok(module V:Root),List.rev !S.stages
  with error->if error!=S.fault then Printf.eprintf "Source init error: %s\n%!"(Printexc.to_string error);require "Source initialization exact fault"(error==S.fault);Error(),List.rev !S.stages
 end
let process()={process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)}
let thread p tid={tid;proc=p;ctx=0;clear_tid=0;alive=true;sigmask=0;altstack=(0,2,0);pending=[];interrupt=None}
let ()=
 let sequence=["futexes";"lifecycle";"wake-prepare";"thread-prepare";"vfork-prepare";"exit-prepare";"creation-effects";"operations"]in
 List.iter(fun failure->let a,old=initialize true failure and b,current=initialize false failure in
  require "initialization/fault prefix parity"(old=current&&Result.is_ok a=Result.is_ok b);
  if failure=None then require "original initialization stages"(old=sequence))(None::List.map Option.some sequence);
 let a,_=initialize true None and b,_=initialize false None in
 let module Old=(val Result.get_ok a:Root)in let module Current=(val Result.get_ok b:Root)in
 let a2,_=initialize true None and b2,_=initialize false None in
 let module Old2=(val Result.get_ok a2:Root)in let module Current2=(val Result.get_ok b2:Root)in
 require "fresh futex registries"(Old.futexes!=Old2.futexes&&Current.futexes!=Current2.futexes);
 let matrix xs=List.map(fun a->List.map((==)a)xs)xs in
 require "equality callback sharing and creation"(matrix(Old.equality_ids()@Old2.equality_ids())=matrix(Current.equality_ids()@Current2.equality_ids()));
 require "constructor callback sharing and creation"(matrix(Old.constructor_ids()@Old2.constructor_ids())=matrix(Current.constructor_ids()@Current2.constructor_ids()));
 let p=process()in let th=thread p 73 in let copy={th with tid=th.tid}in
 Old.equality_semantics th copy;Current.equality_semantics th copy;
 let snapshot p=let s=p.process_state in
  s.Kernel_process.proc_pid,s.proc_ppid,s.proc_cwd,s.proc_status,List.map(fun th->th.tid,th.alive,th.ctx,th.altstack)s.proc_threads,
  Hashtbl.length s.proc_fds,Hashtbl.length s.proc_sigact in
 let creation before(module V:Root) failure=
  let events,ordinal,fail=if before then F.events,F.ordinal,F.fail_at else S.events,S.ordinal,S.fail_at in
  events:=[];ordinal:=0;fail:=failure;V.next_pid:=10;Hashtbl.clear V.procs;
  let parent=process()in parent.process_state<-Kernel_process.with_cwd parent.process_state "/parent";
  let values=ref[]in
  let run()=
   let child=V.new_proc ~parent()in values:=child :: !values;
   require "creation publishes exact process"(Hashtbl.find V.procs child.process_state.proc_pid==child);
   require "parent cwd snapshot"(child.process_state.proc_cwd="/parent");
   let th=V.new_thread ~tid:97 child 123 in
   require "explicit thread identity/owner/context/stack"(th.tid=97&&th.proc==child&&th.ctx=123&&th.altstack==V.creation_stack);
   let th2=V.new_thread child 127 in
   require "allocated thread inserted exactly"(List.exists((==)th2)child.process_state.proc_threads&&th2.proc==child);
   let orphan=V.new_proc()in values:=orphan :: !values in
  let result=try
   (if before then Lwt.with_value F.context(Some "caller")run else Lwt.with_value S.context(Some "caller")run);true
   with error->require "exact creation fault"(error==(if before then F.fault else S.fault));false in
  fail:=None;
  result,List.rev !events,!(V.next_pid),List.map snapshot !values,
  List.sort compare(Hashtbl.fold(fun key p rest->(key,snapshot p)::rest)V.procs[])in
 let _,events,_,_,_=creation true(module Old)None in
 let compare at=require "creation state/table order/fault prefix parity"(creation true(module Old)at=creation false(module Current)at)in
 compare None;List.iter(fun n->compare(Some n))(List.init(List.length events+1)Fun.id);
 let wake(module V:Root)=
  Hashtbl.clear V.futexes;
  let p=process()in let th=thread p 73 in
  let promise,wake=Lwt.wait()in Hashtbl.add V.futexes 8192[th,wake];
  require "exact futex wake count"(V.futex_wake 4096 1=1);
  require "original waiter awakened"(Lwt.state promise=Lwt.Return());
  require "futex waiters removed"(not(Hashtbl.mem V.futexes 8192));
  let promise,wake=Lwt.wait()in p.process_state<-Kernel_process.with_vfork_waiter p.process_state(Some wake);
  V.release_vfork p;require "vfork waiter cleared and awakened"(p.process_state.proc_vfork_waiter=None&&Lwt.state promise=Lwt.Return());
  p.process_state<-Kernel_process.with_threads p.process_state[th];
  V.thread_exit th;require "actual thread exit publishes liveness"(not th.alive&&p.process_state.proc_threads=[])
 in wake(module Old);wake(module Current);
 let exit_case before(module V:Root) failure=
  let events,index,fail=if before then F.events,F.ordinal,F.fail_at else S.events,S.ordinal,S.fail_at in
  events:=[];index:=0;fail:=failure;Hashtbl.clear V.procs;
  let p=process()and child=process()in
  let a=thread p 73 and b=thread p 79 in
  p.process_state<-Kernel_process.with_threads p.process_state[a;b;a];
  child.process_state<-Kernel_process.with_ppid child.process_state 71;
  Hashtbl.replace V.procs 71 p;Hashtbl.replace V.procs 83 child;
  let obj={k=Null;fl=0;pos=91;refs=2;opath=""}in
  Hashtbl.replace p.process_state.proc_fds 0{obj;cloexec=false};
  Hashtbl.replace p.process_state.proc_fds 1{obj;cloexec=true};
  let run()=V.proc_exit p 37 in
  let result=try(if before then Lwt.with_value F.context(Some "caller")run else Lwt.with_value S.context(Some "caller")run);true
   with error->require "process exit exact primitive fault"(error==(if before then F.fault else S.fault));false in
  fail:=None;
  if failure=None then require "process exit publishes complete state"(p.process_state.proc_status=Some 37&&not a.alive&&not b.alive&&p.process_state.proc_threads=[]&&Hashtbl.length p.process_state.proc_fds=0&&obj.refs=0&&child.process_state.proc_ppid=1);
  result,List.rev !events,snapshot p,child.process_state.proc_ppid,obj.refs in
 let _,events,_,_,_=exit_case true(module Old)None in
 let compare at=require "process exit state/fault prefixes and callback context parity"(exit_case true(module Old)at=exit_case false(module Current)at)in
 compare None;List.iter(fun n->compare(Some n))(List.init(List.length events+1)Fun.id);
 let parent_lifetime before(module V:Root) failure=
  Hashtbl.clear V.procs;
  let weak=Weak.create 1 and seen=ref[]in
  let hook,fail,index=if before then F.observe,F.fail_at,F.ordinal else S.observe,S.fail_at,S.ordinal in
  fail:=failure;index:=0;
  hook:=(fun name->Gc.full_major();seen:=(name,Weak.check weak 0) :: !seen);
  let[@inline never] prepare()=let p=process()in Weak.set weak 0(Some p);V.new_proc ~parent:p in
  let partial=ref(Some(prepare()))in
  Gc.full_major();require "partially applied creation retains parent"(Weak.check weak 0);
  let[@inline never] invoke()=let call=Option.get !partial in partial:=None;
   try Some(call())with error->require "creation lifetime exact fault"(error==(if before then F.fault else S.fault));None in
  let result=invoke()in hook:=(fun _->());fail:=None;
  Gc.full_major();Gc.full_major();require "consumed creation parent released"(not(Weak.check weak 0));
  ignore(Sys.opaque_identity result);List.rev !seen in
 List.iter(fun failure->require "creation parent primitive-time Weak phases"(parent_lifetime true(module Old)failure=parent_lifetime false(module Current)failure))[None;Some 0;Some 1;Some 2;Some 3;Some 4];
 let measure call=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do call()done;Gc.allocated_bytes()-.before in
 let compare name old current=let a=measure old and b=measure current in Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" allocation parity")(a=b)in
 compare "empty futex wake"(fun()->ignore(Sys.opaque_identity(Old.futex_wake 4096 0)))(fun()->ignore(Sys.opaque_identity(Current.futex_wake 4096 0)));
 let p=process()in
 compare "empty vfork release"(fun()->Old.release_vfork p)(fun()->Current.release_vfork p);
 let reset_creation before(module V:Root)=
  Hashtbl.reset V.procs;V.next_pid:=1024;
  if before then F.events:=[]else S.events:=[]in
 reset_creation true(module Old);let a=measure(fun()->ignore(Sys.opaque_identity(Old.new_proc())))in
 reset_creation false(module Current);let b=measure(fun()->ignore(Sys.opaque_identity(Current.new_proc())))in
 Printf.printf "new process allocation %.0f/%.0f B\n%!"a b;require "new process allocation parity"(a=b);
 p.process_state<-Kernel_process.with_threads p.process_state[];
 let a=measure(fun()->ignore(Sys.opaque_identity(Old.new_thread ~tid:97 p 123)))in
 p.process_state<-Kernel_process.with_threads p.process_state[];
 let b=measure(fun()->ignore(Sys.opaque_identity(Current.new_thread ~tid:97 p 123)))in
 Printf.printf "new thread allocation %.0f/%.0f B\n%!"a b;require "new thread allocation parity"(a=b);
 print_endline "PASS: actual lifecycle/creation root initialization and faults, borrowed aliases, physical equality and constructor sharing, labelled creation/state/table order, real waiters/thread exit and allocation."
