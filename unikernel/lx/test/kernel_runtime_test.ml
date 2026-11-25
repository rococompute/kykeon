module Host_lwt = Lwt
module S=Kernel_runtime
module Frozen=Kernel_runtime_adapter
module R=Ocaml_kernel_runtime_reference
open R
let config={S.runtime_high_base=Guest.high_base;runtime_esr=Guest.r_esr;runtime_far=Guest.r_far;runtime_pc=Guest.r_pc}
let frozen_effects={
 Frozen.alive=R.get_alive;pending=R.has_pending;deliver_pending=R.deliver_pending;
 scope=(fun thread body->Guest.with_space(R.get_gspace thread)body);enter=(fun thread->Guest.enter_space thread.ctx(R.get_space thread));
 get=(fun thread index->Guest.get thread.ctx index);set=(fun thread index value->Guest.set thread.ctx index value);increment;
 syscall;classify=(function Guest.Fault->S.Runtime_guest_fault|error->S.Runtime_other error);
 state=(fun promise->match R.promise_state promise with Lwt.Return value->S.Runtime_return value|Lwt.Fail error->S.Runtime_failed error|Lwt.Sleep->S.Runtime_pending);
 pause=R.pause;trace=R.get_trace;
 log_error=(fun th nr error->Log.err(fun m->m "[%d] syscall %d raised %s"(R.get_pid th)nr(Printexc.to_string error)));
 log_result=(fun th nr result->Log.info(fun m->m "[%d/%d] sys %d(%#x, %#x, %#x) = %d"(R.get_pid th)th.tid nr(Guest.get th.ctx 0)(Guest.get th.ctx 1)(Guest.get th.ctx 2)result));
 log_block=(fun th nr->Log.info(fun m->m "[%d/%d] blocks in sys %d(%#x, %#x, %#x)"(R.get_pid th)th.tid nr(Guest.get th.ctx 0)(Guest.get th.ctx 1)(Guest.get th.ctx 2)));
 log_signal=(fun th signo address->Log.info(fun m->m "[%d/%d] signal %d at pc=%#x addr=%#x"(R.get_pid th)th.tid signo(Guest.get th.ctx Guest.r_pc)address));dump=R.dump;
 hvm=R.get_hvm;cow=R.get_cow;has_page=R.has_page;page=(fun thread address->ignore(R.hvm_page thread.proc address));mask=R.get_mask;
 deliver=(fun thread signo code address->R.deliver thread signo ~code ~addr:address);pid=R.get_pid;init_pid=R.get_init_pid;
 console=(fun signo->Guest.console_write(Printf.sprintf"\r\n[kykeon] guest killed by signal %d; see log above\r\n"signo));
 exit=(fun thread status->R.proc_exit thread.proc status);async=R.async
}
let generated_effects (frozen_effects : (_, _) Frozen.effects) = {
  S.alive=frozen_effects.alive;
  pending=frozen_effects.pending;
  deliver_pending=frozen_effects.deliver_pending;
  scope=frozen_effects.scope;
  enter=frozen_effects.enter;
  get=frozen_effects.get;
  set=frozen_effects.set;
  increment=frozen_effects.increment;
  syscall=frozen_effects.syscall;
  classify=frozen_effects.classify;
  state=frozen_effects.state;
  pause=frozen_effects.pause;
  trace=frozen_effects.trace;
  log_error=frozen_effects.log_error;
  log_result=frozen_effects.log_result;
  log_block=frozen_effects.log_block;
  log_signal=frozen_effects.log_signal;
  dump=frozen_effects.dump;
  hvm=frozen_effects.hvm;
  cow=frozen_effects.cow;
  has_page=frozen_effects.has_page;
  page=frozen_effects.page;
  mask=frozen_effects.mask;
  deliver=frozen_effects.deliver;
  pid=frozen_effects.pid;
  init_pid=frozen_effects.init_pid;
  console=frozen_effects.console;
  exit=frozen_effects.exit;
  async=frozen_effects.async;
}
let effects = generated_effects frozen_effects
module String=Stdlib.String
let count=ref 0
let error=function Guest.Fault->"guest-fault"|Foreign n->"foreign:"^string_of_int n|Harness_failure _ as error->raise error|error->Printexc.to_string error
let frame ?(stop=true)?(far=0x5000)?(pc=0x1000)?(number=9)ec={R.esr=ec lsl 26;far;pc;number;args=11,12,13;stop}
type case={script:frame list;alive:bool;pending:int list;mask:int;result:int;dispatch:delivery;pause:delivery;action:int;pending_action:int;
 hvm:bool;other_hvm:bool;cow:int*int;other_cow:int*int;present:bool;other_present:bool;page_error:exn option;delivered:bool;
 trace:bool;log:bool;mutation:int;spawn:bool;cancel:int option;observe_pending:bool;gspace:int option;init:int;counter:int}
