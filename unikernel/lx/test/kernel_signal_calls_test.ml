module S=Kernel_signal_calls
module A=Kernel_signal_calls
module R=Ocaml_kernel_signal_calls_reference
module D=Kernel_syscall
open R
let effects arg={
 A.arg;process_member=R.process_member;process_find=R.process_find;same=R.same;pid=R.get_pid;threads=R.get_threads;tid=R.get_tid;
 pending=R.get_pending;pending_set=R.set_pending;append_pending=R.append;filter_pending=R.filter;interrupt=R.get_interrupt;interrupt_call=R.call_interrupt;notify=R.notify;exit=R.proc_exit;
 lookup=R.lookup;replace=R.replace;peek=Guest.peek;poke=Guest.poke;clear_memory=(fun address length->Guest.memset address 0 length);hi=Mem.get_hi;
 read32=Guest.get_u32;read64=Guest.get_u64;write32=Guest.set_u32;write64=Guest.set_u64;mask=R.get_mask;mask_set=R.set_mask;
 stack=R.get_stack;stack_set=(fun t pointer flags size->R.set_stack t(pointer,flags,size));wait=(fun(t:R.thread)->R.wait_until t(fun()->None));
 get=(fun t index->Guest.get t.ctx index);set=(fun t index value->Guest.set t.ctx index value);deliver=(fun t number code address->R.deliver t number ~code ~addr:address);
 timespec=R.ts_ns;sleep=R.sleep_ns;sigreturn=R.sigreturn
}
let action p t=function
 |D.Sys_signal(tgkill,kill)->S.sys_signal p tgkill kill|D.Sys_sigaction->S.sys_sigaction p|D.Sys_invalid_sigprocmask->S.sys_invalid_sigprocmask Guest.high_base
 |D.Sys_sigprocmask->S.sys_sigprocmask t|D.Sys_sigaltstack->S.sys_sigaltstack t|D.Sys_sigsuspend->S.sys_sigsuspend t
 |D.Sys_sigpending->S.sys_sigpending()|D.Sys_sigtimedwait->S.sys_sigtimedwait()|D.Sys_sigreturn->S.sys_sigreturn t|_->raise(Harness_failure"unsupported Source fixture action")
module String=Stdlib.String
let count=ref 0
let error=function Guest.Fault->"guest-fault"|Foreign n->"foreign:"^string_of_int n|Harness_failure _ as e->raise e|e->Printexc.to_string e
let named name events=List.filter(fun(n,_,_,_)->n=name)events
type case={kind:D.syscall_kind;args:int array;mask:int;stack:int*int*int;numbers:int list;bits:int;newstack:int*int*int;interrupt:bool;
 member0:bool;member1:bool;entry:string option;input:string;hi:int;timeout:int option;wait:delivery;sleep:delivery;delivered:bool;frame:int;
 mutation:int;wake_mutation:int;cancel:bool;observe_pending:bool;repeat_threads:int}
let base={kind=D.Sys_signal(false,false);args=[|31;10;0x2000;0;0;0|];mask=0x55;stack=(0x8000,2,0x1000);numbers=[2;9;10];bits=0x101;
 newstack=(0x9000,1,0x2000);interrupt=true;member0=true;member1=true;entry=Some(String.make 32 'x');input=String.make 32 'n';hi=0x100000;timeout=Some 19;
 wait=Now;sleep=Now;delivered=true;frame=0x5000;mutation=0;wake_mutation=0;cancel=false;observe_pending=false;repeat_threads=0}
