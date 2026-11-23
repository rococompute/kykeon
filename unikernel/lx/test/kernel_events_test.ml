module E=Kernel_events
module A=Kernel_events_adapter
module R=Ocaml_kernel_events_reference
module P=Kernel_process
module D=Kernel_syscall
open R
module Hashtbl=Stdlib.Hashtbl
module List=Stdlib.List
let effects arg={
 A.arg;fd=(fun p number->Option.map(fun f->f.obj)(R.get_fd p number));
 view=(fun object_->let kind=object_.k in match kind with Epoll table->E.Object_epoll table|Timer _->E.Object_timer kind|_->E.Object_other);
 table=R.Hashtbl.create;
 resource=(function E.Resource_event(count,semaphore,generation)->Event{cnt=count;sema=semaphore;egen=generation}|E.Resource_timer(next,interval,ticks)->Timer{next;interval;ticks}|E.Resource_epoll table->Epoll table);
 make=(fun flags kind->R.mkobj ~fl:flags kind);install=(fun p object_ cloexec->R.install_fd ~cloexec p object_);
 timespec=R.ts_ns;clock=R.mono_ns;zero=(fun address size->R.Guest.memset address 0 size);notify=R.notify;
 timer_get=(fun kind field->match kind with Timer timer->R.get_timer timer field|_->assert false);
 timer_set=(fun kind field value->match kind with Timer timer->R.set_timer timer field value|_->assert false);
 member=R.Hashtbl.mem;find=R.Hashtbl.find_opt;remove=R.Hashtbl.remove;insert=R.Hashtbl.replace;
 entry=(fun ev data eobj last lastgen->{ev;data;eobj;last;lastgen});entry_object=(fun entry->entry.eobj);entry_get=R.get_entry;entry_set=R.set_entry;
 generation=R.gen_of;ready=R.ready_mask;report=R.epi_events;
 read32=Guest.get_u32;read64=Guest.get_u64;write32=Guest.set_u32;write64=Guest.set_u64;
 counter=ref;counter_get=(fun counter-> !counter);counter_set=(fun counter value->counter:=value);
 iter=(fun table body->R.Hashtbl.iter(fun _ entry->body entry)table);
 filter=(fun table keep->R.Hashtbl.filter_map_inplace(fun _ entry->if keep entry then Some entry else None)table);
 objects=(fun table->R.Hashtbl.fold(fun _ entry objects->entry.eobj::objects)table[]);refs=R.get_refs;
 read_i32=Guest.get_i32;write16=Guest.set_u16;indices=(fun count->R.List.init count Fun.id);poll=R.poll_obj;
 wait=(fun _ _->assert false);sleep=R.sleep_ns
}
let action p=function D.Sys_eventfd->E.sys_eventfd p|D.Sys_timer_create->E.sys_timer_create p|D.Sys_timer_set->E.sys_timer_set p|D.Sys_timer_get->E.sys_timer_get()|D.Sys_epoll_create->E.sys_epoll_create p|D.Sys_epoll_ctl->E.sys_epoll_ctl p|_->assert false
let err=function R.Fault->"fault"|R.Foreign n->"foreign:"^string_of_int n|e->Printexc.to_string e
let count=ref 0
type config={args:int array;kind0:int;missing_target:bool;mask:int;data:int;last:int;lastgen:int;generation:int;ready:bool*bool*bool;refs:int;
 interval:int option;value:int option;clock:int;maximum:int;address:int;mutation:int;timer_next:int}
let base={args=[|0;1;1;0x1000;0;0|];kind0=0;missing_target=false;mask=0x80000005;data=0x1234;last=0;lastgen=(-1);generation=3;ready=(true,true,false);refs=1;
 interval=Some 19;value=Some 23;clock=99;maximum=4;address=0x2000;mutation=0;timer_next=97}
