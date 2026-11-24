module S=Kernel_process_calls
module N=Kernel_process_calls_adapter
module O=Ocaml_kernel_process_calls_adapter_reference
exception Fault of int
let checks=ref 0
let ensure label condition=incr checks;if not condition then failwith label
let old_selection(n:'p N.selection):'p O.selection={field=n.field;reaped=n.reaped;status=n.status;fold=n.fold}
let old_reaping(n:'p N.reaping):'p O.reaping={pid=n.pid;status=n.status;mark=n.mark;remove=n.remove;store=n.store}
let old_initialization(n:('p,'t)N.initialization):('p,'t)O.initialization={log=n.log;threads=n.threads;spawn=n.spawn;exited=n.exited}
let old_ops(n:('p,'t,'o,'c,'d)N.effects):('p,'t,'o,'c,'d)O.effects={selection=old_selection n.selection;reaping=old_reaping n.reaping;initialization=old_initialization n.initialization;arg=n.arg;path=n.path;array=n.array;lookup=n.lookup;owner=n.owner;threads=n.threads;thread_exit=n.thread_exit;exit=n.exit;clear_tid=n.clear_tid;tid=n.tid;store=n.store;group=n.group;session=n.session;mask=n.mask;trace=n.trace;log=n.log;exec=n.exec;wait=n.wait;console=n.console;new_process=n.new_process;init_pid=n.init_pid;cwd=n.cwd;object_new=n.object_new;install=n.install;context=n.context;thread=n.thread}
type job=Perform of(string,string,string,string,string)S.process_action|Select of(string,int)S.select_action|Reap of string S.reap_action|Initialize of(string,string)S.init_action
let trial ?(lifetimes=false) original mode reply fault recipe=
 let key=Lwt.new_key()and events=ref[]and calls=ref 0 and error=Fault fault in
 let watched=Array.init 4(fun _->Weak.create 1)in
 let observe()=if lifetimes then(Gc.full_major();Gc.full_major();Array.to_list(Array.map(fun w->Weak.check w 0)watched))else[]in
 let emit name=incr calls;events:=(name,Lwt.get key,observe())::!events;if !calls=fault then raise error in
 let payload=Bytes.to_string(Bytes.make 1009 'p')in
 let borrow value=ensure"borrowed process primitive handle"(value==payload)in
 let pending,wake=Lwt.task()and wait_pending,wait_wake=Lwt.task()in
 let wait_reply=match reply with 0->`Ok payload|1->`Dead|2->`Intr|_->`Timeout in
 let promise value pending=match mode with 0->Lwt.return value|1->Lwt.fail error|2|3|4->pending|_->raise error in
 let exited=if mode=5 then Lwt.return 71 else promise 71 pending in
 let select:string N.selection={field=(fun p _->borrow p;emit"field";17);reaped=(fun p->borrow p;emit"reaped";false);status=(fun p->borrow p;emit"status";Some 17);fold=(fun predicate->emit"fold";let yes=predicate payload in emit"fold.after";if yes then[payload]else[])}in
 let reap:string N.reaping={pid=(fun p->borrow p;emit"pid";17);status=(fun p->borrow p;emit"reap.status";Some 17);mark=(fun p->borrow p;emit"mark");remove=(fun _->emit"remove");store=(fun _ _->emit"reap.store")}in
 let initialize:(string,string)N.initialization={log=(fun argv _->borrow(List.hd argv);emit"init.log");threads=(fun p->borrow p;emit"init.threads";[payload]);spawn=(fun t->borrow t;emit"spawn");exited}in
 let n:(string,string,string,string,string)N.effects={selection=select;reaping=reap;initialization=initialize;
 arg=(fun _->emit"arg";17);path=(fun _->emit"path";payload);array=(fun _->emit"array";[payload]);lookup=(fun _->emit"lookup";Some payload);
 owner=(fun t->borrow t;emit"owner";payload);threads=(fun p->borrow p;emit"threads";[payload]);thread_exit=(fun t->borrow t;emit"thread_exit");exit=(fun p _->borrow p;emit"exit");clear_tid=(fun t _->borrow t;emit"clear_tid");tid=(fun t->borrow t;emit"tid";17);store=(fun _ _->emit"store");group=(fun p _->borrow p;emit"group");session=(fun p->borrow p;emit"session");mask=(fun p _->borrow p;emit"mask";17);trace=(fun()->emit"trace";true);log=(fun p path argv->borrow p;borrow path;borrow(List.hd argv);emit"log");
 exec=(fun t path argv env->borrow t;borrow path;borrow(List.hd argv);borrow(List.hd env);emit"exec";promise 17 pending);
 wait=(fun t find->borrow t;emit"wait";ignore(find());emit"wait.after";promise wait_reply wait_pending);
 console=(fun tty->borrow tty;emit"console");new_process=(fun()->emit"new";payload);init_pid=(fun _->emit"init_pid");cwd=(fun p cwd->borrow p;borrow cwd;emit"cwd");object_new=(fun tty->Option.iter borrow tty;emit"object";payload);install=(fun p o->borrow p;borrow o;emit"install");context=(fun()->emit"context";payload);thread=(fun p _ c->borrow p;borrow c;emit"thread";payload)}in
 let watch slot value=Weak.set watched.(slot)0(Some value)in
 let[@inline never] start()=
  let job=recipe watch emit payload in
  match job with
  |Perform action->watch 0(Obj.repr action);`Promise(if original then O.perform(old_ops n)action else N.perform n action)
  |Select action->watch 0(Obj.repr action);`Value(if original then O.select(old_selection select)action else N.select select action)
  |Reap action->watch 0(Obj.repr action);`Value(if original then O.reap(old_reaping reap)action else N.reap reap action)
  |Initialize action->watch 0(Obj.repr action);`Promise(if original then O.initialize(old_initialization initialize)action else N.initialize initialize action)in
 let answer=try Lwt.with_value key(Some 17)start with e->`Throw(e==error,Printexc.to_string e)in
 let state()=match answer with `Value value->`Value value|`Throw e->`Throw e|`Promise p->match Lwt.state p with Lwt.Return value->`Return value|Lwt.Fail e->`Fail(e==error,Printexc.to_string e)|Lwt.Sleep->`Sleep in
 let before=state()in if lifetimes then emit"lifetime.pending";
 Lwt.with_value key(Some 99)(fun()->match mode,answer with
  |2,_->if Lwt.is_sleeping pending then Lwt.wakeup wake 17;if Lwt.is_sleeping wait_pending then Lwt.wakeup wait_wake wait_reply
  |3,_->if Lwt.is_sleeping pending then Lwt.wakeup_exn wake error;if Lwt.is_sleeping wait_pending then Lwt.wakeup_exn wait_wake error
  |4,`Promise p->Lwt.cancel p|_->());
 if lifetimes then emit"lifetime.after";
 before,state(),List.rev !events
let done_=S.Process_done 23
let pnext emit _=emit"next";done_
let snext emit _=emit"next";S.Select_done 23
let rnext emit _=emit"next";S.Reap_done 23
let inext emit _=emit"next";S.Init_done 23
let watch_next watch next=watch 1(Obj.repr next);next
let perform recipe watch emit p=Perform(recipe watch emit p)
let recipes=[
 "done",perform(fun _ _ _->done_);
 "arg",perform(fun w e _->S.Process_arg(7,watch_next w(pnext e)));
 "path",perform(fun w e p->S.Process_path(7,watch_next w(fun v->ensure"borrowed path result"(p==v);pnext e v)));
 "array",perform(fun w e p->S.Process_array(7,watch_next w(fun v->ensure"borrowed array element"(List.hd v==p);pnext e v)));
 "field",perform(fun w e p->S.Process_field_get(p,S.Process_pid,watch_next w(pnext e)));
 "lookup",perform(fun w e p->S.Process_lookup(7,watch_next w(fun v->ensure"borrowed lookup result"(Option.get v==p);pnext e v)));
 "owner",perform(fun w e p->S.Process_owner(p,watch_next w(fun v->ensure"borrowed owner result"(v==p);pnext e v)));
 "threads",perform(fun w e p->S.Process_threads(p,watch_next w(fun v->ensure"borrowed thread result"(List.hd v==p);pnext e v)));
 "thread_exit",perform(fun _ _ p->S.Process_thread_exit(p,done_));
 "exit",perform(fun _ _ p->S.Process_exit(p,7,done_));
 "clear_tid",perform(fun _ _ p->S.Process_clear_tid(p,7,done_));
 "tid",perform(fun w e p->S.Process_tid(p,watch_next w(pnext e)));
 "store",perform(fun _ _ _->S.Process_store(7,17,done_));
 "group",perform(fun _ _ p->S.Process_group(p,7,done_));
 "session",perform(fun _ _ p->S.Process_session(p,done_));
 "mask",perform(fun w e p->S.Process_mask(p,7,watch_next w(pnext e)));
 "trace",perform(fun w e _->S.Process_trace(watch_next w(pnext e)));
 "log",perform(fun _ _ p->S.Process_log(p,p,[p],done_));
 "exec",perform(fun w e p->S.Process_exec(p,p,[p],[p],watch_next w(fun value->e"mapped.next";value+1)));
 "select",perform(fun w e p->let selected=S.Select_field(p,S.Process_pid,fun _->e"select.next";S.Select_done[p])in w 2(Obj.repr selected);S.Process_select(selected,watch_next w(pnext e)));
 "find",perform(fun w e p->S.Process_find([p],watch_next w(pnext e)));
 "reap",perform(fun _ _ p->S.Process_reap(S.Reap_mark(p,S.Reap_done 23)));
 "wait",perform(fun w e p->S.Process_wait(p,watch_next w(fun()->e"find";S.Select_status(p,fun _->S.Select_done(Some p))),fun value->e"wait.next";S.Reap_done(match value with S.Process_ready child->ensure"borrowed waited child"(child==p);29|_->31)));
 "console",perform(fun _ _ p->S.Process_console(p,done_));
 "new",perform(fun w e p->S.Process_new(watch_next w(fun v->ensure"borrowed new process"(v==p);pnext e v)));
 "init_pid",perform(fun _ _ _->S.Process_init_pid(7,done_));
 "cwd",perform(fun _ _ p->S.Process_cwd(p,p,done_));
 "object.none",perform(fun w e p->S.Process_object(None,watch_next w(fun v->ensure"borrowed new object"(v==p);pnext e v)));
 "object.some",perform(fun w e p->S.Process_object(Some p,watch_next w(pnext e)));
 "install",perform(fun _ _ p->S.Process_install(p,p,done_));
 "context",perform(fun w e p->S.Process_context(watch_next w(fun v->ensure"borrowed context"(v==p);pnext e v)));
 "thread",perform(fun w e p->S.Process_thread(p,7,p,watch_next w(fun v->ensure"borrowed created thread"(v==p);pnext e v)));
 "init_exec",perform(fun w e p->S.Process_init_exec(p,p,[p],[p],watch_next w(fun _->e"init_exec.next";S.Init_exit)));
 "empty_argv",perform(fun _ _ _->S.Process_empty_argv);
 "dynamic.chain",perform(fun w e p->S.Process_arg(7,watch_next w(fun _->e"next";S.Process_path(7,fun value->ensure"dynamic borrowed path"(value==p);e"second.next";done_))));
 "dynamic.wait",perform(fun w e p->S.Process_arg(7,watch_next w(fun _->e"next";S.Process_wait(p,(fun()->e"find";S.Select_done(Some p)),fun _->e"wait.next";S.Reap_done 23))));
 "dynamic.select",(fun w e p->Select(S.Select_field(p,S.Process_pid,watch_next w(fun _->e"next";S.Select_status(p,fun _->e"second.next";S.Select_done 23)))));
 "dynamic.reap",(fun w e p->Reap(S.Reap_pid(p,watch_next w(fun _->e"next";S.Reap_status(p,fun _->e"second.next";S.Reap_done 23)))));
 "dynamic.init",(fun w e p->Initialize(S.Init_threads(p,watch_next w(fun _->e"next";S.Init_spawn(p,S.Init_exit)))));
 "select.done",(fun _ _ _->Select(S.Select_done 23));
 "select.field",(fun w e p->Select(S.Select_field(p,S.Process_pid,watch_next w(snext e))));
 "select.reaped",(fun w e p->Select(S.Select_reaped(p,watch_next w(snext e))));
 "select.status",(fun w e p->Select(S.Select_status(p,watch_next w(snext e))));
 "select.fold",(fun w e p->let pred child=ensure"borrowed fold child"(child==p);e"predicate";S.Select_reaped(child,fun _->S.Select_done true)in w 2(Obj.repr pred);Select(S.Select_fold(pred,watch_next w(snext e))));
 "select.nested_fold",(fun w e p->let inner child=S.Select_status(child,fun _->S.Select_done true)in let outer child=S.Select_fold(inner,fun values->ensure"nested fold borrowed child"(List.hd values==child);S.Select_done true)in Select(S.Select_fold(outer,watch_next w(snext e))));
 "reap.done",(fun _ _ _->Reap(S.Reap_done 23));
 "reap.mark",(fun _ _ p->Reap(S.Reap_mark(p,S.Reap_done 23)));
 "reap.pid",(fun w e p->Reap(S.Reap_pid(p,watch_next w(rnext e))));
 "reap.status",(fun w e p->Reap(S.Reap_status(p,watch_next w(rnext e))));
 "reap.remove",(fun _ _ _->Reap(S.Reap_remove(7,S.Reap_done 23)));
 "reap.store",(fun _ _ _->Reap(S.Reap_store(7,17,S.Reap_done 23)));
 "reap.missing",(fun _ _ _->Reap S.Reap_missing_status);
 "init.done",(fun _ _ _->Initialize(S.Init_done 23));
 "init.log",(fun _ _ p->Initialize(S.Init_log([p],7,S.Init_done 23)));
 "init.threads",(fun w e p->Initialize(S.Init_threads(p,watch_next w(inext e))));
 "init.spawn",(fun _ _ p->Initialize(S.Init_spawn(p,S.Init_done 23)));
 "init.exit",(fun _ _ _->Initialize S.Init_exit)]
let describe (before,after,events)=
 let state x=Marshal.to_string x[]|>String.escaped in
 state before^"/"^state after^"\n"^String.concat"\n"(List.map(fun(name,context,alive)->name^"@"^Option.fold~none:"none"~some:string_of_int context^":"^String.concat""(List.map(fun b->if b then"1"else"0")alive))events)
let check_recipe(name,recipe)=
 for mode=0 to 5 do for reply=0 to 3 do
  let _,_,events=trial true mode reply max_int recipe in
  for fault=0 to List.length events+1 do
   let old=trial true mode reply fault recipe and fresh=trial false mode reply fault recipe in
   if old<>fresh then failwith(Printf.sprintf"process frozen %s mode%d reply%d fault%d old=%s new=%s"name mode reply fault(describe old)(describe fresh));
   ensure("frozen "^name)(old=fresh)
  done;
  let old=trial ~lifetimes:true true mode reply max_int recipe and fresh=trial ~lifetimes:true false mode reply max_int recipe in
  if old<>fresh then failwith(Printf.sprintf"process lifetime %s mode%d reply%d old=%s new=%s"name mode reply(describe old)(describe fresh));
  ensure("lifetime "^name)(old=fresh)
 done done
let ()=List.iter check_recipe recipes;
 let recipe _ emit _=let rec loop count=if count=0 then done_ else S.Process_arg(count,fun _->loop(count-1))in Perform(loop 100001)in
 ensure"100001 process steps"(trial true 0 0 max_int recipe=trial false 0 0 max_int recipe);
 Printf.printf"PASS: %d frozen process executor checks: all selection/reap/init/process actions, ordered primitive and continuation faults, aliases/context, all wait variants, ready/pending/reject/cancel promises, Weak stages and100001 steps.\n%!" !checks

let empty():(unit,unit,unit,unit,unit)N.effects={
 selection={field=(fun _ _->1);reaped=(fun _->false);status=(fun _->Some 1);fold=(fun pred->if pred()then[()]else[])};
 reaping={pid=(fun _->1);status=(fun _->Some 1);mark=(fun _->());remove=(fun _->());store=(fun _ _->())};
 initialization={log=(fun _ _->());threads=(fun _->[]);spawn=(fun _->());exited=Lwt.return 31};
 arg=(fun i->i);path=(fun _->"");array=(fun _->[]);lookup=(fun _->None);owner=(fun _->());threads=(fun _->[]);thread_exit=(fun _->());exit=(fun _ _->());clear_tid=(fun _ _->());tid=(fun _->1);store=(fun _ _->());group=(fun _ _->());session=(fun _->());mask=(fun _ n->n);trace=(fun()->false);log=(fun _ _ _->());exec=(fun _ _ _ _->Lwt.return 0);wait=(fun _ _->Lwt.return `Dead);console=(fun _->());new_process=(fun()->());init_pid=(fun _->());cwd=(fun _ _->());object_new=(fun _->());install=(fun _ _->());context=(fun()->());thread=(fun _ _ _->())}
let returned p=match Lwt.state p with Lwt.Return value->value|_->failwith"expected return"
let init_read original delayed=
 let mutate=ref(fun()->())and events=ref[]and key=Lwt.new_key()in
 let pending,wake=Lwt.task()in
 let ops={(empty())with N.exec=(fun _ _ _ _->(!mutate)();if delayed then pending else Lwt.return 0)}in
 let changed={ops.initialization with N.exited=Lwt.return 47}and later={ops.initialization with N.exited=Lwt.return 71}in
 let action=S.Process_init_exec((),"",[],[],fun _->events:=Lwt.get key::!events;S.Init_exit)in
 let execute,replace=if original then
  let old=old_ops ops in
  (fun()->O.perform old action),(fun init->Obj.set_field(Obj.repr old)2(Obj.repr(old_initialization init)))
  else (fun()->N.perform ops action),(fun init->Obj.set_field(Obj.repr ops)2(Obj.repr init))in
 mutate:=(fun()->replace changed);
 let answer=Lwt.with_value key(Some 17)execute in
 replace later;
 if delayed then Lwt.with_value key(Some 99)(fun()->Lwt.wakeup wake 0);
 returned answer,List.rev !events
let wait_read original delayed=
 let mutate=ref(fun()->())and events=ref[]and key=Lwt.new_key()in
 let pending,wake=Lwt.task()in
 let cleanup={ ((empty()).reaping) with N.mark=(fun _->events:=(31,Lwt.get key)::!events)}in
 let ops={(empty())with N.reaping=cleanup;wait=(fun _ find->(!mutate)();ensure"wait borrowed captured selection"(find()=Some());if delayed then pending else Lwt.return(`Ok()))}in
 let replacement_selection={ops.selection with N.status=(fun _->None)}and replacement_cleanup={cleanup with N.mark=(fun _->events:=(47,Lwt.get key)::!events)}in
 let action=S.Process_wait((),(fun()->S.Select_status((),fun status->S.Select_done(Option.map(fun _->())status))),fun _->S.Reap_mark((),S.Reap_done 23))in
 let execute,replace=if original then
  let old=old_ops ops in (fun()->O.perform old action),(fun()->Obj.set_field(Obj.repr old)0(Obj.repr(old_selection replacement_selection));Obj.set_field(Obj.repr old)1(Obj.repr(old_reaping replacement_cleanup)))
  else (fun()->N.perform ops action),(fun()->Obj.set_field(Obj.repr ops)0(Obj.repr replacement_selection);Obj.set_field(Obj.repr ops)1(Obj.repr replacement_cleanup))in
 mutate:=replace;
 let answer=Lwt.with_value key(Some 17)execute in
 if delayed then Lwt.with_value key(Some 99)(fun()->Lwt.wakeup wake(`Ok()));
 returned answer,List.rev !events
let ()=
 List.iter(fun delayed->let old=init_read true delayed and fresh=init_read false delayed in ensure"initialization loaded AFTER exec provider and captured before promise wake"(old=fresh&&fresh=(47,[Some 17]));
  let old=wait_read true delayed and fresh=wait_read false delayed in ensure"selection and cleanup loaded BEFORE wait provider"(old=fresh&&fresh=(23,[31,Some 17])))[false;true];
 let ops=empty()in ensure"initialize exact borrowed exit promise"(N.initialize ops.initialization S.Init_exit==ops.initialization.exited && O.initialize(old_initialization ops.initialization)S.Init_exit==ops.initialization.exited);
 let marker=ref 17 and array=[|ref 23|]in let value=marker,array in
 let select={N.field=(fun _ _->0);reaped=(fun _->false);status=(fun _->None);fold=(fun _->[])}in
 ensure"polymorphic select returns exact borrowed tuple"(N.select select(S.Select_done value)==value && O.select(old_selection select)(S.Select_done value)==value);
 let cases=["missing",(fun()->ignore(O.reap(old_reaping ops.reaping)S.Reap_missing_status)),(fun()->ignore(N.reap ops.reaping S.Reap_missing_status));
  "missing.perform",(fun()->ignore(O.perform(old_ops ops)(S.Process_reap S.Reap_missing_status))),(fun()->ignore(N.perform ops(S.Process_reap S.Reap_missing_status)));
  "empty",(fun()->ignore(O.perform(old_ops ops)S.Process_empty_argv)),(fun()->ignore(N.perform ops S.Process_empty_argv))]in
 let capture run=try run();failwith"missing expected exception"with (Invalid_argument message|Failure message)as error->error,message in
 List.iter(fun(name,old,fresh)->
  let allocation run=let a,m=capture run and b,n=capture run in a==b,m==n,Printexc.to_string a in
  ensure("exact literal allocation "^name)(allocation old=allocation fresh);
  let mutate run=let _,message=capture run in let bytes=Bytes.unsafe_of_string message in let saved=Bytes.get bytes 0 in Bytes.set bytes 0 '#';let _,again=capture run in let seen=again==message&&again.[0]='#'in Bytes.set bytes 0 saved;seen in
  ensure("live exception message "^name)(mutate old&&mutate fresh))cases;
 Printf.printf"PASS: %d process checks including captured wait resources, late initialization reads, exact exit/tuple aliases and native failure literal allocation/mutation.\n%!" !checks