let capture ?failure ?(fault=Guest.Fault)c original=
 R.fault_at:=None;R.fault:=fault;R.hook:=(fun _->());R.events:=[];R.index:=0;R.pending:=[];R.tables:=[];R.interrupts:=0;R.wait_mode:=c.wait;R.sleep_mode:=c.sleep;
 R.delivered:=c.delivered;R.frame_address:=c.frame;R.Mem.hi:=c.hi;Hashtbl.clear Guest.words;Hashtbl.clear Guest.bytes;Hashtbl.clear R.timespecs;Hashtbl.clear R.procs;
 let table0=Hashtbl.create 8 and table1=Hashtbl.create 8 and table2=Hashtbl.create 8 in List.iter(fun table->ignore(R.table_id table))[table0;table1;table2];
 Option.iter(fun bytes->List.iter(fun number->Hashtbl.replace table0 number bytes)[0;1;2;9;10;15;31])c.entry;
 Hashtbl.replace table2 10"replacement";
 let process pid table={process_state={Process.proc_pid=pid;proc_threads=[];proc_sigact=table};status=None}in let p0=process 7 table0 and p1=process 13 table1 in
 let thread tid p={tid;proc=p;ctx={Guest.id=tid;regs=Array.make 40 0};sigmask=c.mask;altstack=c.stack;pending=c.numbers;interrupt=None}in
 let t0=thread 31 p0 and t1=thread 32 p0 and t2=thread 33 p0 and t3=thread 99 p1 in
 let threads=[t0;t1;t2;t3]in
 if c.interrupt then List.iter(fun(t:R.thread)->t.interrupt<-Some(fun()->incr R.interrupts;R.emit"interrupt.callback"[t.tid][]))threads;
 p0.process_state<-{p0.process_state with Process.proc_threads=(if c.repeat_threads>0 then List.init c.repeat_threads(fun _->t0)else[t0;t1;t2])};p1.process_state<-{p1.process_state with Process.proc_threads=[t3]};
 if c.member0 then Hashtbl.replace R.procs 7 p0;if c.member1 then Hashtbl.replace R.procs 13 p1;
 Array.iteri(fun i value->t0.ctx.regs.(i)<-value)c.args;
 let pointer=c.args.(0)in let sp,flags,size=c.newstack in
 Hashtbl.replace Guest.words pointer c.bits;Hashtbl.replace Guest.words(pointer+8)flags;Hashtbl.replace Guest.words(pointer+16)size;
 if c.kind=D.Sys_sigaltstack then Hashtbl.replace Guest.words pointer sp;
 Hashtbl.replace Guest.words c.args.(1)c.bits;Hashtbl.replace Guest.bytes c.args.(1)c.input;
 Hashtbl.replace R.timespecs c.args.(2)c.timeout;
 let once=ref false and masks=ref 0 and pendings=ref 0 and argzeros=ref 0 in
 R.hook:=(fun name->match c.mutation,name with
 |1,"register"->t0.proc<-p1
 |2,"register"->(match !(R.events)with(_,[_;1],_,_)::_->t0.ctx.regs.(2)<-0x3000;t0.sigmask<-0x456|_->())
 |3,"read64"->t0.sigmask<-0x777;t0.ctx.regs.(0)<-t0.ctx.regs.(0)+8
 |4,"mask"->incr masks;if !masks=2 then t0.pending<-[15;9];t0.sigmask<-0
 |5,"mask_set"->t0.pending<-[2;9;10]
 |6,"pending"->incr pendings;if !pendings=2 then List.iter(fun(t:R.thread)->t.pending<-[15;16])threads
 |7,"pending_set"->List.iter(fun(t:R.thread)->t.interrupt<-None)threads
 |8,"interrupt"->List.iter(fun(t:R.thread)->t.interrupt<-Some(fun()->incr R.interrupts))threads
 |9,"peek"->p0.process_state<-{p0.process_state with Process.proc_sigact=table2}
 |10,"write64"->t0.altstack<-(0x123,0x456,0x789)
 |11,"register"->(match !(R.events)with(_,[_;0],_,_)::_->incr argzeros;if !argzeros>1 then t0.ctx.regs.(0)<-t0.ctx.regs.(0)+8|_->())
 |12,"stack"->t0.ctx.regs.(1)<-0x7000;t0.altstack<-(0x111,0x222,0x333)
 |13,"wait"->t0.proc<-p1;t0.pending<-[10;9];t0.sigmask<-max_int
 |14,"read32"->t0.ctx.regs.(0)<-t0.ctx.regs.(0)+8
 |15,"deliver"->t0.proc<-p1
 |16,"timespec"->t0.ctx.regs.(2)<-0
 |17,"hi"->R.Mem.hi:=0
 |18,"process_find"->Hashtbl.remove R.procs c.args.(0)
 |19,"same"->p0.process_state<-{p0.process_state with Process.proc_threads=[t2;t1;t0]}
 |20,"tid"->p0.process_state<-{p0.process_state with Process.proc_threads=[]}
 |21,"pending" when not !once->once:=true;List.iter(fun(t:R.thread)->t.pending<-[77])threads
 |22,"register"->(match !(R.events)with(_,[_;2],_,_)::_->t0.sigmask<-t0.sigmask+1|_->())
 |23,"write32"->t0.ctx.regs.(1)<-0x6000
 |24,"filter"->t0.pending<-[100;101]
 |25,"append"->List.iter(fun(t:R.thread)->t.pending<-[100;101])threads
 |26,"mask"->t0.sigmask<-(if t0.sigmask=0 then max_int else 0)
 |27,"notify"->t0.proc<-p1
 |28,"set_register"->t0.proc<-p1
 |29,"lookup"->Hashtbl.remove p0.process_state.Process.proc_sigact c.args.(0)
 |30,"sleep"->raise(Foreign 17)
 |_->());
 let marker name texts=R.events:=(name,[],texts,Lwt.get R.scope)::!(R.events)in
 let old_async= !(Lwt.async_exception_hook)in Lwt.async_exception_hook:=(fun e->match e with Harness_failure _->raise e|_->marker"driver.async"[error e]);
 R.events:=[];R.index:=0;R.fault_at:=failure;
 let stages=ref[]and observed=ref false in
 let drive promise=
  let rec go advances cancelled=
   let state=match Lwt.state promise with Lwt.Sleep->`Sleep|Lwt.Return n->`Return n|Lwt.Fail e->`Fail(error e)in stages:=state::!stages;
   match state with `Return _|`Fail _->()|`Sleep->if c.observe_pending&&(not c.cancel||cancelled)then(observed:=true;marker"driver.observe_pending"[])else
    if advances>4 then raise(Harness_failure"signal driver exceeded one scripted wait")else
    if c.cancel&&not cancelled then(Lwt.with_value R.scope(Some 999)(fun()->marker"driver.cancel"[];Lwt.cancel promise);go advances true)
    else match !(R.pending)with []->raise(Harness_failure"signal promise pending without resolver")|(label,wake)::rest->R.pending:=rest;
     Lwt.with_value R.scope(Some 999)(fun()->marker"driver.wake"[label];
      (match c.wake_mutation with 1->t0.proc<-p1;t0.pending<-[9;10]|2->t0.sigmask<-max_int;t0.pending<-[2;9]|3->t0.sigmask<-0;t0.pending<-[10;10;9]|4->t0.ctx.regs.(2)<-0x6000|_->());wake());go(advances+1)cancelled in go 0 false in
 let outcome=try Lwt.with_value R.scope(Some 700)(fun()->drive(if original then R.syscall t0 c.kind else A.perform(effects(R.reg t0))(action p0 t0 c.kind)));
  if !observed then `Observed_pending else `Promise
 with Harness_failure _ as e->Lwt.async_exception_hook:=old_async;raise e|e->`Thrown(error e)in Lwt.async_exception_hook:=old_async;
 let sorted table=Hashtbl.fold(fun k v xs->(k,v)::xs)table[]|>List.sort compare in
 let tables=List.map(fun(table,id)->id,sorted table)!(R.tables)|>List.sort compare in
 let process p=p.process_state.Process.proc_pid,List.map(fun(t:R.thread)->t.tid)p.process_state.proc_threads,R.table_id p.process_state.proc_sigact,p.status in
 let thread t=t.tid,t.proc.process_state.Process.proc_pid,t.sigmask,t.altstack,t.pending,Option.is_some t.interrupt,Array.to_list t.ctx.regs in
 let procs=Hashtbl.fold(fun id p xs->(id,process p)::xs)R.procs[]|>List.sort compare in
 (outcome,List.rev !stages),List.rev !(R.events),(process p0,process p1,List.map thread threads,tables,procs,sorted Guest.words,sorted Guest.bytes,!(R.interrupts),!(R.Mem.hi),List.map fst !(R.pending),!(R.index))
let check ?failure ?fault c=
 let expected=capture ?failure ?fault c true in let actual=capture ?failure ?fault c false in incr count;
 if expected<>actual then begin
  Printf.eprintf"Signal calls mismatch #%d mutation=%d mask=%#x failure=%s\n" !count c.mutation c.mask(match failure with None->"none"|Some n->string_of_int n);
  let dump((outcome,stages),events,_)=Printf.eprintf"%s stages=%s\n"(match outcome with `Promise->"promise"|`Observed_pending->"pending"|`Thrown e->"thrown:"^e)
   (String.concat","(List.map(function `Sleep->"sleep"|`Return n->"return:"^string_of_int n|`Fail e->"fail:"^e)stages));
   List.iter(fun(name,values,texts,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int values))(String.concat","texts)(match scope with None->"none"|Some n->string_of_int n))events in dump expected;dump actual;failwith"signal syscall policy differs"end;expected
let ()=ignore(check base);ignore(check{base with kind=D.Sys_sigaltstack;args=[|0x1000;0x2000;0;0;0;0|]});ignore(check{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];wait=Later});
 ()
let contract label value=incr count;if not value then failwith("signal syscall contract: "^label)
let contracts()=
 let(_,events,_)=check{base with kind=D.Sys_signal(true,false);args=[|999;31;10;0;0;0|]}in
 contract"tgkill ignores arg0 and evaluates signal before tid"(List.map(fun(_,values,_,_)->List.nth values 1)(named"register"events)=[2;1]);
 let(_,events,_)=check base in contract"ordinary signal reads signo before signed pid"(List.map(fun(_,v,_,_)->List.nth v 1)(named"register"events)=[1;0]);
 let(_,events,_)=check{base with kind=D.Sys_signal(false,true);args=[|7;10;0;0;0;0|]}in
 contract"kill of self chooses oldest thread"(List.map(fun(_,v,_,_)->List.hd v)(named"interrupt"events)=[33]);
 let(_,events,_)=check{base with args=[|13;9;0;0;0;0|]}in contract"fatal signal to another process exits directly"(List.map(fun(_,v,_,_)->v)(named"exit"events)=[[13;9]]&&named"notify"events=[]);
 let(_,events,_)=check base in contract"duplicate pending signal still interrupts and notifies"(named"pending_set"events=[]&&named"interrupt_call"events<>[]&&named"notify"events<>[]);
 let(_,events,_)=check{base with kind=D.Sys_sigaction;args=[|10;0x1000;0x2000;0;0;0|];mutation=9}in
 contract"new sigaction resolves live table after peek"(List.exists(fun(_,v,_,_)->List.hd v=3)(named"replace"events));
 let(_,events,_)=check{base with kind=D.Sys_sigprocmask;args=[|0;0;0x2000;0;0;0|];mutation=22}in
 contract"old mask value is read before output-pointer register reread"(List.map(fun(_,v,_,_)->v)(named"write64"events)=[[0x2000;0x56]]);
 let(_,events,_)=check{base with kind=D.Sys_sigaltstack;args=[|0x1000;0x2000;0;0;0;0|];mutation=10}in
 contract"altstack reads size then flags then pointer after writing old ABI"(List.map(fun(n,v,_,_)->n,List.hd v)(List.filter(fun(n,_,_,_)->n="read32"||n="read64")events)=["read64",0x1010;"read32",0x1008;"read64",0x1000]);
 let suspend={base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];bits=max_int}in
 let((_,stages),events,_) =check suspend in
 contract"suspend saves old mask in delivered frame and returns no-result"(stages=[`Return min_int]&&List.exists(fun(_,v,_,_)->v=[0x5028;0x55])(named"write64"events)&&List.length(named"mask_set"events)=1);
 let((_,stages),events,_)=check{suspend with delivered=false}in contract"failed suspend delivery restores old mask"(stages=[`Return(-4)]&&List.length(named"mask_set"events)=2);
 let((_,stages),events,_)=check{suspend with wait=Later;cancel=true}in
 contract"cancelled suspend leaves temporary mask and skips continuation"(stages=[`Sleep;`Fail(error Lwt.Canceled)]&&List.length(named"mask_set"events)=1&&named"deliver"events=[]);
 let primitive_number events name=let rec find index=function []->raise(Harness_failure("missing primitive "^name))|(n,_,_,_)::rest->if n=name then index else find(if String.starts_with ~prefix:"driver."n then index else index+1)rest in find 0 events in
 let(_,events,_)=check suspend in let failure=primitive_number events"pending"in
 let((outcome,stages),_,_)=check ~failure suspend in contract"immediate suspend map captures continuation fault"(outcome=`Promise&&stages=[`Fail"guest-fault"]);
 let delayed={suspend with wait=Later}in let(_,events,_)=check delayed in let failure=primitive_number events"pending"in
 let((outcome,stages),events,_)=check ~failure delayed in
 contract"pending suspend map rejects in caller translation context"(outcome=`Promise&&stages=[`Sleep;`Fail"guest-fault"]&&List.for_all(fun(n,_,_,scope)->String.starts_with ~prefix:"driver."n||scope=Some 700)events);
 let(_,events,_)=check{base with kind=D.Sys_invalid_sigprocmask;args=[|0;0;0;0;0;0|]}in contract"null invalid-mask pointer skips heap bound"(named"hi"events=[])
let ()=
 contracts();let cases=ref[]in let add c=cases:=c::!cases in
 List.iter(fun tgkill->List.iter(fun kill->List.iter(fun pid->List.iter(fun signo->List.iter(fun member0->List.iter(fun member1->List.iter(fun interrupt->
  let args=if tgkill then[|999;pid;signo;0;0;0|]else[|pid;signo;0;0;0;0|]in add{base with kind=D.Sys_signal(tgkill,kill);args;member0;member1;interrupt}
 )[false;true])[false;true])[false;true])[-1;0;1;2;3;6;9;10;15;31;63;64;65;min_int;max_int])[min_int;max_int;-1;0;7;13;31;32;33;99;0xffffffff;0x10000001f])[false;true])[false;true];
 List.iter(fun how->List.iter(fun input->List.iter(fun output->List.iter(fun mask->List.iter(fun bits->
  add{base with kind=D.Sys_sigprocmask;args=[|how;input;output;0;0;0|];mask;bits}
 )[0;1;-1;0xffff;min_int;max_int])[0;1;-1;min_int;max_int])[0;0x1000;0x2000;min_int;max_int])[0;0x1000;min_int;max_int])[-1;0;1;2;3;min_int;max_int];
 List.iter(fun input->List.iter(fun output->List.iter(fun flags->List.iter(fun entry->
  add{base with kind=D.Sys_sigaltstack;args=[|input;output;0;0;0;0|];stack=(min_int,flags,max_int);newstack=(max_int,flags,min_int)};
  add{base with kind=D.Sys_sigaction;args=[|flags;input;output;0;0;0|];entry}
 )[None;Some"";Some(String.make 32 '\255')])[0;1;2;0xffffffff;min_int;max_int])[0;0x1000;0x2000;min_int;max_int])[0;0x1000;min_int;max_int];
 List.iter(fun address->List.iter(fun hi->add{base with kind=D.Sys_invalid_sigprocmask;args=[|0;address;0;0;0;0|];hi})[min_int;0;65536;0x100000;Guest.high_base;max_int])
 [min_int;-1;0;1;65535;65536;0x100000;Guest.high_base-1;Guest.high_base;max_int];
 let modes=[Now;Later;Failed Guest.Fault;Failed(Foreign 17);Thrown Guest.Fault;Thrown(Foreign 17)]in
 List.iter(fun numbers->List.iter(fun bits->List.iter(fun mask->List.iter(fun wait->List.iter(fun delivered->List.iter(fun wake_mutation->List.iter(fun cancel->
  add{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];numbers;bits;mask;wait;delivered;wake_mutation;cancel}
 )[false;true])[0;1;2;3;4])[false;true])modes)[0;0x55;min_int;max_int]) [0;1;0x100;min_int;max_int])
 [[];[9];[2;9;10];[10;10;9];[-1;0;1;63;64;65];[min_int;max_int;9]];
 List.iter(fun kind->List.iter(fun mutation->List.iter(fun wait->add{base with kind;args=[|0x1000;0x1000;0x2000;0;0;0|];mutation;wait;sleep=wait})modes)(List.init 31 Fun.id))
 [D.Sys_sigaction;D.Sys_sigprocmask;D.Sys_sigaltstack;D.Sys_sigsuspend;D.Sys_invalid_sigprocmask;D.Sys_sigpending;D.Sys_sigreturn;D.Sys_sigtimedwait];
 List.iter(fun timeout->List.iter(fun sleep->add{base with kind=D.Sys_sigtimedwait;timeout;sleep})modes)[None;Some 0;Some(-1);Some min_int;Some max_int];
 let random=Random.State.make[|0x534947;0x43414c4c|]in
 let word()=Random.State.bits random lxor(Random.State.bits random lsl 30)lxor(Random.State.int random 8 lsl 60)in
 let kinds=[D.Sys_signal(false,false);D.Sys_signal(true,false);D.Sys_signal(false,true);D.Sys_sigaction;D.Sys_invalid_sigprocmask;D.Sys_sigprocmask;D.Sys_sigaltstack;D.Sys_sigsuspend;D.Sys_sigtimedwait]in
 for _=1 to 3000 do let kind=List.nth kinds(Random.State.int random(List.length kinds))in
  add{base with kind;args=Array.init 6(fun _->word());mask=word();bits=word();stack=(word(),word(),word());newstack=(word(),word(),word());
   numbers=[word();word();9];hi=word();frame=word();mutation=Random.State.int random 31;wait=(if Random.State.bool random then Now else Later)}
 done;
 List.iter(fun c->ignore(check c))(List.rev !cases);
 let targeted=List.filteri(fun i _->i mod 997=0)(List.rev !cases)@
  List.concat_map(fun c->List.init 31(fun mutation->{c with mutation}))[base;{base with args=[|31;77;0;0;0;0|]};{base with kind=D.Sys_signal(false,true);args=[|7;77;0;0;0;0|]};
   {base with kind=D.Sys_sigaction;args=[|10;0x1000;0x2000;0;0;0|]};{base with kind=D.Sys_sigprocmask;args=[|0;0x1000;0x2000;0;0;0|]};
   {base with kind=D.Sys_sigaltstack;args=[|0x1000;0x2000;0;0;0;0|]};{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|]};
   {base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];wait=Later};{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];wait=Later;cancel=true};
   {base with kind=D.Sys_sigtimedwait;sleep=Later}]in
 List.iter(fun c->let(_,events,_)=check c in List.iteri(fun failure _->List.iter(fun fault->ignore(check ~failure ~fault c))[Guest.Fault;Foreign 17;Failure"primitive fault"])
  (List.filter(fun(name,_,_,_)->not(String.starts_with ~prefix:"driver."name))events))targeted;
 List.iter(fun cancel->let((outcome,stages),_,_)=check{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];wait=Parked;observe_pending=true;cancel}in
  contract"permanently pending suspend is explicitly observed"(outcome=`Observed_pending&&List.for_all((=)`Sleep)stages))[false;true];
 Printf.printf"PASS: %d signal syscall comparisons/contracts match frozen OCaml: targeting/queue/interrupt, sigaction live tables, mask/altstack ABI and register order, suspend map/cancel/scope/frame restoration, signed words and primitive fault prefixes.\n" !count