let capture ?failure ?(error=R.Fault)c operation original=
 R.failure:=None;R.error:=error;R.hook:=(fun _->());R.events:=[];R.index:=0;R.tables:=[];R.timers:=[];R.entries:=[];R.next_obj:=100;
 Hashtbl.clear Guest.words;Hashtbl.clear Guest.memory;Hashtbl.clear R.timespecs;R.clocks:=[c.clock];
 let timer={next=c.timer_next;interval=89;ticks=83}in ignore(R.timer_id timer);
 let h=Hashtbl.create 8 in ignore(R.table_id h);
 let object_ oid kind={oid;k=kind;fl=11;pos=13;refs=1;gen=c.generation;readiness=c.ready}in
 let target=object_ 2 Other and timerobj=object_ 3(Timer timer)and closed=object_ 4 Other in target.refs<-c.refs;closed.refs<-0;
 let epoll=object_ 1(match c.kind0 with 0->Epoll h|1->Timer timer|_->Other)in
 let entries=List.mapi(fun i object_->{ev=(if i mod 2=0 then c.mask else 0x40000001);data=c.data+i;eobj=object_;last=c.last;lastgen=c.lastgen})[target;timerobj;closed;closed]in
 List.iteri(fun i entry->Hashtbl.replace h(if i=3 then 5 else i+1)entry;ignore(R.entry_id entry))entries;
 let p={process_state=P.initial 7 None(Hashtbl.create 8)()}in
 Hashtbl.replace p.process_state.P.proc_fds 0{obj=epoll;cloexec=false};
 if not c.missing_target then Hashtbl.replace p.process_state.P.proc_fds 1{obj=target;cloexec=false};
 Hashtbl.replace p.process_state.P.proc_fds 4{obj=target;cloexec=false};
 Hashtbl.replace p.process_state.P.proc_fds 2{obj=timerobj;cloexec=true};Hashtbl.replace p.process_state.P.proc_fds 3{obj=closed;cloexec=false};
 let th={proc=p;ctx={Guest.registers=Array.make 40 0}}in Array.iteri(fun i value->th.ctx.registers.(i)<-value)c.args;
 Hashtbl.replace Guest.words 0x1000 c.mask;Hashtbl.replace Guest.words 0x1008 c.data;
 Hashtbl.replace R.timespecs c.args.(2)c.interval;Hashtbl.replace R.timespecs(c.args.(2)+16)c.value;
 let once=ref false and lookups=ref 0 in
 R.hook:=(fun name->match c.mutation,name with
 |1,"ready" when not !once->once:=true;List.iter(fun (entry:R.entry)->entry.ev<-1;entry.last<-0)entries
 |2,"write32"->List.iter(fun (entry:R.entry)->entry.data<-0x9876)entries
 |3,"write64"->List.iter(fun (entry:R.entry)->entry.last<-0x400;entry.ev<-entry.ev lor 0x40000000)entries
 |4,"generation"->target.gen<-target.gen+1;List.iter(fun (entry:R.entry)->entry.last<-0x10)entries
 |5,"entry.set"->List.iter(fun (entry:R.entry)->entry.ev<-entry.ev lor 0x40000000)entries
 |6,"timespec"->timerobj.k<-Other
 |7,"zero"->timerobj.k<-Other;th.ctx.registers.(1)<-1
 |8,"timer.set"->th.ctx.registers.(1)<-1
 |9,"clock"->timer.next<-7;th.ctx.registers.(2)<-0
 |10,"object.new"->th.ctx.registers.(0)<-0x80000;th.ctx.registers.(1)<-0x80000
 |11,"descriptor" when not !once->once:=true;epoll.k<-Other
 |12,"table.member"->Hashtbl.remove h c.args.(2)
 |13,"table.find"->target.gen<-max_int
 |14,"register" when not !once->once:=true;th.ctx.registers.(2)<-99
 |15,"entry.set"->target.readiness<-(false,false,true)
 |16,"read64"->target.gen<-123
 |17,"read64"->Hashtbl.replace Guest.words 0x1000 0x40000001
 |18,"descriptor"->incr lookups;if !lookups=2 then epoll.k<-Other
 |19,"register"->(match !(R.events)with(_, [1],_,_)::_->th.ctx.registers.(2)<-1;th.ctx.registers.(3)<-0x5000|_->())
 |20,"ready" when not !once->once:=true;Hashtbl.replace h 8(List.hd entries)
 |_->());
 R.events:=[];R.index:=0;R.failure:=failure;
 let e=effects(R.reg th)in
 let run()=match operation with
 |`Collect->if original then R.epoll_collect p h c.address c.maximum else A.perform e(E.collect h c.address c.maximum(fun n->E.Events_done n))
 |`Timers->if original then R.timer_deadline[target;timerobj;closed]else A.perform e(E.timer_deadline[target;timerobj;closed](fun n->E.Events_done n))
 |`Sys kind->if original then match Lwt.state(R.syscall th kind)with Lwt.Return n->n|Lwt.Fail error->raise error|Lwt.Sleep->failwith"unexpected blocking event control"
  else A.perform e(action p kind)in
 let result=try Ok(Lwt.with_value R.scope(Some 700)run)with e->Error(err e)in
 let memory=Hashtbl.fold(fun address text xs->(address,text)::xs)Guest.memory[]|>List.sort compare in
 let object_snapshot object_=let kind=match object_.k with Timer timer->`Timer(R.timer_id timer)|Epoll table->`Epoll(R.table_id table)|Event e->`Event(e.cnt,e.sema,e.egen)|Other->`Other in
  object_.oid,kind,object_.fl,object_.pos,object_.refs,object_.gen,object_.readiness in
 let fds=Hashtbl.fold(fun number fd xs->(number,fd.cloexec,object_snapshot fd.obj)::xs)p.process_state.P.proc_fds[]|>List.sort compare in
 let table_snapshot table=Hashtbl.fold(fun number entry xs->(number,R.entry_id entry,entry.ev,entry.data,entry.eobj.oid,entry.last,entry.lastgen)::xs)table[]|>List.sort compare in
 let tables=List.map(fun(table,id)->id,table_snapshot table)!(R.tables)|>List.sort compare in
 let timers=List.map(fun(timer,id)->id,timer.next,timer.interval,timer.ticks)!(R.timers)|>List.sort compare in
 let entries=List.map(fun(entry,id)->id,entry.ev,entry.data,entry.eobj.oid,entry.last,entry.lastgen)!(R.entries)|>List.sort compare in
 result,List.rev !(R.events),(memory,fds,tables,timers,entries,List.map object_snapshot[epoll;target;timerobj;closed],Array.to_list th.ctx.registers,!(R.clocks),!(R.next_obj))
let check ?failure ?error c operation=
 let expected=capture ?failure ?error c operation true in let actual=capture ?failure ?error c operation false in incr count;
 if expected<>actual then begin
  Printf.eprintf"Events mismatch #%d operation=%s mask=%#x mutation=%d maximum=%d failure=%s\n" !count(match operation with `Collect->"collect"|`Timers->"timers"|`Sys D.Sys_epoll_ctl->"ctl"|`Sys D.Sys_timer_set->"timer_set"|`Sys _->"create/get")c.mask c.mutation c.maximum(match failure with None->"none"|Some n->string_of_int n);
  let dump(result,events,_)=Printf.eprintf"result=%s\n"(match result with Ok n->string_of_int n|Error s->s);List.iter(fun(name,values,strings,_)->Printf.eprintf" %s [%s] [%s]\n"name(String.concat","(List.map string_of_int values))(String.concat","strings))events in
  dump expected;dump actual;failwith"event control policy differs"end;expected
