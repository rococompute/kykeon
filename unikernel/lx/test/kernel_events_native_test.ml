module S=Kernel_events
module N=Kernel_events_adapter
module O=Ocaml_kernel_events_adapter_reference
exception Fault of int
let checks=ref 0
let ensure name yes=incr checks;if not yes then failwith name
let old_ops(n:('p,'o,'h,'r,'c,'m)N.effects):('p,'o,'h,'r,'c,'m)O.effects={arg=n.arg;fd=n.fd;view=n.view;table=n.table;resource=n.resource;make=n.make;install=n.install;timespec=n.timespec;clock=n.clock;zero=n.zero;notify=n.notify;timer_get=n.timer_get;timer_set=n.timer_set;member=n.member;find=n.find;remove=n.remove;insert=n.insert;entry=n.entry;entry_object=n.entry_object;entry_get=n.entry_get;entry_set=n.entry_set;generation=n.generation;ready=n.ready;report=n.report;read32=n.read32;read64=n.read64;write32=n.write32;write64=n.write64;counter=n.counter;counter_get=n.counter_get;counter_set=n.counter_set;iter=n.iter;filter=n.filter;objects=n.objects;refs=n.refs;read_i32=n.read_i32;write16=n.write16;indices=n.indices;poll=n.poll;wait=n.wait;sleep=n.sleep}
type action=(string,string,string list ref,string,string,string,int)S.event_action
type program=(string,string,string list ref,string,string,string)S.event_program
type exact=int ref * string array
type job=Exact of exact*(string,string,string list ref,string,string,string,exact)S.event_action|Perform of action|Run of program|Syscall of(string,string,string list ref,string,string,string,program)S.event_action
let trial ?(lifetimes=false) original mode reply fault recipe=
 let key=Lwt.new_key()and events=ref[]and calls=ref 0 and error=Fault fault in
 let watched=Array.init 4(fun _->Weak.create 1)in
 let observe()=if lifetimes then(Gc.full_major();Gc.full_major();Array.to_list(Array.map(fun w->Weak.check w 0)watched))else[]in
 let emit name=incr calls;events:=(name,Lwt.get key,observe())::!events;if !calls=fault then raise error in
 let payload=Bytes.to_string(Bytes.make 1009 'p')in
 let borrow x=ensure "borrowed primitive resource"(x==payload)in
 let table=ref[payload;payload;payload]in
 let borrowed_table t=ensure "borrowed native table"(t==table)in
 let pending,wake=Lwt.task()and sleep_pending,sleep_wake=Lwt.task()in
 let retained=ref[]in
 let wait_reply=match reply with 0->`Ok 19|1->`Dead|2->`Intr|_->`Timeout in
 let promise value pending=match mode with 0|6->Lwt.return value|1->Lwt.fail error|2|3|4->pending|_->raise error in
 let n:(string,string,string list ref,string,string,string)N.effects={
 arg=(fun _->emit"arg";17);fd=(fun p _->borrow p;emit"fd";Some payload);view=(fun p->borrow p;emit"view";S.Object_timer payload);
 table=(fun _->emit"table";table);resource=(fun request->(match request with S.Resource_epoll t->borrowed_table t|_->());emit"resource";payload);
 make=(fun _ p->borrow p;emit"make";payload);install=(fun p o _->borrow p;borrow o;emit"install";17);
 timespec=(fun _->emit"timespec";Some 17);clock=(fun()->emit"clock";17);zero=(fun _ _->emit"zero");notify=(fun()->emit"notify");
 timer_get=(fun p _->borrow p;emit"timer_get";17);timer_set=(fun p _ _->borrow p;emit"timer_set");
 member=(fun t _->borrowed_table t;emit"member";true);find=(fun t _->borrowed_table t;emit"find";Some payload);
 remove=(fun t _->borrowed_table t;emit"remove";t:=List.tl !t);insert=(fun t _ p->borrowed_table t;borrow p;emit"insert";t:=p::!t);
 entry=(fun _ _ p _ _->borrow p;emit"entry";payload);entry_object=(fun p->borrow p;emit"entry_object";payload);
 entry_get=(fun p _->borrow p;emit"entry_get";17);entry_set=(fun p _ _->borrow p;emit"entry_set");
 generation=(fun p->borrow p;emit"generation";17);ready=(fun p _->borrow p;emit"ready";17);report=(fun p->borrow p;emit"report";17);
 read32=(fun _->emit"read32";17);read64=(fun _->emit"read64";17);write32=(fun _ _->emit"write32");write64=(fun _ _->emit"write64");
 counter=(fun _->emit"counter";payload);counter_get=(fun p->borrow p;emit"counter_get";17);counter_set=(fun p _->borrow p;emit"counter_set");
 iter=(fun t body->borrowed_table t;emit"iter";if mode=6 then retained:=(fun()->body payload)::!retained;List.iter(fun p->emit"iter.before";body p;emit"iter.after")!t);
 filter=(fun t keep->borrowed_table t;emit"filter";if mode=6 then retained:=(fun()->ignore(keep payload))::!retained;let rec loop accepted=function []->t:=List.rev accepted|p::rest->
  emit"filter.before";let yes=keep p in emit"filter.after";let accepted=if yes then p::accepted else accepted in t:=List.rev_append accepted rest;loop accepted rest in loop[]!t);
 objects=(fun t->borrowed_table t;emit"objects";[payload;payload]);refs=(fun p->borrow p;emit"refs";17);
 read_i32=(fun _->emit"read_i32";17);write16=(fun _ _->emit"write16");indices=(fun _->emit"indices";[17;19]);poll=(fun p->borrow p;emit"poll";true,false,true);
 wait=(fun _ condition->emit"wait";ignore(condition());emit"wait.after";promise wait_reply pending);
 sleep=(fun _->emit"sleep";promise()sleep_pending)}in
 let watch slot value=Weak.set watched.(slot)0(Some value)in
 let[@inline never] start()=let job=recipe watch emit payload table in match job with
 |Exact(expected,action)->watch 0(Obj.repr action);let value=if original then O.perform(old_ops n)action else N.perform n action in ensure "exact polymorphic done alias"(value==expected);`Value 23
 |Perform action->watch 0(Obj.repr action);`Value(if original then O.perform(old_ops n)action else N.perform n action)
 |Run action->watch 0(Obj.repr action);`Promise(if original then O.run(old_ops n)action else N.run n action)
 |Syscall action->watch 0(Obj.repr action);`Promise(if original then O.syscall(old_ops n)action else N.syscall n action)in
 let answer=try Lwt.with_value key(Some 17)start with e->`Throw(e==error,Printexc.to_string e)in
 let state()=match answer with `Value n->`Value n|`Throw e->`Throw e|`Promise p->match Lwt.state p with
 |Lwt.Return n->`Return n|Lwt.Fail e->`Fail(e==error,Printexc.to_string e)|Lwt.Sleep->`Sleep in
 let before=state()in if lifetimes then emit"lifetime.pending";
 let later=List.rev !retained in retained:=[];
 Lwt.with_value key(Some 99)(fun()->List.iter(fun invoke->try emit"stored.callback";invoke()with e->events:=("stored.throw:"^string_of_bool(e==error),Lwt.get key,observe())::!events)later);
 Lwt.with_value key(Some 99)(fun()->match mode,answer with
 |2,_->if Lwt.is_sleeping pending then Lwt.wakeup wake wait_reply;if Lwt.is_sleeping sleep_pending then Lwt.wakeup sleep_wake()
 |3,_->if Lwt.is_sleeping pending then Lwt.wakeup_exn wake error;if Lwt.is_sleeping sleep_pending then Lwt.wakeup_exn sleep_wake error
 |4,`Promise p->Lwt.cancel p|_->());
 if lifetimes then emit"lifetime.after";
 before,state(),List.rev !events,List.length !table