let base={script=[frame 21];alive=true;pending=[];mask=0;result=42;dispatch=Now;pause=Later;action=0;pending_action=0;
 hvm=true;other_hvm=true;cow=(0x4000,0x8000);other_cow=(0x4000,0x8000);present=false;other_present=false;page_error=None;delivered=true;
 trace=false;log=true;mutation=0;spawn=false;cancel=None;observe_pending=false;gspace=Some 17;init=7;counter=3}
let named name events=List.filter(fun(n,_,_,_)->n=name)events
let capture ?failure ?(fault=Guest.Fault)c original=
 R.fault_at:=None;R.fault:=fault;R.hook:=(fun _->());R.events:=[];R.index:=0;R.frames:=c.script;R.enters:=0;R.pending:=[];R.promises:=[];R.detached:=[];
 R.result:=c.result;R.syscall_delivery:=c.dispatch;R.pause_delivery:=c.pause;R.page_error:=c.page_error;R.delivered:=c.delivered;
 R.trace:=c.trace;R.log_enabled:=c.log;R.init_pid:=c.init;R.syscalls:=c.counter;
 let high hid range present=let pages=Hashtbl.create 8 in if present then List.iter(fun f->Hashtbl.replace pages(f.far land lnot 0xfff)77)c.script;
  {R.hid;high_state={Memory.space_cow=range;space_pages=pages}}in
 let h0=high 1 c.cow c.present and h1=high 2 c.other_cow c.other_present in
 let proc pid gspace space high={R.process_state={Process.proc_pid=pid;proc_gspace=gspace;proc_space=space;proc_hvm=high};status=None}in
 let p0=proc 7 c.gspace 23(if c.hvm then Some h0 else None)and p1=proc 13(Some 19)29(if c.other_hvm then Some h1 else None)in
 let thread={R.tid=31;proc=p0;ctx={id=41;regs=Array.init 40(fun i->100+i)};alive=c.alive;pending=c.pending;sigmask=c.mask}in R.current:=Some thread;
 let action action thread=match action with
 |1->thread.ctx.regs.(Guest.r_pc)<-thread.ctx.regs.(Guest.r_pc)+4
 |2->thread.alive<-false
 |3->thread.proc<-p1
 |4->thread.pending<-[9];thread.sigmask<-0
 |5->thread.ctx.regs.(0)<-999
 |6->R.trace:=true
 |7->R.syscall_delivery:=Now
 |_->()in
 R.syscall_action:=action c.action;R.pending_action:=action c.pending_action;
 let once=ref false and hvms=ref 0 and pcs=ref 0 in
 let resolve()=match !(R.pending)with("syscall",wake)::rest->R.pending:=rest;wake()|_->()in
 R.hook:=(fun name->match c.mutation,name with
 |1,"deliver_pending"->thread.proc<-p1
 |2,"enter"->thread.proc<-p1
 |3,"syscall"->thread.proc<-p1
 |4,"get"->(match !(R.events)with(_,[_;8],_,_)::_->thread.ctx.regs.(Guest.r_pc)<-0x2000|_->())
 |5,"state"->resolve()
 |6,"log.info" when not !once->once:=true;resolve()
 |7,"trace"->R.trace:=false
 |8,"has_page"->thread.proc<-p1
 |9,"cow"->thread.proc<-p1
 |10,"hvm" when not !once->once:=true;thread.proc<-p1
 |11,"hvm"->incr hvms;if !hvms=2 then thread.proc<-p1
 |12,"mask"->thread.sigmask<-max_int
 |13,"log.info"->thread.sigmask<-max_int;thread.proc<-p1
 |14,"log.err"->thread.proc<-p1
 |15,"init_pid"->thread.proc<-p1
 |16,"pid"->R.init_pid:=13
 |17,"console"->thread.proc<-p1
 |18,"deliver"->thread.proc<-p1
 |19,"page"->thread.proc<-p1
 |20,"scope.enter"->thread.proc<-p1
 |21,"gspace"->thread.proc<-p1
 |22,"space"->thread.proc<-p1
 |23,"pending"->thread.pending<-[9]
 |24,"deliver_pending"->thread.alive<-false
 |25,"get"->(match !(R.events)with(_,[_;index],_,_)::_->if index=Guest.r_pc then(incr pcs;if !pcs=2 then thread.ctx.regs.(index)<-0x9000)|_->())
 |26,"count"->R.syscalls:=max_int
 |27,"log.err"->raise Guest.Fault
 |28,"log.info"->raise Guest.Fault
 |29,"log.text" when not !once->once:=true;resolve()
 |30,"cow"->h0.high_state<-{h0.high_state with Memory.space_cow=(0,0)}
 |31,"has_page"->let pages=Hashtbl.create 8 in List.iter(fun f->Hashtbl.replace pages(f.far land lnot 0xfff)99)c.script;h0.high_state<-{h0.high_state with Memory.space_pages=pages}
 |32,"scope.return"->thread.proc<-p1
 |33,"pause"->thread.proc<-p1
 |_->());
 let marker name texts=R.events:=(name,[],texts,Lwt.get R.scope)::!(R.events)in
 let old_async= !(Lwt.async_exception_hook)in
 Lwt.async_exception_hook:=(fun exception_->match exception_ with Harness_failure _->raise exception_|_->marker"driver.async_error"[error exception_]);
 R.events:=[];R.index:=0;R.fault_at:=failure;
 let stages=ref[]and observed=ref false in
 let drive promise=
  let rec go advances cancelled=
   let state=match Lwt.state promise with Lwt.Sleep->`Sleep|Lwt.Return()->`Return|Lwt.Fail exception_->`Fail(error exception_)in stages:=state::!stages;
   match state with `Return|`Fail _->()|`Sleep->
    if c.observe_pending&&(c.cancel=None||cancelled)then(observed:=true;marker"driver.observe_pending"[])else
    if advances>List.length c.script*3+20 then raise(Harness_failure"runtime driver exceeded scripted progress")else
    if c.cancel=Some advances&&not cancelled then(Lwt.with_value R.scope(Some 999)(fun()->marker"driver.cancel"[];Lwt.cancel promise);go advances true)
    else match !(R.pending)with []->raise(Harness_failure"runtime pending without scripted resolver")|(label,wake)::rest->R.pending:=rest;
     Lwt.with_value R.scope(Some 999)(fun()->marker"driver.wake"[label];wake());go(advances+1)cancelled in go 0 false in
 let outcome=try
  Lwt.with_value R.scope(Some 700)(fun()->if c.spawn then begin
   (match original with
    | `Original -> R.spawn_thread thread
    | `Frozen -> Frozen.spawn frozen_effects config thread
    | `Generated -> S.spawn_thread effects config thread);
   match !(R.detached)with promise::_->drive promise|[]->if named"driver.async_error"!(R.events)=[]then raise(Harness_failure"async start yielded neither promise nor error")
  end else drive(match original with
    | `Original -> R.run thread
    | `Frozen -> Frozen.run frozen_effects config thread
    | `Generated -> S.run effects config thread));
  if !observed then `Observed_pending else if c.spawn&& !(R.detached)=[]then `Observed_async_error else `Promise
 with Harness_failure _ as exception_->Lwt.async_exception_hook:=old_async;raise exception_|exception_->`Thrown(error exception_)in
 Lwt.async_exception_hook:=old_async;
 let pages high=Hashtbl.fold(fun a v xs->(a,v)::xs)high.high_state.Memory.space_pages[]|>List.sort compare in
 let high high=high.hid,high.high_state.Memory.space_cow,pages high in
 let process process=let state=process.process_state in state.Process.proc_pid,state.proc_gspace,state.proc_space,Option.map(fun h->h.hid)state.proc_hvm,process.status in
 let promises=List.map(fun p->match Lwt.state p with Lwt.Sleep->`Sleep|Lwt.Return n->`Return n|Lwt.Fail e->`Fail(error e))!(R.promises)in
 (outcome,List.rev !stages),List.rev !(R.events),(process p0,process p1,process thread.proc,thread.alive,thread.pending,thread.sigmask,Array.to_list thread.ctx.regs,
  high h0,high h1,!(R.frames),!(R.enters),!(R.syscalls),!(R.init_pid),!(R.trace),promises,List.map fst !(R.pending),!(R.index))
let check ?failure ?fault c=
 let expected=capture ?failure ?fault c `Original in
 let actual=capture ?failure ?fault c `Generated in
 if capture ?failure ?fault c `Frozen <> actual then failwith "generated runtime differs from frozen adapter";
 incr count;
 if expected<>actual then begin
  Printf.eprintf"Runtime mismatch #%d mutation=%d spawn=%b result=%d failure=%s\n" !count c.mutation c.spawn c.result(match failure with None->"none"|Some n->string_of_int n);
  let dump((outcome,stages),events,_)=Printf.eprintf"outcome=%s stages=%s\n"(match outcome with `Promise->"promise"|`Observed_pending->"pending"|`Observed_async_error->"async-error"|`Thrown e->"thrown:"^e)
   (String.concat","(List.map(function `Sleep->"sleep"|`Return->"return"|`Fail e->"fail:"^e)stages));
   List.iter(fun(name,values,texts,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int values))(String.concat","texts)(match scope with None->"none"|Some n->string_of_int n))events in dump expected;dump actual;failwith"runtime differs from original"end;expected
let ()=ignore(check base);ignore(check{base with script=[frame 32]});ignore(check{base with dispatch=Later;action=3})
let contract label value=incr count;if not value then failwith("runtime contract: "^label)
let frames count=List.init count(fun i->frame ~stop:(i=count-1)21)
let contracts()=
 let((outcome,stages),events,_)=check{base with alive=false;script=[]}in
 contract"dead thread returns without translation or guest entry"(outcome=`Promise&&stages=[`Return]&&List.map(fun(n,_,_,_)->n)events=["alive"]);
 let(_,events,_)=check{base with script=[frame ~stop:false 21];pending=[9];pending_action=2}in
 contract"pending delivery death does not add a new alive check before enter"(named"deliver_pending"events<>[]&&List.length(named"enter"events)=1);
 let(_,events,_)=check{base with result=min_int}in
 contract"no-result sentinel skips PC guard and result write"(named"set"events=[]&&List.length(List.filter(fun(_,values,_,_)->List.nth values 1=Guest.r_pc)(named"get"events))=1);
 let(_,events,_)=check{base with action=1}in contract"changed program counter suppresses result write"(named"set"events=[]);
 let(_,events,_)=check{base with dispatch=Thrown Guest.Fault}in
 contract"dispatcher guest fault becomes efault without error log"(List.exists(fun(_,values,_,_)->List.nth values 2=(-14))(named"set"events)&&named"log.err"events=[]);
 let(_,events,_)=check{base with dispatch=Failed(Foreign 17)}in
 contract"dispatcher foreign failure logs and returns eio"(List.exists(fun(_,values,_,_)->List.nth values 2=(-5))(named"set"events)&&List.length(named"log.err"events)=1);
 let((_,stages),events,_)=check{base with dispatch=Later;action=3;script=[frame 21]}in
 contract"pending dispatcher resumes in original translation after owner switch"(List.hd stages=`Sleep&&List.exists(fun(_,_,_,scope)->scope=Some 17)(named"set"events));
 let(_,events,_)=check{base with script=[frame 32];mutation=9}in
 contract"COW admission and page lookup reread mutable owner hvm"(List.length(named"hvm"events)=2&&List.map(fun(_,values,_,_)->List.hd values)(named"has_page"events)=[2]);
 let(_,events,_)=check{base with script=[frame 32];mutation=8}in
 contract"page population uses owner after page-table primitive"(List.map(fun(_,values,_,_)->List.hd values)(named"page"events)=[13]);
 let(_,events,_)=check{base with script=[frame 32];mutation=19}in
 contract"page invocation captures owner before page primitive effect"(List.map(fun(_,values,_,_)->List.hd values)(named"page"events)=[7]);
 let(_,events,_)=check{base with script=[frame 63];mask=max_int;delivered=false;mutation=17}in
 contract"termination rereads owner after init console"(named"console"events<>[]&&List.map(fun(_,values,_,_)->List.hd values)(named"exit"events)=[13]);
 let(_,events,_)=check{base with script=[frame 63];mask=max_int;delivered=false;mutation=16;log=false}in
 contract"init comparison reads init ID before mutable process PID"(named"console"events<>[]);
 let(_,events,_)=check{base with trace=true;log=false}in
 contract"disabled result logger leaves argument registers unread"(List.length(named"get"events)=4&&named"log.info"events<>[]&&named"log.text"events=[]);
 let(_,events,_)=check{base with script=frames 257}in contract"synchronous calls preserve current 256-step batch"(List.length(named"pause"events)=1);
 let(_,events,_)=check{base with script=frames 257;dispatch=Later;action=7}in contract"pending call restarts with fresh batch"(named"pause"events=[]);
 let(_,events,_)=check{base with script=frames 257;dispatch=Later;action=7;mutation=5}in
 contract"promise resolved before state inspection stays in current batch"(List.length(named"pause"events)=1);
 let primitive_number events wanted occurrence=
  let rec find index seen=function []->raise(Harness_failure("missing primitive "^wanted))|(name,_,_,_)::rest->
   if String.starts_with ~prefix:"driver."name then find index seen rest else if name=wanted&&seen=occurrence then index
   else find(index+1)(if name=wanted then seen+1 else seen)rest in find 0 0 events in
 let page_fault={base with script=[frame 32];page_error=Some Guest.Fault}in
 let(_,events,_)=check page_fault in let failure=primitive_number events "mask"0 in
 let((outcome,stages),_,_)=check ~failure page_fault in
 contract"page fault catch excludes later signal primitives"(outcome=`Thrown"guest-fault"&&stages=[]);
 let later_page={page_fault with script=[frame ~stop:false 21;frame 32];dispatch=Later}in
 let(_,events,_)=check later_page in let failure=primitive_number events"mask"0 in
 let((outcome,stages),_,_)=check ~failure later_page in
 contract"later signal fault rejects after pending dispatcher"(outcome=`Promise&&stages=[`Sleep;`Fail"guest-fault"]);
 let later_enter={base with script=frames 257}in let(_,events,_)=check later_enter in let failure=primitive_number events"enter"256 in
 let((outcome,stages),_,_)=check ~failure later_enter in
 contract"guest entry fault after pause rejects outside syscall catch"(outcome=`Promise&&stages=[`Sleep;`Fail"guest-fault"]);
 let((outcome,stages),_,_)=check{base with dispatch=Parked;observe_pending=true;cancel=Some 0}in
 contract"uncancellable dispatch remains explicitly pending after cancellation"(outcome=`Observed_pending&&stages=[`Sleep;`Sleep])
let ()=
 contracts();let cases=ref[]in let add c=cases:=c::!cases in
 for ec=0 to 63 do List.iter(fun far->List.iter(fun hvm->List.iter(fun present->List.iter(fun mask->List.iter(fun delivered->List.iter(fun trace->List.iter(fun log->
  add{base with script=[frame ~far ec];hvm;present;mask;delivered;trace;log}
 )[false;true])[false;true])[false;true])[0;16;max_int])[false;true])[false;true])[-1;0;0x3fff;0x5000;Guest.high_base-1;Guest.high_base;min_int;max_int]done;
 let deliveries=[Now;Later;Failed Guest.Fault;Failed(Foreign 17);Thrown Guest.Fault;Thrown(Foreign 17);Later_failed Guest.Fault;Later_failed(Foreign 17)]in
 List.iter(fun ec->List.iter(fun mutation->List.iter(fun dispatch->List.iter(fun trace->List.iter(fun action->
  add{base with script=[frame ec];mutation;dispatch;trace;action;pending=[17];other_present=true}
 )[0;1;3;4;7])[false;true])deliveries)(List.init 34 Fun.id))[0;21;32;36;34;44;60;63];
 List.iter(fun result->List.iter(fun dispatch->List.iter(fun action->List.iter(fun cancel->List.iter(fun spawn->
  add{base with result;dispatch;action;cancel;spawn;trace=true}
 )[false;true])[None;Some 0;Some 1])[0;1;2;3;5;6;7])deliveries)[min_int;max_int;-1;0;1;42];
 List.iter(fun cow->List.iter(fun other_cow->List.iter(fun page_error->List.iter(fun mutation->
  add{base with script=[frame 32];cow;other_cow;page_error;mutation;other_present=true}
 )[0;8;9;10;11;19;30;31])[None;Some Guest.Fault;Some(Foreign 17)])[(0,0);(0x4000,0x8000);(min_int,max_int)])[(0,0);(0x4000,0x8000);(min_int,max_int)];
 List.iter(fun raw->List.iter(fun far->add{base with script=[{(frame ~far 0)with esr=raw}];trace=true;delivered=false})[min_int;max_int;0;Guest.high_base])[min_int;max_int;-1;0;0x54000000;0xffffffff];
 List.iter(fun count->List.iter(fun pause->List.iter(fun mutation->add{base with script=frames count;pause;mutation})[0;20;21;22;25;32;33])[Now;Later;Failed(Foreign 17);Thrown Guest.Fault])[255;256;257;513];
 List.iter(fun gspace->List.iter(fun dispatch->List.iter(fun pending->add{base with gspace;dispatch;pending;trace=true;action=3})[[];[9]])[Now;Later;Later_failed(Foreign 17)])[None;Some 0;Some(-1);Some min_int;Some max_int];
 let random=Random.State.make[|0x52554e;0x54494d45|]in
 let word()=Random.State.bits random lxor(Random.State.bits random lsl 30)lxor(Random.State.int random 8 lsl 60)in
 for _=1 to 2000 do let esr=word()and far=word()and pc=word()and result=word()and mask=word()in
  add{base with script=[{(frame ~far ~pc 0)with esr;args=(word(),word(),word())}];result;mask;trace=Random.State.bool random;
   mutation=Random.State.int random 34;delivered=Random.State.bool random;log=Random.State.bool random;hvm=Random.State.bool random}
 done;
 List.iter(fun mutation->List.iter(fun other_hvm->List.iter(fun present->List.iter(fun other_present->
  add{base with script=[frame 32];mutation;other_hvm;present;other_present;trace=true}
 )[false;true])[false;true])[false;true])[8;9;10;11;19;20;21;22];
 List.iter(fun c->ignore(check c))(List.rev !cases);
 let targeted=List.filteri(fun i _->i mod 1297=0)(List.rev !cases)@
  List.concat_map(fun c->List.init 34(fun mutation->{c with mutation}))[base;{base with dispatch=Later;trace=true};
   {base with dispatch=Later;trace=true;cancel=Some 0};{base with dispatch=Later_failed(Foreign 17);trace=true};{base with dispatch=Thrown(Foreign 17)};
   {base with script=[frame 32]};{base with script=[frame ~far:Guest.high_base 36]};{base with script=[frame 32];page_error=Some Guest.Fault};
   {base with script=[frame 63];delivered=false;trace=true};{base with script=[frame 60];mask=max_int;trace=true};
   {base with spawn=true;trace=true};{base with script=[frame ~stop:false 21];pending=[17];pending_action=2}]in
 List.iter(fun c->let(_,events,_)=check c in List.iteri(fun failure _->List.iter(fun fault->ignore(check ~failure ~fault c))[Guest.Fault;Foreign 17;Failure"primitive fault"])
  (List.filter(fun(name,_,_,_)->not(String.starts_with ~prefix:"driver."name))events))targeted;
 List.iter(fun spawn->let((outcome,stages),events,_)=check{base with dispatch=Parked;observe_pending=true;spawn}in
  contract"explicit permanently pending syscall witness"(outcome=`Observed_pending&&stages=[`Sleep]&&named"driver.observe_pending"events<>[]))[false;true];
 let((outcome,stages),events,_)=check{base with script=frames 5000}in
 contract"execution restarts past 5000 traps without new quota"(outcome=`Promise&&List.rev stages|>function `Return::_->List.length(named"enter"events)=5000&&List.length(named"pause"events)=19|_->false);
 let escaped=try ignore(capture{base with script=[]}`Original);false with Harness_failure _->true in
 contract"fixture exhaustion escapes program observations"escaped;
 Printf.printf"PASS: %d runtime comparisons/contracts match frozen OCaml: trap/syscall/signal/page policy, live owners and hvm rereads, immediate/failed/pending phases, translation scope, cancellation, fault prefixes, explicit pending witnesses and 5000 traps.\n" !count

let[@inline never] scope_owner_trace generated =
  let owner = Weak.create 1 in
  let observations = ref [] in
  let probe stage =
    Gc.full_major ();
    observations := (stage, Weak.check owner 0) :: !observations in
  let saved = ref None and observed_context = ref None in
  let retained, _wake = Lwt.task () in
  let operations = {
    frozen_effects with
    scope = (fun thread body ->
      probe "scope";
      (match Weak.get owner 0 with Some original when original == thread -> ()
      | _ -> failwith "scope copied or dropped incoming owner");
      saved := Some body;
      retained);
    pause = (fun () -> probe "detached body"; observed_context := Lwt.get R.scope; Lwt.return_unit);
  } in
  let[@inline never] launch () =
    let thread : R.thread = { (Option.get !R.current) with tid = 961 } in
    Weak.set owner 0 (Some thread);
    let initial = S.Runtime_scope (thread, S.Runtime_pause S.Runtime_done) in
    if generated then S.perform (generated_effects operations) initial
    else Frozen.perform operations initial in
  let exact_promise = Lwt.with_value R.scope (Some 11) launch in
  if exact_promise != retained then failwith "scope changed the provider promise";
  probe "entry returned";
  let body = Option.get !saved in
  saved := None;
  let result = Lwt.with_value R.scope (Some 37) body in
  if !observed_context <> Some 37 then failwith "deferred body chose the wrong Lwt context";
  Lwt_main.run result;
  probe "body returned";
  List.rev !observations

let exception_checks () =
  let original = Failure (Bytes.to_string (Bytes.of_string "original page exception")) in
  let replacement = Failure (Bytes.to_string (Bytes.of_string "classification payload")) in
  let thread = Option.get !R.current in
  let known : (_, _) Frozen.effects = {
    frozen_effects with
    page = (fun _ _ -> raise original);
    classify = (fun received ->
      if received != original then failwith "page classifier got a different exception";
      S.Runtime_other replacement);
  } in
  List.iter (fun generated ->
    let invoke initial =
      if generated then S.perform (generated_effects known) initial
      else Frozen.perform known initial in
    let actual = try
      ignore (invoke (S.Runtime_page (thread, 7, fun _ -> S.Runtime_done)));
      None
    with error -> Some error in
    (match actual with Some error when error == original -> ()
     | _ -> failwith "page recovery changed throw phase or exception identity");
    let source, wake = Lwt.task () in
    let active = invoke (S.Runtime_await (source, fun _ -> failwith "rejected await continued")) in
    if not (Lwt.is_sleeping active) then failwith "await did not suspend";
    Lwt.wakeup_exn wake original;
    match Lwt.state active with Lwt.Fail reason when reason == original -> ()
    | _ -> failwith "await changed rejection phase or exception identity"
  ) [false; true]

let () =
  let expected = scope_owner_trace false and actual = scope_owner_trace true in
  if expected <> actual then begin
    let show trace = String.concat ", " (List.map (fun (stage, live) ->
      stage ^ "=" ^ string_of_bool live) trace) in
    Printf.eprintf "Frozen thread stages %s\nGenerated thread stages %s\n"
      (show expected) (show actual);
    failwith "Runtime scope owner lifetime"
  end;
  exception_checks ();
  print_endline "PASS: borrowed scope owner Weak traces, deferred context and exact page/await exception identities match"

let () =
  let module O = Kernel_proc_layout.Layout in
  let module P = Kernel_process in
  let module K = Kernel_runtime in
  let module S = Kernel_runtime_provider in
  let proc : O.proc =
    { process_state = P.initial 19 None (Stdlib.Hashtbl.create 4) (Stdlib.Hashtbl.create 4) } in
  let thread : O.thread =
    { tid=21; proc; ctx=101; clear_tid=0; alive=true; sigmask=22; altstack=(0,2,0);
      pending=[]; interrupt=None } in
  let init = ref 1 and calls = ref 2 and trace = ref false in
  let exit = ref None and context = ref None in
  let runtime =
    S.make (fun _ -> ()) (fun window body -> context := window; body ())
      (fun ctx root -> assert (ctx=101 && root=999)) ( + ) (fun _ _ _ -> ())
      calls (fun _ value -> Host_lwt.return value)
      (fun _ -> K.Runtime_pending) trace
      (fun _ _ _ -> ()) (fun _ _ _ -> ()) (fun _ _ -> ()) (fun _ _ _ -> ()) (fun _ -> ())
      (fun owner address -> assert (owner == proc && address = 551))
      (fun _ _ _ _ -> false) init (fun _ -> ()) (fun owner value -> exit := Some (owner,value)) in
  let configured = S.configuration 138 139 140 141 in
  assert (configured.runtime_high_base=138 && configured.runtime_esr=139 &&
    configured.runtime_far=140 && configured.runtime_pc=141);
  assert (runtime.alive thread && not (runtime.pending thread) && runtime.mask thread = 22);
  thread.pending <- [26];
  thread.alive <- false;
  assert (not (runtime.alive thread) && runtime.pending thread);
  assert (runtime.pid thread = 19 && runtime.get thread 42 = 143 && runtime.init_pid () = 1);
  init := 3; trace := true; runtime.increment ();
  assert (runtime.init_pid () = 3 && runtime.trace () && !calls = 3);
  let window : Guest_layout.Layout.space =
    { lo=100; hi=200; delta=0; page=Fun.id; cow_lo=0; cow_hi=0 } in
  let state = P.with_gspace (P.with_space proc.process_state 999) (Some window) in
  proc.process_state <- state;
  runtime.enter thread;
  ignore (runtime.scope thread (fun () -> Host_lwt.return_unit));
  assert (Option.get !context == window);
  runtime.page thread 551;
  runtime.exit thread 111;
  (match !exit with Some (owner,111) -> assert (owner == proc) | _ -> assert false);
  let error = Failure "live-runtime-error" in
  (match runtime.classify error with K.Runtime_other value -> assert (value == error) | _ -> assert false);
  assert (runtime.classify Guest_layout.Layout.Fault = K.Runtime_guest_fault);
  Printf.printf "PASS: checked runtime providers observe the live raw guest/owner and retain original exceptions.\n"

let () =
 let module S = Kernel_runtime_provider in
 let fault = Failure "borrowed Lwt failure" in
 let pending, wake = Host_lwt.wait () in
 assert (S.observe pending = Kernel_runtime.Runtime_pending);
 Host_lwt.wakeup_exn wake fault;
 (match S.observe pending with
  | Kernel_runtime.Runtime_failed error -> assert (error == fault)
  | _ -> assert false);
 assert (S.observe (Host_lwt.return min_int) = Kernel_runtime.Runtime_return min_int);
 assert (S.observe (Host_lwt.return max_int) = Kernel_runtime.Runtime_return max_int);
 print_endline "PASS: checked runtime promise observer preserves pending, exact failure identity and signed return values."