let assert_contract label condition=incr count;if not condition then failwith("event control contract: "^label)
let named name events=List.filter(fun(n,_,_,_)->n=name)events
let contracts()=
 let(result,events,_)=check{base with maximum=0}`Collect in
 assert_contract "full output still probes every registration twice"(result=Ok 0&&List.length(named"ready"events)=8&&named"write32"events=[]);
 let(_,events,_)=check{base with maximum=1;mutation=2}`Collect in
 assert_contract "packing reads live data after mask store"(List.for_all(fun(_,values,_,_)->List.nth values 1=0x9876)(named"write64"events));
 let(_,events,_)=check{base with args=[|0;1;4;0x1000;0;0|]}(`Sys D.Sys_epoll_ctl)in
 let probes=List.filter_map(fun(name,_,_,_)->if List.mem name["generation";"read64";"read32"]then Some name else None)events in
 assert_contract "add captures generation then data then mask"(probes=["generation";"read64";"read32"]);
 let(result,events,_)=check{base with args=[|0;2;5;0x1000;0;0|];mutation=19}(`Sys D.Sys_epoll_ctl)in
 assert_contract "missing-target delete uses the fresh fd argument"(result=Ok 0&&List.exists(fun(_,values,_,_)->values=[1;1])(named"table.remove"events));
 let(_,events,_)=check{base with args=[|0;1;5;0x1000;0;0|]}(`Sys D.Sys_epoll_ctl)in
 let registers=List.map(fun(_,values,_,_)->values)(named"register"events)in
 assert_contract "missing-target non-delete never reads event pointer"(registers=[[0];[2];[1]]);
 let(_,events,_)=check{base with args=[|0;2;4;0x1000;0;0|]}(`Sys D.Sys_epoll_ctl)in
 assert_contract "existing-target delete still reads event pointer before op"(List.map(fun(_,values,_,_)->values)(named"register"events)=[[0];[2];[2];[3];[1]]);
 ignore(check{base with args=[|2;0;0x1000;0x2000;0;0|];mutation=6}(`Sys D.Sys_timer_set));
 assert_contract "timer payload survives descriptor-kind replacement"(List.exists(fun(timer,_)->timer.next=122&&timer.interval=19&&timer.ticks=0)!(R.timers));
 let(_,events,_)=check{base with args=[|2;0;0x1000;0;0;0|];value=Some 0}(`Sys D.Sys_timer_set)in
 assert_contract "disarming timer skips flags and clock"(named"clock"events=[]&&not(List.exists(fun(_,values,_,_)->values=[1])(named"register"events)));
 let(_,events,_)=check{base with args=[|0;0x800;0;0;0;0|];mutation=10}(`Sys D.Sys_timer_create)in
 assert_contract "timer creation reads cloexec after object allocation"(List.exists(fun(_,values,_,_)->List.hd values=0x800)(named"object.new"events)&&List.exists(fun(_,values,_,_)->List.nth values 1=1)(named"install"events));
 let(_,events,_)=check{base with args=[|17;0;0;0;0;0|];mutation=10}(`Sys D.Sys_eventfd)in
 assert_contract "eventfd holds initial flags across allocation"(List.exists(fun(_,values,_,_)->List.nth values 1=0)(named"install"events))
let control_cases()=
 let cases=ref[]in let add op c=cases:=(op,c)::!cases in
 let masks=[0;1;4;5;0x10;0x2000;0x80000000;0x80000001;0x80000005;0x40000001;0xc0000005;0xffffffff;min_int;max_int]in
 List.iter(fun mask->List.iter(fun last->List.iter(fun lastgen->List.iter(fun generation->
  for bits=0 to 7 do List.iter(fun maximum->
   add `Collect{base with mask;last;lastgen;generation;maximum;ready=(bits land 1<>0,bits land 2<>0,bits land 4<>0)}
  )[-1;0;1;2;3;4;max_int]done
 )[0;3;min_int;max_int])[-1;0;3;max_int])[0;1;5;0x10;max_int])masks;
 for kind0=0 to 2 do List.iter(fun missing_target->List.iter(fun fd->List.iter(fun operation->List.iter(fun mask->
  add(`Sys D.Sys_epoll_ctl){base with kind0;missing_target;mask;args=[|0;operation;fd;0x1000;0;0|]}
 ) [0;1;0x80000005;0xffffffff;min_int])[-1;0;1;2;3;4;max_int])[-1;0;1;2;4;5;99]) [false;true]done;
 List.iter(fun fd->List.iter(fun flags->List.iter(fun pointer->List.iter(fun out->List.iter(fun interval->List.iter(fun value->
  add(`Sys D.Sys_timer_set){base with args=[|fd;flags;pointer;out;0;0|];interval;value}
 )[None;Some 0;Some 23;Some(-1);Some min_int;Some max_int])[None;Some 0;Some 19;Some(-1);Some min_int;Some max_int])
 [0;0x2000;max_int])[0x1000;min_int;max_int-16]) [0;1;min_int;max_int])[0;2;99];
 List.iter(fun flags->List.iter(fun value->
  add(`Sys D.Sys_eventfd){base with args=[|value;flags;0;0;0;0|]};
  add(`Sys D.Sys_timer_create){base with args=[|value;flags;0;0;0;0|]};
  add(`Sys D.Sys_epoll_create){base with args=[|flags;value;0;0;0;0|]};
  add(`Sys D.Sys_timer_get){base with args=[|99;value;0;0;0;0|]}
 )[0;1;-1;min_int;max_int])[0;1;0x800;0x80000;0x80801;min_int;max_int];
 List.iter(fun timer_next->add `Timers{base with timer_next})[0;1;-1;max_int;min_int];
 List.rev !cases
let large_timer_fold()=
 R.failure:=None;R.hook:=(fun _->());R.events:=[];
 let timer={next=37;interval=0;ticks=0}in let object_={oid=1;k=Timer timer;fl=0;pos=0;refs=1;gen=0;readiness=(false,false,false)}in
 let objects=List.init 200000(fun _->object_)in
 let expected=R.timer_deadline objects in let events=List.rev !(R.events)in R.events:=[];
 let actual=A.perform(effects(fun _->assert false))(E.timer_deadline objects(fun n->E.Events_done n))in
 assert_contract "200k timer-deadline steps"(expected=actual&&events=List.rev !(R.events));R.events:=[]
let ()=
 contracts();let cases=control_cases()in List.iter(fun(op,c)->ignore(check c op))cases;
 let targeted=List.filteri(fun i _->i mod 997=0)cases@
  [`Sys D.Sys_epoll_ctl,{base with args=[|0;1;4;0x1000;0;0|]};`Sys D.Sys_epoll_ctl,{base with args=[|0;2;5;0x1000;0;0|]};
   `Sys D.Sys_epoll_ctl,{base with args=[|0;3;1;0x1000;0;0|]};`Sys D.Sys_timer_set,{base with args=[|2;0;0x1000;0x2000;0;0|]};
   `Sys D.Sys_timer_create,base;`Sys D.Sys_eventfd,base;`Collect,base;`Collect,{base with maximum=0}]in
 List.iter(fun(op,c)->for mutation=0 to 20 do let c={c with mutation}in let(_,events,_)=check c op in
  List.iteri(fun failure _->List.iter(fun error->ignore(check ~failure ~error c op))[R.Fault;R.Foreign 17;Failure"primitive fault"])events
 done)targeted;
 let rng=Random.State.make[|0x45564e54;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do let op,c=List.nth cases(Random.State.int rng(List.length cases))in
  ignore(check{c with mutation=Random.State.int rng 21;mask=word();last=word();lastgen=word();generation=word();data=word();clock=word();address=word();timer_next=word()}op)
 done;
 large_timer_fold();
 Printf.printf"PASS: %d event/epoll/timer control comparisons match original OCaml: registration and delete quirks, live fields, packing/probes after capacity, edge/oneshot masks, timer capture/clock order, words, faults and200k timer steps.\n" !count

(* Each run builds independent handles. The oracle above is the frozen native
   handler; this harness compares promise phases before advancing fake time. *)
type waiting={wc:config;wk:D.syscall_kind;wt:int option;wclocks:int list;wslots:(int*int)list;
 wdelay:bool;wcancel:int option;wreject:bool;woutcomes:[`Timeout|`Dead|`Intr]list;wready:int;wm:int}
let waiting_base={wc={base with args=[|0;0x2000;4;0x3000;0x4000;0|];ready=(false,false,false);mask=1};
 wk=D.Sys_epoll_wait false;wt=Some 10;wclocks=[0;1;2;10];wslots=[1,5;2,5;-1,5;99,5];
 wdelay=false;wcancel=None;wreject=false;woutcomes=[`Timeout;`Intr];wready=2;wm=0}
let waiting_action p=function D.Sys_epoll_wait legacy->E.sys_epoll_wait p legacy|D.Sys_ppoll->E.sys_ppoll p|D.Sys_pselect->E.sys_pselect()|_->assert false
let capture_wait ?failure ?(error=R.Fault)w original=
 let c=w.wc in
 R.failure:=None;R.error:=error;R.hook:=(fun _->());R.events:=[];R.index:=0;R.tables:=[];R.timers:=[];R.entries:=[];R.next_obj:=100;
 Hashtbl.clear Guest.words;Hashtbl.clear Guest.memory;Hashtbl.clear R.timespecs;R.clocks:=w.wclocks;
 R.wait_calls:=0;R.wait_delay:=w.wdelay;R.wait_error:=(if w.wreject then Some(R.Foreign 41)else None);R.outcomes:=w.woutcomes;R.pending:=[];
 let timer={next=c.timer_next;interval=89;ticks=83}in ignore(R.timer_id timer);
 let h=Hashtbl.create 8 in ignore(R.table_id h);
 let object_ oid kind={oid;k=kind;fl=11;pos=13;refs=1;gen=c.generation;readiness=c.ready}in
 let target=object_ 2 Other and timerobj=object_ 3(Timer timer)and closed=object_ 4 Other in target.refs<-c.refs;closed.refs<-0;
 let epoll=object_ 1(match c.kind0 with 0->Epoll h|1->Timer timer|_->Other)in
 let entries=List.mapi(fun i o->{ev=c.mask;data=c.data+i;eobj=o;last=c.last;lastgen=c.lastgen})[target;timerobj;closed]in
 List.iteri(fun i entry->Hashtbl.replace h(i+1)entry;ignore(R.entry_id entry))entries;
 let p={process_state=P.initial 7 None(Hashtbl.create 8)()}in
 List.iter(fun(number,obj)->Hashtbl.replace p.process_state.P.proc_fds number{obj;cloexec=false})[0,epoll;1,target;2,timerobj;3,closed;-1,timerobj];
 let th={proc=p;ctx={Guest.registers=Array.make 40 0}}in Array.iteri(fun i value->th.ctx.registers.(i)<-value)c.args;
 List.iteri(fun i(fd,events)->let address=c.args.(0)+8*i in Hashtbl.replace Guest.words address fd;Hashtbl.replace Guest.words(address+4)events)w.wslots;
 List.iter(fun address->Hashtbl.replace R.timespecs address w.wt)[c.args.(2);c.args.(3);c.args.(4)];
 let once=ref false and reads=ref 0 in
 R.hook:=(fun name->
  if name="wait"&&w.wready>0&& !(R.wait_calls)>=w.wready then(target.readiness<-(true,true,false);timerobj.readiness<-(true,true,false));
  match w.wm,name with
  |1,"wait"->timer.next<-1
  |2,"wait"->List.iter(fun (entry:R.entry)->entry.ev<-5;entry.last<-0;entry.lastgen<-(-1))entries;target.gen<-target.gen+1
  |3,"wait"->Hashtbl.replace Guest.words c.args.(0) 2;Hashtbl.replace Guest.words(c.args.(0)+4)4;timerobj.readiness<-(false,true,false)
  |4,"wait"->Hashtbl.replace p.process_state.P.proc_fds 1{obj=timerobj;cloexec=true};timerobj.readiness<-(true,true,true)
  |5,"wait"->timerobj.k<-Other
  |6,"wait"->target.refs<-0;Hashtbl.replace h 7{ev=1;data=71;eobj=target;last=0;lastgen=(-1)}
  |7,"write32"->List.iter(fun(entry:R.entry)->entry.data<-0x9876;entry.ev<-0x40000001)entries
  |8,"write16"->Hashtbl.replace Guest.words(c.args.(0)+8)1;target.readiness<-(true,false,true)
  |9,"read_i32"->incr reads;if !reads=List.length w.wslots+1 then Hashtbl.replace Guest.words(c.args.(0)+4)4
  |10,"timespec"->th.ctx.registers.(1)<-0;th.ctx.registers.(2)<-0
  |11,"clock" when not !once->once:=true;timer.next<-1;target.refs<-0
  |12,"wait.resume"->target.readiness<-(true,true,false);timerobj.readiness<-(true,true,false)
  |13,"wait"->timer.next<-min_int;th.ctx.registers.(0)<-99;th.ctx.registers.(1)<-0
  |14,"table.filter"->target.refs<-0;timerobj.refs<-0
  |15,"refs" when not !once->once:=true;closed.refs<-1
  |16,"read32"->Hashtbl.remove p.process_state.P.proc_fds 1
  |17,"poll"->target.readiness<-(false,false,true);Hashtbl.replace Guest.words(c.args.(0)+4)0
  |18,"wait.resume"->timerobj.k<-Other;target.refs<-0
  |_->());
 R.events:=[];R.index:=0;R.failure:=failure;
 let marker name strings=R.events:=(name,[],strings,Lwt.get R.scope)::!(R.events)in
 let old_async= !(Lwt.async_exception_hook)in Lwt.async_exception_hook:=(fun e->marker"driver.async"[err e]);
 let stages=ref[]in let stage p=let state=match Lwt.state p with Lwt.Sleep->`Sleep|Lwt.Return n->`Return n|Lwt.Fail e->`Fail(err e)in stages:=state::!stages;state in
 let result=try
  let promise=Lwt.with_value R.scope(Some 700)(fun()->if original then R.wait_syscall th w.wk else
   let e={(effects(R.reg th))with A.wait=(fun deadline condition->R.wait_until ~deadline th condition)}in A.syscall e(waiting_action p w.wk))in
  let rec drive advances cancelled=match stage promise with
   |`Return _|`Fail _->()
   |`Sleep->if advances>100 then failwith"fake wait did not converge"else
    if w.wcancel=Some advances&&not cancelled then(Lwt.with_value R.scope(Some 999)(fun()->marker"driver.cancel"[];Lwt.cancel promise);drive advances true)
    else(match !(R.pending)with []->failwith"sleep without resolver"|wake::rest->R.pending:=rest;
     Lwt.with_value R.scope(Some 999)(fun()->marker"driver.wake"[];wake());drive(advances+1)cancelled)in
  drive 0 false;`Promise
 with e->`Thrown(err e)in
 Lwt.async_exception_hook:=old_async;
 let obj o=o.oid,(match o.k with Timer t->`Timer(R.timer_id t)|Epoll h->`Epoll(R.table_id h)|Event e->`Event(e.cnt,e.sema,e.egen)|Other->`Other),o.fl,o.pos,o.refs,o.gen,o.readiness in
 let sorted_fold table fn=Hashtbl.fold fn table[]|>List.sort compare in
 let words=sorted_fold Guest.words(fun a v xs->(a,v)::xs)and memory=sorted_fold Guest.memory(fun a v xs->(a,v)::xs)in
 let fds=sorted_fold p.process_state.P.proc_fds(fun fd f xs->(fd,f.cloexec,obj f.obj)::xs)in
 let tables=List.map(fun(h,id)->id,sorted_fold h(fun fd e xs->(fd,R.entry_id e,e.ev,e.data,e.eobj.oid,e.last,e.lastgen)::xs))!(R.tables)|>List.sort compare in
 let timers=List.map(fun(t,id)->id,t.next,t.interval,t.ticks)!(R.timers)|>List.sort compare in
 let entries=List.map(fun(e,id)->id,e.ev,e.data,e.eobj.oid,e.last,e.lastgen)!(R.entries)|>List.sort compare in
 (result,List.rev !stages),List.rev !(R.events),(words,memory,fds,tables,timers,entries,List.map obj[epoll;target;timerobj;closed],Array.to_list th.ctx.registers,!(R.clocks),!(R.outcomes),!(R.wait_calls),!(R.index))
let check_wait ?failure ?error w=
 let expected=capture_wait ?failure ?error w true in let actual=capture_wait ?failure ?error w false in incr count;
 if expected<>actual then begin
  Printf.eprintf"Wait mismatch #%d kind=%s mutation=%d delay=%b failure=%s\n" !count(match w.wk with D.Sys_epoll_wait true->"epoll_old"|D.Sys_epoll_wait false->"epoll"|D.Sys_ppoll->"ppoll"|_->"pselect")w.wm w.wdelay(match failure with None->"none"|Some n->string_of_int n);
  let dump((result,stages),events,_)=Printf.eprintf"result=%s stages=%s\n"(match result with `Promise->"promise"|`Thrown s->"thrown:"^s)(String.concat","(List.map(function `Sleep->"sleep"|`Return n->"return:"^string_of_int n|`Fail e->"fail:"^e)stages));
   List.iter(fun(name,values,strings,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int values))(String.concat","strings)(match scope with None->"none"|Some n->string_of_int n))events in
  dump expected;dump actual;failwith"wait policy differs"end;expected
let wait_contracts()=
 let base=waiting_base in
 let((_,stages),events,_)=check_wait{base with wdelay=true;wready=0;wm=12}in
 assert_contract"epoll is pending before resume and continuation keeps caller scope"(List.hd stages=`Sleep&&List.exists(function `Return n->n>0|_->false)stages&&List.for_all(fun(n,_,_,scope)->String.starts_with ~prefix:"driver." n||scope=Some 700)events);
 let ppoll={base with wk=D.Sys_ppoll;wc={base.wc with args=[|0x5000;2;0x3000;0;0;0|]};wslots=[1,5;2,5]}in
 let deadlines events=List.map(fun(_,values,_,_)->List.hd values)(named"wait"events)in
 let(_,events,_)=check_wait{base with wm=1;woutcomes=[`Timeout];wready=3}in
 assert_contract"epoll retains initial timer bound across retries"(deadlines events=[10;10;10]);
 let(_,events,_)=check_wait{ppoll with wm=1;woutcomes=[`Timeout];wready=3}in
 assert_contract"ppoll refreshes bound of captured timers on every retry"(deadlines events=[10;1;1]);
 let(_,events,_)=check_wait{base with wt=Some 0}in
 assert_contract"zero epoll timeout still filters and folds timer before collecting"(named"table.filter"events<>[]&&named"timer.get"events<>[]&&named"clock"events<>[]&&named"wait"events=[]);
 let(_,events,_)=check_wait{ppoll with wt=Some 0}in
 assert_contract"zero ppoll timeout collects objects but skips timer fold"(named"indices"events<>[]&&named"read_i32"events<>[]&&named"clock"events<>[]&&named"timer.get"events=[]&&named"wait"events=[]);
 let((result,_),events,_)=check_wait{ppoll with wc={ppoll.wc with args=[|0x5000;-1;0x3000;0;0;0|]}}in
 assert_contract"negative poll count fails List.init after timeout before memory"(result=`Thrown"Invalid_argument(\"List.init\")"&&named"timespec"events<>[]&&named"indices"events<>[]&&named"read_i32"events=[]);
 let((_,stages),events,_)=check_wait{ppoll with wdelay=true;wready=0;wcancel=Some 0}in
 assert_contract"pending ppoll cancellation reaches wait task"(stages=[`Sleep;`Fail"Lwt.Resolution_loop.Canceled"]||stages=[`Sleep;`Fail"Lwt.Canceled"]);
 assert_contract"cancellation calls native wait hook"(named"wait.cancel"events<>[]&&named"wait.resume"events=[]);
 let select={base with wk=D.Sys_pselect;wdelay=true;wcancel=Some 0}in
 let((_,stages),events,_)=check_wait select in
 assert_contract"pselect map remains cancellable and reads only arg4"(List.hd stages=`Sleep&&List.length stages=2&&List.map(fun(_,v,_,_)->v)(named"register"events)=[[4]]&&named"sleep.cancel"events<>[]);
 let((_,stages),events,_)=check_wait{select with wt=None}in
 assert_contract"pselect absent timespec returns enosys without sleep"(stages=[`Return(-38)]&&named"sleep"events=[]);
 let primitive_number events wanted occurrence=
  let rec find index seen=function []->failwith("missing primitive "^wanted)|(name,_,_,_)::rest->
   if String.starts_with ~prefix:"driver." name then find index seen rest
   else if name=wanted&&seen=occurrence then index else find(index+1)(if name=wanted then seen+1 else seen)rest in find 0 0 events in
 let immediate={base with wready=0;woutcomes=[`Timeout;`Intr]}in
 let(_,events,_)=check_wait immediate in let failure=primitive_number events "clock" 1 in
 let((result,stages),_,_)=check_wait ~failure immediate in
 assert_contract"resolved wait continuation fault throws synchronously"(result=`Thrown"fault"&&stages=[]);
 let delayed={immediate with wdelay=true}in
 let(_,events,_)=check_wait delayed in let failure=primitive_number events "clock" 1 in
 let((result,stages),_,_)=check_wait ~failure delayed in
 assert_contract"pending wait continuation fault rejects returned promise"(result=`Promise&&stages=[`Sleep;`Fail"fault"]);
 let((result,stages),_,_)=check_wait{immediate with wreject=true}in
 assert_contract"primitive rejected wait remains a failed promise"(result=`Promise&&stages=[`Fail"foreign:41"]);
 let((result,stages),_,_)=check_wait{select with wreject=true}in
 assert_contract"pselect failed sleep remains a failed mapped promise"(result=`Promise&&stages=[`Fail"foreign:41"]);
 let long={base with wt=None;woutcomes=[`Timeout];wready=5000;wclocks=[0]}in
 let(_,events,_)=check_wait long in assert_contract"epoll retries beyond fixed fuel"(List.length(named"wait"events)=5000);
 ignore(check_wait{ppoll with wt=None;woutcomes=[`Timeout];wready=5000;wclocks=[0]});
 ppoll
let ()=
 let ppoll=wait_contracts()in let base=waiting_base in
 let cases=ref[]in let add w=cases:=w::!cases in
 List.iter(fun template->List.iter(fun timeout->List.iter(fun delay->List.iter(fun outcome->List.iter(fun ready->List.iter(fun mutation->
  add{template with wt=timeout;wdelay=delay;woutcomes=[outcome];wready=ready;wm=mutation;wclocks=[0;max_int]}
 )[0;1;2;3;4;5;6;7;8;9;10;11;12;13;14;15;16;17;18])[0;1;2])[`Dead;`Intr;`Timeout])[false;true])[None;Some 0;Some(-1);Some 10;Some min_int;Some max_int])
 [base;{base with wk=D.Sys_epoll_wait true;wc={base.wc with args=[|0;0x2000;4;0;0;0|]}};
  {base with wk=D.Sys_epoll_wait true;wc={base.wc with args=[|0;0x2000;4;-1;0;0|]}};ppoll;{base with wk=D.Sys_pselect}];
 List.iter(fun bits->List.iter(fun mask->List.iter(fun maximum->List.iter(fun count_slots->
  let ready=bits land 1<>0,bits land 2<>0,bits land 4<>0 in
  add{base with wt=Some 0;wc={base.wc with ready;mask;args=[|0;max_int-8;maximum;0;0;0|]}};
  add{ppoll with wt=Some 0;wc={ppoll.wc with ready;args=[|min_int+8;count_slots;0x3000;0;0;0|]};wslots=[-1,mask;99,mask;1,mask;2,mask]}
 )[-1;0;1;2;4])[-1;0;1;2;4;max_int])[0;1;4;5;0xffff;0x10000;0x80000001;0xc0000005;min_int;max_int])[0;1;2;3;4;5;6;7];
 List.iter(fun template->List.iter(fun delay->List.iter(fun reject->List.iter(fun cancel->List.iter(fun ready->
  add{template with wdelay=delay;wreject=reject;wcancel=cancel;wready=ready;woutcomes=[`Timeout;`Intr]}
 )[0;1;2])[None;Some 0;Some 1])[false;true])[false;true])[base;ppoll;{base with wk=D.Sys_pselect}];
 List.iter(fun kind0->List.iter(fun fd->add{base with wc={base.wc with kind0;args=[|fd;0x2000;4;0x3000;0;0|]}})[0;1;99])[1;2];
 List.iter(fun timeout_word->List.iter(fun clock->List.iter(fun ready->
  add{base with wk=D.Sys_epoll_wait true;wc={base.wc with args=[|0;min_int;0;timeout_word;0;0|]};wready=ready;wclocks=[clock;max_int];woutcomes=[`Timeout;`Intr]}
 )[0;1])[0;1;-1;min_int;max_int])[0;1;-1;0x7fffffff;0x80000000;0xffffffff;0x100000000;0x100000001;min_int;max_int];
 List.iter(fun fd->List.iter(fun mask->List.iter(fun ready->List.iter(fun clock->
  add{ppoll with wc={ppoll.wc with args=[|max_int-3;2;min_int;0;0;0|];ready};wslots=[fd,mask;2,mask];wclocks=[clock;max_int];woutcomes=[`Timeout;`Intr]}
 )[min_int;max_int])[(false,false,false);(true,true,true)])[0;5;0xffff;0x10000;min_int;max_int])[-1;0;1;2;99;0xffffffff;0x100000001;min_int;max_int];
 List.iter(fun w->ignore(check_wait w))(List.rev !cases);
 let targeted=List.filteri(fun i _->i mod 311=0)(List.rev !cases)@
  List.concat_map(fun w->List.init 19(fun wm->{w with wm}))[{base with wdelay=true;wready=0;wm=12};{ppoll with wdelay=true;wready=0;wm=12};
    {base with wdelay=true;wcancel=Some 0;wready=0};{ppoll with wdelay=true;wcancel=Some 0;wready=0};{base with wk=D.Sys_pselect;wdelay=true};
    {base with woutcomes=[`Timeout];wready=3};{ppoll with woutcomes=[`Timeout];wready=3}]in
 List.iter(fun w->let(_,events,_)=check_wait w in
  let primitives=List.filter(fun(name,_,_,_)->not(String.starts_with ~prefix:"driver." name))events in
  List.iteri(fun failure _->List.iter(fun error->ignore(check_wait ~failure ~error w))[R.Fault;R.Foreign 17;Failure"wait fault"])primitives)targeted;
 Printf.printf"PASS: %d total event/timer/epoll/poll/select comparisons, including pending/failed/thrown phases, cancellation, saved Lwt scope, nativeword wrap, captured versus fresh timer bounds, live scans, injected prefixes and5000 unbounded retries.\n" !count