let done_=S.Events_done 23
let next emit _=emit"next";done_
let watch_next watch next=watch 1(Obj.repr next);next
let perform recipe watch emit p t=Perform(recipe watch emit p t)
let recipes=[
 "exact.done",(fun _ _ p _->let value=ref 7,[|p|]in Exact(value,S.Events_done value));
 "exact.dynamic",(fun w e p _->let value=ref 7,[|p|]in Exact(value,S.Events_arg(7,watch_next w(fun _->e"next";S.Events_done value))));
 "done",perform(fun _ _ _ _->done_);
 "arg",perform(fun w e p t->S.Events_arg(7,watch_next w(next e)));
 "fd",perform(fun w e p t->S.Events_fd(p,7,watch_next w(fun v->ensure"borrowed fd result"(Option.get v==p);next e v)));
 "object",perform(fun w e p t->S.Events_object(p,watch_next w(fun v->ensure"borrowed object result"((match v with S.Object_timer m->m==p|_->false));next e v)));
 "table",perform(fun w e p t->S.Events_table(7,watch_next w(fun v->ensure"borrowed table result"(v==t);next e v)));
 "resource",perform(fun w e p t->S.Events_resource(S.Resource_epoll t,watch_next w(fun v->ensure"borrowed resource result"(v==p);next e v)));
 "make",perform(fun w e p t->S.Events_make(7,p,watch_next w(fun v->ensure"borrowed make result"(v==p);next e v)));
 "install",perform(fun w e p t->S.Events_install(p,p,true,watch_next w(next e)));
 "timespec",perform(fun w e p t->S.Events_timespec(7,watch_next w(next e)));
 "clock",perform(fun w e p t->S.Events_clock(watch_next w(next e)));
 "timer_get",perform(fun w e p t->S.Events_timer_get(p,S.Timer_next,watch_next w(next e)));
 "member",perform(fun w e p t->S.Events_member(t,7,watch_next w(next e)));
 "find",perform(fun w e p t->S.Events_find(t,7,watch_next w(fun v->ensure"borrowed find result"(Option.get v==p);next e v)));
 "entry",perform(fun w e p t->S.Events_entry(7,9,p,11,13,watch_next w(fun v->ensure"borrowed entry result"(v==p);next e v)));
 "entry_object",perform(fun w e p t->S.Events_entry_object(p,watch_next w(fun v->ensure"borrowed entry_object result"(v==p);next e v)));
 "entry_get",perform(fun w e p t->S.Events_entry_get(p,S.Entry_mask,watch_next w(next e)));
 "generation",perform(fun w e p t->S.Events_generation(p,watch_next w(next e)));
 "ready",perform(fun w e p t->S.Events_ready(p,7,watch_next w(next e)));
 "report",perform(fun w e p t->S.Events_report(p,watch_next w(next e)));
 "read32",perform(fun w e p t->S.Events_read32(7,watch_next w(next e)));
 "read64",perform(fun w e p t->S.Events_read64(7,watch_next w(next e)));
 "counter",perform(fun w e p t->S.Events_counter(7,watch_next w(fun v->ensure"borrowed counter result"(v==p);next e v)));
 "counter_get",perform(fun w e p t->S.Events_counter_get(p,watch_next w(next e)));
 "objects",perform(fun w e p t->S.Events_objects(t,watch_next w(fun v->ensure"borrowed objects result"(List.for_all(fun o->o==p)v);next e v)));
 "refs",perform(fun w e p t->S.Events_refs(p,watch_next w(next e)));
 "read_i32",perform(fun w e p t->S.Events_read_i32(7,watch_next w(next e)));
 "indices",perform(fun w e p t->S.Events_indices(7,watch_next w(next e)));
 "zero",perform(fun _ _ p t->S.Events_zero(7,9,done_));
 "notify",perform(fun _ _ p t->S.Events_notify(done_));
 "timer_set",perform(fun _ _ p t->S.Events_timer_set(p,S.Timer_ticks,7,done_));
 "remove",perform(fun _ _ p t->S.Events_remove(t,7,done_));
 "insert",perform(fun _ _ p t->S.Events_insert(t,7,p,done_));
 "entry_set",perform(fun _ _ p t->S.Events_entry_set(p,S.Entry_data,7,done_));
 "write32",perform(fun _ _ p t->S.Events_write32(7,9,done_));
 "write64",perform(fun _ _ p t->S.Events_write64(7,9,done_));
 "counter_set",perform(fun _ _ p t->S.Events_counter_set(p,7,done_));
 "write16",perform(fun _ _ p t->S.Events_write16(7,9,done_));
 "poll",perform(fun w e p _->S.Events_poll(p,watch_next w(fun r wr h->ensure"flat triple values"(r && not wr && h);e"next";done_)));
 "timer_fold",perform(fun w e p _->S.Events_timer_fold([p;p],29,watch_next w(next e)));
 "poll_objects",perform(fun w e p _->S.Events_poll_objects(p,7,[0;1],[],watch_next w(next e)));
 "poll_scan",perform(fun w e p _->S.Events_poll_scan(p,7,0,2,0,watch_next w(next e)));
 "iter",perform(fun w e _ t->let body p=e"body";S.Events_entry_get(p,S.Entry_mask,fun _->e"body.next";S.Events_done())in w 2(Obj.repr body);S.Events_iter(t,body,done_));
 "filter",perform(fun w e _ t->let keep p=e"keep";S.Events_entry_get(p,S.Entry_mask,fun _->e"keep.next";S.Events_done false)in w 2(Obj.repr keep);S.Events_filter(t,keep,done_));
 "nested.iter_filter",perform(fun _ e _ t->S.Events_iter(t,(fun _->S.Events_filter(t,(fun _->e"inner.keep";S.Events_done true),S.Events_done())),done_));
 "nested.filter_iter",perform(fun _ e _ t->S.Events_filter(t,(fun _->S.Events_iter(t,(fun _->e"inner.body";S.Events_done()),S.Events_done true)),done_));
 "nested.filter_filter",perform(fun _ e _ t->S.Events_filter(t,(fun _->S.Events_filter(t,(fun _->e"inner.keep";S.Events_done true),S.Events_done true)),done_));
 "nested.iter_iter",perform(fun _ e _ t->S.Events_iter(t,(fun _->S.Events_iter(t,(fun _->e"inner.body";S.Events_done()),S.Events_done())),done_));
 "dynamic",perform(fun w e p _->S.Events_arg(7,watch_next w(fun _->e"next";S.Events_fd(p,7,fun _->e"second.next";done_))));
 "program.return",(fun _ _ _ _->Run(S.Program_return 23));
 "program.clock",(fun w e _ _->Run(S.Program_clock(watch_next w(fun _->e"next";S.Program_return 23))));
 "program.bound",(fun w e p _->Run(S.Program_timer_bound([p;p],watch_next w(fun _->e"next";S.Program_return 23))));
 "program.wait",(fun w e _ _->let condition=S.Events_arg(7,fun _->e"condition";S.Events_done(Some 17))in w 2(Obj.repr condition);
  Run(S.Program_wait(7,condition,watch_next w(fun reply->e"next";S.Program_return(match reply with S.Wait_ready n->n|S.Wait_timeout->31|S.Wait_dead->37|S.Wait_interrupted->41)))));
 "program.wait.dynamic",(fun w e _ _->Run(S.Program_wait(7,S.Events_done(Some 17),watch_next w(fun _->e"wait.next";S.Program_clock(fun _->e"after.next";S.Program_return 23)))));
 "program.sleep",(fun _ _ _ _->Run(S.Program_sleep 7));
 "program.epoll",(fun _ _ _ t->Run(S.Program_epoll_loop(t,7,2,0,0)));
 "program.poll",(fun _ _ p _->Run(S.Program_poll_loop(p,7,2,[],0)));
 "syscall",(fun w e _ _->Syscall(S.Events_arg(7,watch_next w(fun _->e"next";S.Events_done(S.Program_clock(fun n->e"clock.next";S.Program_return n))))))]
