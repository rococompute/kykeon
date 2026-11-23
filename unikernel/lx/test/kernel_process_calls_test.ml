module S=Kernel_process_calls
module A=Kernel_process_calls_adapter
module R=Ocaml_kernel_process_calls_reference
open R
let selection={A.field=(fun p->function S.Process_pid->get_pid p|S.Process_ppid->get_ppid p|S.Process_pgid->get_pgid p);reaped=get_reaped;status=get_status;fold}
let reaping={A.pid=get_pid;status=get_status;mark;remove;store=Guest.set_u32}
let effects ()={A.selection;reaping;initialization={log=log_init;threads=get_threads;spawn=spawn_thread;exited= !init_exit};
 arg=a;path=path_arg;array=Guest.cstring_array;lookup=find;owner=get_owner;threads=get_threads;thread_exit;exit=proc_exit;clear_tid=set_tid;tid=get_tid;store=Guest.set_u32;
 group=set_group;session;mask;trace=get_trace;log=log_exec;exec=do_execve;wait=wait_until;console;new_process=new_proc;init_pid=set_init_pid;cwd;
 object_new;install;context=Guest.ctx_new;thread=(fun p tid ctx->new_thread~tid p ctx)}
type case={call:S.process_call option;args:int list;children:(int*int*int*bool*int option)list;exec:delivery;wait:delivery;exited:delivery;
 result:int;wait_result:int;trace:bool;logging:bool;mutation:int;argv:string list;stdin_null:bool;cancel:int option;release:bool;extra_thread:bool}
let base={call=Some S.Call_wait4;args=[-1;0x100;0;0;0;0];children=[11,7,7,false,None;13,7,13,false,None;17,8,7,false,Some 5];
 exec=Now;wait=Later;exited=Now;result=0;wait_result=0;trace=false;logging=true;mutation=0;argv=["/bin/program";"one"];stdin_null=false;cancel=None;release=true;extra_thread=false}
