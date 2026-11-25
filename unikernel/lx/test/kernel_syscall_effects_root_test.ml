module F=Kernel_syscall_effects_root_frozen
module S=Kernel_syscall_effects_root_production
open Kernel_proc_layout.Layout
open Kernel_objects.Layout
let require name value=if not value then failwith name
let initialize before failure=
 let events,fail=if before then F.stages,F.failure else S.stages,S.failure in
 events:=[];fail:=failure;
 let result=try
  (if before then let module V=F.Build()in ignore(V.nsys)
   else let module V=S.Build()in ignore(V.nsys));true
 with error->if error!=(if before then F.fault else S.fault)then raise error;false in
 fail:=None;result,List.rev !events
let ()=
 let expected=["events";"signal-thread";"signal";"addresses";"log-dns";"log-connect_failed";"log-connect";"log-denied";"network";"process";"suspend";"signal-calls";"unsupported";"futex";"system";"log-path";"log-unsupported"]in
 let old=initialize true None and current=initialize false None in
 Printf.printf "Original initialization: %s\nSource initialization: %s\n%!"(String.concat ","(snd old))(String.concat ","(snd current));
 require "original initialization stage sensitivity"(snd old=expected);
 require "complete initialization construction order"(old=current);
 List.iter(fun failure->require "injected initialization fault prefix and exact identity"(initialize true(Some failure)=initialize false(Some failure)))expected;
 print_endline "PASS: syscall effect root complete construction/partial/failure phases and borrowed primitive/output identities."
module type Root=sig
 val memory:bytes
 val logs:string list ref
 val trace:bool ref
 val procs:(int,proc)Hashtbl.t
 val futexes:(int,(thread*unit Lwt.u)list)Hashtbl.t
 val nsys:(int,unit)Hashtbl.t
 val system_effects:thread->(int->int)->float Kernel_system.operations
 val futex_effects:(int->int)->(thread,unit Lwt.u)Kernel_wait.futex_operations
 val events_effects:Kernel_event_providers.effects_factory
 val process_call_effects:Kernel_process_live.effects_factory
 val signal_call_effects:(int->int)->(proc,thread,unit->unit)Kernel_signal_calls.effects
 val read_sockaddr:int->(string*int)option
 val write_sockaddr:int->int->int->string->int->unit
 val syscall_path_log:proc->thread->int->string->unit
 val syscall_unsupported_log:proc->int->unit
 val deliver:thread->int->int->int->bool
 val sigreturn:thread->unit
 val deliver_pending:thread->unit
 val network_probe:thread->(int->int)->proc->int*bool*bool*bool*bool
 val network_read:thread->(int->int)->obj->int->int->int Lwt.t
 val network_write:thread->(int->int)->obj->string->int Lwt.t
 val assertion_ids:unit->Obj.t list
 val invalids:(unit->unit)list ref
end
module O=F.Build()
module N=S.Build()
let ()=ignore(module O:Root);ignore(module N:Root)
let process()={process_state=Kernel_process.initial 71 None(Hashtbl.create 4)(Hashtbl.create 4)}
let thread p tid={tid;proc=p;ctx=0;clear_tid=0;alive=true;sigmask=0;altstack=(0,2,0);pending=[];interrupt=None}
let table_matrix values=List.map(fun a->List.map((==)a)values)values
let ()=
 require "fresh unsupported dictionaries"(O.nsys!=N.nsys);
 let module O2=F.Build()in let module N2=S.Build()in
 require "unsupported registry fresh across setups"(O.nsys!=O2.nsys&&N.nsys!=N2.nsys);
 require "assertion callback sharing across setups"(table_matrix(O.assertion_ids()@O2.assertion_ids())=table_matrix(N.assertion_ids()@N2.assertion_ids()));
 let assertions invalids=List.map(fun f->try f();failwith "assertion returned"with Assert_failure where->where)!invalids in
 require "original network assertion location"(assertions O.invalids=[("kernel.ml",7457,47)]);
 require "network assertion location unchanged"(assertions O.invalids=assertions N.invalids)
let reset before(module V:Root)=
 let events,ordinal,fail,observe=if before then F.leaf_events,F.ordinal,F.fail_at,F.observe else S.leaf_events,S.ordinal,S.fail_at,S.observe in
 events:=[];ordinal:=0;fail:=None;observe:=(fun _->());Bytes.fill V.memory 0(Bytes.length V.memory)'\000';V.logs:=[];
 events,ordinal,fail