let describe(before,after,events,table)=
 let state x=Marshal.to_string x[]|>String.escaped in
 state before^"/"^state after^" table="^string_of_int table^"\n"^String.concat"\n"(List.map(fun(name,context,alive)->name^"@"^Option.fold~none:"none"~some:string_of_int context^":"^String.concat""(List.map(fun b->if b then"1"else"0")alive))events)
let check_recipe(name,recipe)=
 for mode=0 to 6 do for reply=0 to 3 do
  let _,_,events,_=trial true mode reply max_int recipe in
  for fault=0 to List.length events+1 do
   let old=trial true mode reply fault recipe and fresh=trial false mode reply fault recipe in
   if old<>fresh then failwith(Printf.sprintf"events frozen %s mode%d reply%d fault%d old=%s new=%s"name mode reply fault(describe old)(describe fresh));
   ensure("frozen "^name)(old=fresh)
  done;
  let old=trial ~lifetimes:true true mode reply max_int recipe and fresh=trial ~lifetimes:true false mode reply max_int recipe in
  if old<>fresh then failwith(Printf.sprintf"events lifetime %s mode%d reply%d old=%s new=%s"name mode reply(describe old)(describe fresh));
  ensure("lifetime "^name)(old=fresh)
 done done
let ()=List.iter check_recipe recipes;
 let recipe _ _ _ _=let rec loop n=if n=0 then done_ else S.Events_arg(n,fun _->loop(n-1))in Perform(loop 100001)in
 ensure"100001 dynamic steps"(trial true 0 0 max_int recipe=trial false 0 0 max_int recipe);
 Printf.printf"PASS: %d frozen event executor checks: every action/program, nested unit/bool callbacks, ordered primitive and continuation exceptions, partial filter mutations, aliases/context and retained callbacks, four wait tags, ready/pending/reject/cancel promises, Weak stages and100001 steps.\n%!" !checks