let count=ref 0
let comparisons=ref 0
let error=function Harness_failure _ as e->raise e|e->Printexc.to_string e
let state p=match Lwt.state p with Lwt.Return r->`Return r|Lwt.Fail e->`Failed(error e)|Lwt.Sleep->`Pending
let sorted table=Hashtbl.fold(fun k v acc->(k,v)::acc)table[]|>List.sort compare
let capture ?fault_at:(fail=None) ?(fault=Fault 77)c original=
 R.fault_at:=None;R.fault:=fault;hook:=(fun _->());events:=[];index:=0;queue:=[];current:=None;
 Hashtbl.clear procs;Hashtbl.clear Guest.memory;Hashtbl.clear arrays;trace:=c.trace;logging:=c.logging;exec_mode:=c.exec;wait_mode:=c.wait;exec_result:=c.result;R.wait_result:=c.wait_result;
 console_tty:=None;R.init_pid:=0;next_pid:=20;object_serial:=0;Array.fill args 0 6 0;List.iteri(fun i value->args.(i)<-value)c.args;
 Hashtbl.replace arrays 0x100["arg0";"arg1"];Hashtbl.replace arrays 0["zero"];Hashtbl.replace arrays 0x200["A=B";"PATH=/bin"];
 let make id pid ppid pgid reaped status={id;process_state={Process.proc_pid=pid;proc_ppid=ppid;proc_pgid=pgid;proc_reaped=reaped;proc_status=status;proc_umask=0o22;proc_threads=[];proc_cwd="/home"};fds=[]}in
 let parent=make 1 7 3 7 false None and other=make 2 8 0 8 false None in
 let thread={tid=31;proc=parent;ctx=41;clear_tid=0}in current:=Some thread;
 parent.process_state<-{parent.process_state with Process.proc_threads=if c.extra_thread then [thread;{thread with tid=32}]else[thread]};
 Hashtbl.add procs 7 parent;Hashtbl.add procs 8 other;
 List.iter(fun(pid,ppid,pgid,reaped,status)->Hashtbl.replace procs pid(make pid pid ppid pgid reaped status))c.children;
 let child()=match List.find_opt(fun p->p.id=11)(List.map snd(sorted procs))with Some p->p|None->other in
 let set_status p status=p.process_state<-{p.process_state with Process.proc_status=status}in
 let once=ref false and fields=ref 0 and stores=ref 0 in
 hook:=(fun name->
  if name="wait.resume" && c.mutation<>20 then set_status(child())(Some 0x700);
  match c.mutation,name with
  |1,"thread_exit"->thread.proc<-other
  |2,"arg" when args.(0)<>999->args.(0)<-999;thread.proc<-other
  |3,"threads"->thread.proc<-other
  |4,"pid" when not !once->once:=true;parent.process_state<-{parent.process_state with Process.proc_pid=8}
  |5,"ppid"->let p=child()in p.process_state<-{p.process_state with Process.proc_ppid=8}
  |6,"reaped"->let p=child()in p.process_state<-{p.process_state with Process.proc_reaped=true}
  |7,"pgid"->parent.process_state<-{parent.process_state with Process.proc_pgid=13}
  |8,"fold" when not !once->once:=true;set_status(child())(Some 123)
  |9,"status" when not !once->once:=true;set_status(child())(Some 456)
  |10,"mark"->set_status(child())None
  |11,"mark"->let p=child()in p.process_state<-{p.process_state with Process.proc_pid=99}
  |12,"remove"->set_status(child())(Some 789)
  |13,"store"->incr stores;let p=child()in p.process_state<-{p.process_state with Process.proc_pid=101};args.(min 2 !stores)<-0x400+ !stores
  |14,"lookup"->parent.process_state<-{parent.process_state with Process.proc_pid=77;proc_pgid=88}
  |15,"group"->parent.process_state<-{parent.process_state with Process.proc_umask=0o777}
  |16,"context"->Hashtbl.iter(fun _ p->p.process_state<-{p.process_state with Process.proc_pid=55})procs
  |17,"exec"->(match !current with Some th->th.proc.process_state<-{th.proc.process_state with Process.proc_threads=[]}|_->())
  |18,"exec"->trace:=not !trace
  |19,"log.info"->parent.process_state<-{parent.process_state with Process.proc_pid=999}
  |21,"install"->incr fields;if !fields=3 then Hashtbl.iter(fun _ p->p.process_state<-{p.process_state with Process.proc_pid=61})procs
  |22,"wait.resume"->thread.proc<-other;parent.process_state<-{parent.process_state with Process.proc_pgid=13}
  |23,"session"->parent.process_state<-{parent.process_state with Process.proc_pid=45}
  |24,"mask"->parent.process_state<-{parent.process_state with Process.proc_umask=0o567}
  |_->());
 init_exit:=promise"init_exit"c.exited(fun()->77);
 events:=[];index:=0;R.fault_at:=fail;
 let snap()=List.map(fun(k,p)->let s=p.process_state in k,(p.id,s.proc_pid,s.proc_ppid,s.proc_pgid,s.proc_reaped,s.proc_status,s.proc_umask,s.proc_cwd,List.map(fun t->t.tid)s.proc_threads,p.fds))(sorted procs),sorted Guest.memory,thread.proc.id,thread.clear_tid,!R.init_pid,!console_tty,Array.to_list args in
 let start()=match c.call,original with
 |Some call,true->R.run call thread parent|Some call,false->A.run(effects())call thread parent
 |None,true->R.start_init~argv:c.argv~env:["A=B"]~cwd:"/raw/../cwd"~tty:83~stdin_null:c.stdin_null
 |None,false->A.start_init(effects())~argv:c.argv~env:["A=B"]~cwd:"/raw/../cwd"~tty:83~stdin_null:c.stdin_null in
 let observed=Lwt.with_value context(Some"caller")(fun()->try `Promise(start())with Harness_failure _ as e->raise e|e->`Thrown(error e))in
 let initial,initial_events,initial_state,identity=match observed with
 |`Thrown e->`Thrown e,List.rev !events,snap(),false
 |`Promise p->state p,List.rev !events,snap(),p== !init_exit in
 (match observed with `Promise p->
  if c.cancel=Some 0 then Lwt.cancel p;
  if c.release then begin
   let total=List.length !queue in
   for stage=1 to total do
    match !queue with []->harness_failure"script queue disappeared"|(_,wake)::rest->queue:=rest;
     Lwt.with_value context(Some"resolver")(fun()->wake());
     if c.cancel=Some stage then Lwt.cancel p
   done;
   if !queue<>[]then harness_failure"unexpected extra scripted wait"
  end
 |_->());
 let final=match observed with `Thrown e->`Thrown e|`Promise p->state p in
 R.fault_at:=None;hook:=(fun _->());
 initial,initial_events,initial_state,identity,final,List.rev !events,snap()
let compare_case ?fault_at ?fault c=
 let old=capture ?fault_at ?fault c true and fresh=capture ?fault_at ?fault c false in
 incr count;incr comparisons;
 if old<>fresh then begin
  let show (initial,_,_,identity,final,events,_)=Format.asprintf"initial=%s final=%s identity=%b\n%s"(Marshal.to_string initial[]|>String.escaped)(Marshal.to_string final[]|>String.escaped)identity(String.concat"\n"(List.map(fun(n,v,t,scope)->Printf.sprintf"%s[%s](%s)@%s"n(String.concat","(List.map string_of_int v))(String.concat","t)(Option.value scope~default:"none"))events))in
  failwith(Printf.sprintf"process mismatch case=%d mutation=%d fault=%s\nOLD %s\nNEW %s" !count c.mutation(Option.fold~none:"none"~some:string_of_int(Option.join fault_at))(show old)(show fresh))
 end;
 old
let checks c=ignore(compare_case c)
let fault_cases c=
 let _,_,_,_,_,events,_=compare_case c in
 List.iteri(fun i _->ignore(compare_case~fault_at:(Some i)c);ignore(compare_case~fault_at:(Some i)~fault:(Failure"unknown")c))events
let ()=
 let calls=[S.Call_execve;S.Call_exit;S.Call_exit_group;S.Call_wait4;S.Call_set_tid;S.Call_getpid;S.Call_getppid;S.Call_gettid;S.Call_getresid;S.Call_getgroups;S.Call_setpgid;S.Call_getpgid;S.Call_setsid;S.Call_umask;S.Call_prctl]in
 List.iter(fun call->List.iter(fun a0->List.iter(fun a1->List.iter(fun mutation->checks{base with call=Some call;args=[a0;a1;0x200;0;0;0];mutation})[0;1;2;3;4;7;10;11;13;14;15;18;19;23;24])[0;0x100;13])[-7;-1;0;7;11;15;16;38;0x53564d41;min_int;max_int])calls;
 List.iter(fun want->List.iter(fun status->List.iter(fun opts->List.iter(fun children->List.iter(fun mutation->checks{base with args=[want;status;opts];children;mutation})[0;4;5;6;7;8;9;10;11;12;13;20;22])[
 [];base.children;[11,7,7,false,Some 13];[11,7,7,true,Some 13];[11,8,7,false,Some 13];[11,7,13,false,None;13,7,7,false,Some 99]
 ])[0;1;2;3])[0;0x100])[-13;-7;-1;0;7;11;13;0xffffffff;0x10000000b];
 List.iter(fun exec->List.iter(fun result->List.iter(fun trace->List.iter(fun logging->List.iter(fun mutation->checks{base with call=Some S.Call_execve;args=[0;0x100;0x200];exec;result;trace;logging;mutation})[0;2;18;19])[false;true])[false;true])[-8;0;5])[Now;Later;Reject;Throw];
 List.iter(fun exec->List.iter(fun exited->List.iter(fun result->List.iter(fun argv->List.iter(fun stdin_null->List.iter(fun mutation->checks{base with call=None;exec;exited;result;argv;stdin_null;mutation})[0;16;17;21])[false;true]) [[];["/bin/program"];["/bin/program";"a"]])[-8;0;5])[Now;Later;Reject])[Now;Later;Reject;Throw];
 List.iter(fun wait->List.iter(fun wait_result->List.iter(fun cancel->List.iter(fun release->checks{base with wait;wait_result;cancel;release})[false;true])[None;Some 0;Some 1])[0;1;2;3])[Now;Later;Reject;Throw];
 List.iter(fun call->List.iter(fun delivery->List.iter(fun cancel->checks{base with call;exec=delivery;wait=delivery;exited=Later;cancel})[None;Some 0;Some 1])[Now;Later;Reject;Throw])[Some S.Call_wait4;Some S.Call_execve;None];
 List.iter(fun call->List.iter(fun mutation->fault_cases{base with call;mutation;trace=true})[0;10;11;13;16;17;19;21])[None;Some S.Call_wait4;Some S.Call_execve;Some S.Call_exit;Some S.Call_getresid;Some S.Call_setpgid;Some S.Call_umask];
 Printf.printf"kernel process calls: %d differential value/state/ordered-fault/scope/phase comparisons passed\n%!" !count
let ensure message value=incr count;if not value then failwith message
let ()=
 let initial,prior,_,_,final,events,_=compare_case base in
 ensure"blocking wait was not pending before release"(initial=`Pending && final=`Return 11 && not(List.exists(fun(n,_,_,_)->n="mark")prior));
 ensure"reaping escaped caller translation scope"(List.for_all(fun(n,_,_,scope)->n<>"mark"&&n<>"remove"&&n<>"store"||scope=Some"caller")events);
 let pending=capture{base with release=false}false in
 let initial,_,_,_,final,_,_=pending in ensure"intentional pending wait misclassified"(initial=`Pending && final=`Pending);
 let i,_,_,_,f,_,_=compare_case{base with cancel=Some 0}in ensure"wait cancellation did not propagate"(i=`Pending && f=`Failed"Lwt.Resolution_loop.Canceled");
 let _,_,_,identity,final,_,_=compare_case{base with call=None}in ensure"immediate startup lost raw init_exit identity"(identity && final=`Return 77);
 let _,_,_,_,_,events,_=compare_case{base with call=None;argv=[]}in
 ensure"empty argv checked before thread creation"(List.exists(fun(n,_,_,_)->n="thread")events && not(List.exists(fun(n,_,_,_)->n="exec")events));
 let i,_,_,_,f,_,_=compare_case{base with call=Some S.Call_execve;exec=Reject}in ensure"exec rejection became synchronous throw"(i=f && match f with `Failed _->true|_->false);
 let i,_,_,_,f,_,_=compare_case{base with call=Some S.Call_execve;exec=Throw}in ensure"exec invocation throw became rejection"(i=f && match f with `Thrown _->true|_->false);
 let _,_,_,_,_,events,_=compare_case base in
 let rec mark_index n=function []->harness_failure"missing reap event"|(name,_,_,_)::rest->if name="mark"then n else mark_index(n+1)rest in
 let mark=mark_index 0 events in
 let i,_,_,_,f,_,_=compare_case~fault_at:(Some mark)base in ensure"delayed reap fault phase changed"(i=`Pending && match f with `Failed _->true|_->false);
 let now={base with wait=Now}in let _,_,_,_,_,events,_=compare_case now in
 let i,_,_,_,f,_,_=compare_case~fault_at:(Some(mark_index 0 events))now in ensure"ready wait reap fault phase changed"(i=f && match f with `Thrown _->true|_->false);
 Printf.printf"kernel process calls: explicit pending/completed, cancellation, native identity and phase contracts passed (%d total)\n%!" !count

let ()=
 (* A large list exercises Source's explicit status-search state, without
    generating logs or depending on Coq's non-tail-recursive List.find_opt. *)
 let target=ref 11 in let rec build n acc=if n=0 then acc else build(n-1)(ref n::acc)in
 let children=build 200000[target]in let scans=ref 0 in
 let e={A.field=(fun _ _->0);reaped=(fun _->false);status=(fun p->incr scans;if p==target then Some 9 else None);fold=(fun _->children)}in
 let found=A.select e(S.find_status children)in
 ensure"large status search lost physical child identity or skipped candidates"(!scans=200001 && match found with Some child->child==target|None->false);
 for _=1 to 5000 do
  scans:=0;let e={e with A.status=(fun p->incr scans;if p==target then Some 9 else None);fold=(fun predicate->List.filter predicate[target])}in
  let field _=function S.Process_pid->7|S.Process_ppid->7|S.Process_pgid->7 in
  let found=A.select{e with A.field}(S.find_child(ref 1)(-1))in
  ensure"repeated live selection lost handle identity"(!scans=1 && match found with Some child->child==target|_->false)
 done;
 Printf.printf"kernel process calls: 200001-entry tail-safe status search and5000 fresh selections passed (%d total)\n%!" !count

let ()=
 (* The fixture is copied from the current production kernel, not a manually
    restated effect record. The full solo5 build also checks actual types. *)
 let module B=Production_process_calls_binding in
 fault_at:=None;hook:=(fun _->());trace:=false;queue:=[];
 Hashtbl.clear procs;Hashtbl.clear Guest.memory;
 let p=new_proc()in let th=new_thread~tid:37 p 55 in
 args.(0)<-19;args.(1)<-0x300;args.(2)<-0;
 let run call=match Lwt.state(B.syscall th path_arg a call)with Lwt.Return r->r|_->harness_failure"production bridge did not complete"in
 ensure"production getpid wiring"(run Kernel_syscall.Sys_getpid=p.process_state.Process.proc_pid);
 ensure"production gettid wiring"(run Kernel_syscall.Sys_gettid=37);
 ensure"production set_tid wiring"(run Kernel_syscall.Sys_set_tid_address=37 && th.clear_tid=19);
 ensure"production getgroups wiring"(run Kernel_syscall.Sys_getgroups=1 && Hashtbl.find Guest.memory 0x300=1000);
 args.(0)<-0;args.(1)<-0;ensure"production setpgid wiring"(run Kernel_syscall.Sys_setpgid=0 && p.process_state.proc_pgid=p.process_state.proc_pid);
 args.(0)<-0o7777;ensure"production umask wiring"(run Kernel_syscall.Sys_umask=0o22 && p.process_state.proc_umask=0o777);
 exec_mode:=Now;exec_result:=0;
 ensure"production exec map wiring"(run Kernel_syscall.Sys_execve=min_int);
 let promise=B.start_init~argv:["/program"]~env:["A=B"]~cwd:"/raw/.."~tty:123~stdin_null:true in
 ensure"production startup completion/console wiring"(Lwt.state promise=Lwt.Return 77 && !console_tty=Some 123);
 let started=Option.get !current in
 ensure"production startup fd and thread wiring"(List.length started.proc.fds=3 && started.tid= !R.init_pid && started.proc.process_state.proc_cwd="/raw/..");
 Printf.printf"kernel process calls: actual production bridge/arms/startup fixture passed (%d total)\n%!" !count
let[@inline never] provider_pending original call=
 R.fault_at:=None;hook:=(fun _->());trace:=false;exec_mode:=Later;wait_mode:=Later;wait_result:=1;queue:=[];events:=[];
 Hashtbl.clear procs;Hashtbl.clear arrays;
 let p=new_proc()in let th=new_thread~tid:73 p 59 in
 let child=new_proc()in child.process_state<-{child.process_state with Process.proc_ppid=p.process_state.proc_pid};
 let marker=Bytes.make(1024*1024)'p'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let arg index=if Bytes.length(Sys.opaque_identity marker)<>1024*1024 then harness_failure"provider marker corrupt"else match index with 0-> -1|1->0|_->0 in
 let promise=if original then match call with S.Call_wait4->R.raw_wait4 arg th p|_->R.raw_execve arg path_arg th p
 else A.run{(effects())with A.arg}call th p in
 events:=[];weak,promise
let ()=
 List.iter(fun call->
  let old,op=provider_pending true call in let old_queue= !queue in
  let fresh,np=provider_pending false call in let new_queue= !queue in
  Gc.full_major();Gc.full_major();
  ensure"pending syscall retained consumed argument provider"(not(Weak.check old 0)&&not(Weak.check fresh 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
  List.iter(fun(_,wake)->wake())old_queue;List.iter(fun(_,wake)->wake())new_queue;
  ensure"provider pruning changed completion"(state op=state np)
 )[S.Call_execve;S.Call_wait4];
 let guard c fault_at=
  let escaped=try ignore(capture~fault_at:(Some fault_at)~fault:(Harness_failure"guard-probe")c false);false with Harness_failure"guard-probe"->true in
  ensure"harness fault was classified as a native result"escaped in
 guard base 0;
 let _,_,_,_,_,trace,_=capture base false in
 let rec mark n=function []->harness_failure"guard probe lacked reap"|(name,_,_,_)::rest->if name="mark"then n else mark(n+1)rest in
 guard base(mark 0 trace);
 Printf.printf"kernel process calls: raw-original pending provider pruning and synchronous/failed driver guards passed (%d total)\n%!" !count

let[@inline never] startup_markers original=
 fault_at:=None;hook:=(fun _->());events:=[];queue:=[];Hashtbl.clear procs;current:=None;exec_mode:=Later;exec_result:=0;
 let pending,resolver=Lwt.task()in init_exit:=pending;
 let argv=Bytes.make(1024*1024)'a'and env=Bytes.make(1024*1024)'e'in
 let av=Weak.create 1 and ev=Weak.create 1 in Weak.set av 0(Some argv);Weak.set ev 0(Some env);
 let argv=[Bytes.unsafe_to_string argv]and env=[Bytes.unsafe_to_string env]in
 let promise=Lwt.with_value context(Some(if original then "original-startup"else"source-startup"))(fun()->
  if original then R.start_init~argv~env~cwd:"/"~tty:1~stdin_null:false
  else A.start_init(effects())~argv~env~cwd:"/"~tty:1~stdin_null:false)in
 events:=[];av,ev,promise,pending,resolver,!queue
let ()=
 let oldav,oldev,op,old_exit,ow,oq=startup_markers true in
 let nav,nev,np,new_exit,nw,nq=startup_markers false in
 Gc.full_major();Gc.full_major();
 ensure"pending loader startup argv/env lifetimes changed"(Weak.check oldav 0&&Weak.check nav 0&&not(Weak.check oldev 0)&&not(Weak.check nev 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
 ensure"distinct startup fixtures shared raw exit identity"(old_exit!=new_exit && op!=np);
 Lwt.with_value context(Some"foreign-startup-resolver")(fun()->List.iter(fun(_,wake)->wake())oq;List.iter(fun(_,wake)->wake())nq);
 ensure"startup continuations lost their independent caller scopes"(List.filter_map(fun(n,_,_,scope)->if n="spawn"then Some scope else None)(List.rev !events)=[Some"original-startup";Some"source-startup"]);
 events:=[];queue:=[];current:=None;Hashtbl.clear procs;Gc.full_major();Gc.full_major();
 ensure"joined init_exit retained consumed argv/env after exec"(not(Weak.check oldav 0)&&not(Weak.check nav 0)&&not(Weak.check oldev 0)&&not(Weak.check nev 0)&&Lwt.is_sleeping op&&Lwt.is_sleeping np);
 Lwt.wakeup ow 31;
 ensure"original startup joined another fixture's exit promise"(state op=`Return 31 && state old_exit=`Return 31 && state np=`Pending && state new_exit=`Pending);
 Lwt.wakeup nw 47;
 ensure"independent startup resource pruning changed final status"(state op=`Return 31 && state np=`Return 47 && state new_exit=`Return 47);
 Printf.printf"kernel process calls: raw-original startup argv/env lifetimes, independent exit aliases31/47 and caller scopes passed (%d total)\n%!" !count

let ()=Printf.printf"PASS: kernel process calls %d differential observations +%d explicit/stress/resource/bridge contracts =%d total checks; pending states remain explicitly labeled\n%!" !comparisons (!count - !comparisons) !count
let ()=
 let module B=Production_process_calls_binding in
 fault_at:=None;hook:=(fun _->());events:=[];queue:=[];trace:=false;exec_mode:=Later;exec_result:=0;
 let redirected=ref 0 in
 B.spawn_thread_ref:=(fun th->incr redirected;emit"redirected-spawn"[th.tid]);
 let promise=Lwt.with_value context(Some"direct-startup")(fun()->B.start_init~argv:["/program"]~env:[]~cwd:"/"~tty:3~stdin_null:false)in
 ensure"delayed production startup spawned before exec completion"(Lwt.is_sleeping promise && !redirected=0 && not(List.exists(fun(n,_,_,_)->n="spawn")!events));
 Lwt.with_value context(Some"other-resolver")(fun()->List.iter(fun(_,wake)->wake())!queue);
 let ordered=List.rev !events in
 ensure"production startup used mutable spawn ref"(!redirected=0 && not(List.exists(fun(n,_,_,_)->n="redirected-spawn")ordered));
 ensure"production startup direct spawn order or caller scope changed"(List.filter_map(fun(n,_,_,scope)->if n="exec"||n="spawn"then Some(n,scope)else None)ordered=["exec",Some"direct-startup";"spawn",Some"direct-startup"] && state promise=`Return 77);
 B.spawn_thread_ref:=R.spawn_thread;
 Printf.printf"PASS: production startup uses direct spawn despite mutable ref override; delayed exec/caller scope preserved (%d differential +%d contracts =%d total)\n%!" !comparisons (!count - !comparisons) !count