let ()=
 ignore(check{base with args=[|31;200001;0;0;0;0|];numbers=List.init 200000(fun i->i+1)});
 let((_,stages),events,_)=check{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];bits=max_int;numbers=List.init 200000(fun _->2)@[9;9]}in
 contract"200k pending scan and tail-safe removal preserve delivery"(stages=[`Return min_int]&&List.length(named"mask"events)=200002&&List.exists(fun(_,v,_,_)->v=[31;200000])(named"pending_set"events));
 ignore(check{base with args=[|99;0;0;0;0;0|];repeat_threads=200000});
 ignore(check{base with kind=D.Sys_signal(false,true);args=[|7;77;0;0;0;0|];repeat_threads=200000});
 Printf.printf"PASS: %d total signal-call comparisons/contracts, including 200k pending append/scan/filter and 200k thread selection without new limits.\n" !count

let ()=
 let escaped=try ignore(capture{base with kind=D.Sys_sigsuspend;args=[|0x1000;0;0;0;0;0|];wait=Parked}true);false with Harness_failure _->true in
 contract"missing resolver is a fixture failure, never a program result"escaped;
 Printf.printf"PASS: %d final strict signal-call comparisons/contracts.\n" !count

let () =
 let module Frozen = Kernel_signal_calls_adapter in
 let source = effects (fun _ -> 0) in
 let frozen = {
  Frozen.arg=source.arg;process_member=source.process_member;process_find=source.process_find;
  same=source.same;pid=source.pid;threads=source.threads;tid=source.tid;
  pending=source.pending;pending_set=source.pending_set;append=source.append_pending;filter=source.filter_pending;
  interrupt=source.interrupt;interrupt_call=source.interrupt_call;notify=source.notify;exit=source.exit;
  lookup=source.lookup;replace=source.replace;peek=source.peek;poke=source.poke;zero=source.clear_memory;
  hi=source.hi;read32=source.read32;read64=source.read64;write32=source.write32;write64=source.write64;
  mask=source.mask;mask_set=source.mask_set;stack=source.stack;stack_set=source.stack_set;
  wait=source.wait;get=source.get;set=source.set;deliver=source.deliver;
  timespec=source.timespec;sleep=source.sleep;sigreturn=source.sigreturn
 } in
 let marker = Foreign 937 in
 let observe perform =
  let promise, resolver = Lwt.task () in
  let scope = ref None in
  let next = S.Calls_notify (S.Calls_done 3) in
  let thread = {
   tid=31;proc={process_state={Process.proc_pid=7;proc_threads=[];proc_sigact=Hashtbl.create 1};status=None};
   ctx={Guest.id=31;regs=Array.make 40 0};sigmask=0;altstack=(0,0,0);pending=[];interrupt=None
  } in
  let wait actual = contract "wait receives the original thread" (actual == thread); promise in
  let notify () = scope := Lwt.get R.scope; raise marker in
  let mapped = Lwt.with_value R.scope (Some 700) (fun () ->
   perform wait notify (S.Calls_wait_map (thread,next))) in
  contract "maps an unresolved promise" (Lwt.state mapped = Lwt.Sleep);
  Lwt.with_value R.scope (Some 999) (fun () -> Lwt.wakeup resolver `Intr);
  contract "mapped callback retains registration context" (!scope = Some 700);
  contract "mapped exception retains identity" (match Lwt.state mapped with Lwt.Fail e -> e == marker | _ -> false)
 in
 observe (fun wait notify -> Frozen.perform {frozen with wait;notify});
 observe (fun wait notify -> A.perform {source with wait;notify});
 let trace perform =
  let owner = Weak.create 1 and stages = ref [] in
  let observe () =
   Gc.full_major (); Gc.full_major ();
   stages := Weak.check owner 0 :: !stages
  in
  let pending, wake = Lwt.task () in
  let[@inline never] start () =
   let text = Bytes.to_string (Bytes.make 4096 'x') in
   Weak.set owner 0 (Some text);
   perform (fun _ -> observe (); pending) observe
    (S.Calls_arg (0, fun _ ->
      if String.length text = 4096 then S.Calls_sleep (25,7) else S.Calls_done 4))
  in
  let mapped = start () in
  observe ();
  Lwt.wakeup wake ();
  contract "mapped sleep keeps the supplied result" (Lwt.state mapped = Lwt.Return 7);
  observe ();
  List.rev !stages
 in
 let expected = trace (fun sleep arg -> Frozen.perform {frozen with arg=(fun index -> arg (); frozen.arg index);sleep}) in
 let actual = trace (fun sleep arg -> A.perform {source with arg=(fun index -> arg (); source.arg index);sleep}) in
 if actual <> expected then begin
  let show stages = String.concat "," (List.map string_of_bool stages) in
  Printf.eprintf "Signal sleep Weak phases frozen=%s source=%s\n" (show expected) (show actual);
  failwith "signal sleep retains a consumed action"
 end;
 Printf.printf "PASS: %d signal-call comparisons including frozen wait scope, identity and sleep Weak phases.\n" !count

let () =
  let module O = Kernel_proc_layout.Layout in
  let module P = Kernel_process in
  let module S = Kernel_signal_provider in
  let action = Bytes.to_string (Bytes.of_string "signal-bytes") in
  let actions = Stdlib.Hashtbl.create 4 and procs = Stdlib.Hashtbl.create 4 in
  let process : O.proc =
    { process_state = P.initial 11 None (Stdlib.Hashtbl.create 4) actions } in
  let thread : O.thread =
    { tid=22; proc=process; ctx=33; clear_tid=0; alive=true; sigmask=44;
      altstack=(55,66,77); pending=[]; interrupt=None } in
  process.process_state <- P.with_sigreturn_pc process.process_state 88;
  let snapshot = S.snapshot thread in
  assert (snapshot.context_address=33 && snapshot.current_mask=44 && snapshot.alternate_sp=55 &&
    snapshot.alternate_flags=66 && snapshot.alternate_size=77 && snapshot.return_pc=88);
  let exit = ref None in
  let current = S.for_thread (fun proc status -> exit := Some (proc,status)) thread in
  let alt = [4; 6] in
  Stdlib.Hashtbl.replace actions 12 action;
  assert (Option.get (current.lookup 12) == action);
  current.set_pending alt;
  current.set_mask 11;
  assert (thread.pending == alt && thread.sigmask = 11);
  current.reset 12;
  assert (current.lookup 12 = None && Stdlib.Hashtbl.length actions = 0);
  current.exit 99;
  (match !exit with Some (found,99) -> assert (found == process) | _ -> assert false);
  let hi = ref 111 in
  let calls = S.for_calls procs hi (fun () -> ()) (fun _ _ -> ())
    (fun _ _ -> "") (fun _ _ -> ()) (fun _ _ _ -> ()) Fun.id Fun.id
    (fun _ _ -> ()) (fun _ _ -> ()) (fun _ -> assert false)
    ( + ) (fun _ _ _ -> ()) (fun _ _ _ _ -> false) (fun _ -> None)
    (fun _ -> assert false) (fun _ -> ()) Fun.id in
  Stdlib.Hashtbl.add procs 11 process;
  assert (calls.arg 7 = 7 && calls.process_member 11 &&
    Option.get (calls.process_find 11) == process && calls.pid process = 11 && calls.tid thread = 22);
  calls.replace process 6 action;
  assert (Option.get (calls.lookup process 6) == action);
  calls.stack_set thread 123 2 4096;
  assert (calls.stack thread == thread.altstack && calls.stack thread = (123,2,4096));
  hi := 777;
  assert (calls.hi () = 777 && calls.get thread 9 = 42);
  Printf.printf "PASS: checked signal providers use the original live action table, thread mask, stack and registers.\n"