let classify before error=
 if error==(if before then F.fault else S.fault)then "injected"else Printexc.to_string error
let capture before call=
 try let promise=call()in match Lwt.state promise with
 |Lwt.Return value->`Return value
 |Lwt.Fail error->`Fail(classify before error)
 |Lwt.Sleep->(try `Later(Lwt_main.run promise)with error->`Later_fail(classify before error))
 with error->`Raise(classify before error)
let run_system before(module V:Root) action values failure=
 let events,ordinal,fail=reset before(module V)in fail:=failure;
 let p=process()in let th=thread p 73 in
 let arg i=(if before then F.leaf else S.leaf)"argument"[i];values.(i)in
 let key=if before then F.context else S.context in
 let answer=Lwt.with_value key(Some "caller")(fun()->capture before(fun()->Kernel_system.run(V.system_effects th arg)action))in
 fail:=None;answer,List.rev !events,Bytes.to_string V.memory,List.rev !(V.logs),!ordinal
let ()=
 let args=[|1;256;512;1024;2048;4096|]in
 let actions=[Kernel_system.clock_gettime();Kernel_system.clock_getres();Kernel_system.gettimeofday();Kernel_system.nanosleep();Kernel_system.clock_nanosleep();Kernel_system.affinity();Kernel_system.uname();Kernel_system.getlimit true;Kernel_system.getusage();Kernel_system.times();Kernel_system.sysinfo();Kernel_system.getrandom();Kernel_system.yield()]in
 List.iter(fun action->
  let old=run_system true(module O)action args None and current=run_system false(module N)action args None in
  require "system result, invocation/promise phases, effects and context"(old=current);
  let _,_,_,_,count=old in
  for at=0 to count-1 do require "system injected failure prefix and state"
   (run_system true(module O)action args(Some at)=run_system false(module N)action args(Some at))done
 )actions;
 print_endline "PASS: actual system services cover clock/time/sleep/info/random/yield, every primitive fault, partial memory state and Lwt context."
let ()=
 let check before(module V:Root)=
  let _,_,_=reset before(module V)in
  let owner=process()in let th=thread owner 83 and other=thread owner 83 in
  let arguments=Array.get[|17;0;0;0;0;0|]in
  let e=V.futex_effects arguments in
  require "futex borrowed argument function"(e.Kernel_wait.arg==arguments);
  require "futex physical thread equality"(e.same_thread th th&&not(e.same_thread th other));
  let promise,wakeup=e.new_wait()in let borrowed=[th,wakeup]in
  e.store 4096 borrowed;require "futex mutable table borrowed"(Hashtbl.find V.futexes 4096==borrowed);
  require "futex lookup list identity"(match e.lookup 4096 with Some value->value==borrowed|None->false);
  let interrupt()=()in e.set_interrupt th(Some interrupt);require "futex interrupt callback borrowed"(match th.interrupt with Some v->v==interrupt|None->false);
  require "futex direct settled promise"(Lwt.state(e.immediate 23)=Lwt.Return 23);
  let mapped=e.map_unit(fun()->29)promise in e.wake_later wakeup();ignore(Lwt_main.run mapped);
  e.remove 4096;require "futex remove live table"(not(Hashtbl.mem V.futexes 4096));
  let result=V.network_probe th arguments owner in
  let obj= {k=Null;fl=2;pos=0;refs=1;opath=""}in
  let read=V.network_read th arguments obj 4096 37 and write=V.network_write th arguments obj "payload"in
  result,Lwt_main.run read,Lwt_main.run write in
 require "futex storage, callback/wakeup identity and network owner/native IO"(check true(module O)=check false(module N));
 print_endline "PASS: actual futex storage/equality/interrupt/promises and network owner/read/write wiring."
let ()=
 let check before(module V:Root)=
  let events,_,_=reset before(module V)in
  let owner=process()in Hashtbl.replace V.procs 71 owner;
  let th=thread owner 83 in let args i=if i=0 then 256 else if i=1 then 8 else 0 in
  let event_ops=V.events_effects ~arg:args ()in
  require "event factory borrows argument function"(event_ops.Kernel_events.NativeBindings.arg==args);
  let obj=event_ops.make 4 Null in let fd=event_ops.install owner obj true in
  require "event make preserves flags/default path"(obj.fl=4&&obj.opath="");
  require "event install live fd and cloexec"(match Hashtbl.find_opt(Kernel_process.read_fds owner.process_state)fd with Some entry->entry.obj==obj&&entry.cloexec|None->false);
  require "event object lookup borrowed"(match event_ops.fd owner fd with Some value->value==obj|None->false);
  let process_ops=V.process_call_effects ~arg:args ~path:(fun _->"/path")in
  let getpid=Lwt_main.run(Kernel_process_calls.native_run process_ops Kernel_process_calls.Call_getpid th owner)
  and gettid=Lwt_main.run(Kernel_process_calls.native_run process_ops Kernel_process_calls.Call_gettid th owner)in
  let signal_ops=V.signal_call_effects args in
  th.pending<-[2;3];
  let pending=Lwt_main.run(Kernel_signal_calls.perform signal_ops(Kernel_signal_calls.sys_sigpending()))in
  th.pending<-[];
  V.write_sockaddr 2 1024 2048 "192.0.2.1" 443;
  let read=V.read_sockaddr 1024 in
  V.syscall_path_log owner th 71 "/path";V.syscall_unsupported_log owner 1234;
  getpid,gettid,pending,read,List.rev !events,Bytes.to_string V.memory,List.rev !(V.logs)in
 let old=check true(module O)and current=check false(module N)in
 require "events/process/signal/socket/logging concrete behavior and effects"(old=current);
 let pid,tid,pending,address,_,_,_=old in
 require "real process identifiers"(pid=71&&tid=83);
 require "real pending signal syscall"(pending=0);
 require "real IPv4 socket address roundtrip"(address=Some("192.0.2.1",443));
 print_endline "PASS: actual event make/install/lookup, process labels/IDs, signal syscall, socket roundtrip and diagnostic behavior."
let weak value=let w=Weak.create 1 in Weak.set w 0(Some value);fun()->Weak.check w 0
let wait_weaks=ref(fun()->false,false,false)
let[@inline never] pending_system before(module V:Root) gate=
 let p=process()in let th=thread p 93 in let token=Bytes.create 4096 in
 let arg i=ignore(Sys.opaque_identity token);if i=0 then 256 else 0 in
 let wp=weak p and wt=weak th and wa=weak token in wait_weaks:=(fun()->wp(),wt(),wa());
 let hook=if before then F.wait_hook else S.wait_hook in
 hook:=Some(fun deadline borrowed->require "system deadline and original thread"(deadline=Some 150&&borrowed==th);gate);
 let result=Kernel_system.run(V.system_effects th arg)(Kernel_system.nanosleep())in
 hook:=None;result
let ()=
 let check before root=
  let gate,_=Lwt.task()in let result=pending_system before root gate in
  require "system pending wait retained"(Lwt.is_sleeping result);
  Gc.full_major();Gc.full_major();let pending=(!wait_weaks)()in
  Lwt.cancel result;Gc.full_major();Gc.full_major();
  require "system cancellation propagated"(match Lwt.state gate,Lwt.state result with Lwt.Fail Lwt.Canceled,Lwt.Fail Lwt.Canceled->true|_->false);
  let cancelled=(!wait_weaks)()in
  require "system owner and argument released after cancellation"(cancelled=(false,false,false));pending,cancelled in
 require "system owner/thread/argument Weak pending and cancellation"(check true(module O)=check false(module N));
 print_endline "PASS: actual system pending wait/cancellation preserves original process/thread/argument Weak lifetimes."
let ()=
 let owner=process()in let th=thread owner 83 in let arg _=0 in
 let measure call=Gc.full_major();let before=Gc.allocated_bytes()in for _=1 to 1000 do ignore(Sys.opaque_identity(call()))done;Gc.allocated_bytes()-.before in
 let compare name old current=let a=measure old and b=measure current in
  Printf.printf "%s allocation %.0f/%.0f B\n%!"name a b;require(name^" exact allocation")(a=b)in
 compare "event factory"(fun()->O.events_effects ~arg())(fun()->N.events_effects ~arg());
 compare "process factory"(fun()->O.process_call_effects ~arg ~path:(fun _->"/"))(fun()->N.process_call_effects ~arg ~path:(fun _->"/"));
 compare "signal factory"(fun()->O.signal_call_effects arg)(fun()->N.signal_call_effects arg);
 compare "futex factory"(fun()->O.futex_effects arg)(fun()->N.futex_effects arg);
 compare "system factory"(fun()->O.system_effects th arg)(fun()->N.system_effects th arg);
 print_endline "PASS: complete actual syscall effects assembly matches frozen native/bytecode behavior and exact factory allocations."
