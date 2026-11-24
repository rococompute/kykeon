module O=Ocaml_kernel_ready_reference
module A=Kernel_ready_adapter
module P=Kernel_ready
open O
type implementation=Original|Frozen|Source
let source_ops (ops:('o,'t,'p,'h,'s,'e) A.operations)={
 P.kind_of=ops.kind;readable=ops.readable;terminal_generation=ops.terminal_generation;
 pipe_size=ops.pipe_size;pipe_readers=ops.pipe_readers;pipe_writers=ops.pipe_writers;
 pipe_generation=ops.pipe_generation;clock=ops.clock;socket_type=ops.socket_type;
 socket_queue=ops.socket_queue;socket_flow=ops.socket_flow;socket_error=ops.socket_error;
 socket_eof=ops.socket_eof;socket_size=ops.socket_size;socket_generation=ops.socket_generation;
 entry_mask=ops.entry_mask;entry_last=ops.entry_last;entry_lastgen=ops.entry_lastgen;
 entry_object=ops.entry_object;fold=ops.fold}
let checked=ref 0
let observe f=try Ok(f())with O.Fault->Error"fault"|O.Stop->Error"bounded prefix"|error->Error(Printexc.to_string error)
let ops={A.kind=(fun o->match o.k with
|Reg _|Dirh _|Null|Zero|Rand->P.Always|Tty t->P.Terminal t|PipeR p->P.Reader p|PipeW p->P.Writer p
|Sockpair s->P.Pair(s.rx,s.tx)|Event e->P.Event((fun()->e.cnt),(fun()->e.egen))
|Timer t->P.Timer((fun()->t.ticks),(fun()->t.next))|Epoll table->P.Epoll table|Sock s->P.Socket s);
 readable=O.Tty.readable;terminal_generation=(fun t->t.O.Tty.in_gen);
 pipe_size=(fun p->O.Buffer.length p.pbuf);pipe_readers=(fun p->p.readers);pipe_writers=(fun p->p.writers);pipe_generation=(fun p->p.pgen);
 clock=O.mono_ns;socket_type=(fun s->s.stype);socket_queue=(fun s->not(Queue.is_empty s.udpq));socket_flow=(fun s->s.flow<>None);
 socket_error=(fun s->s.serr);socket_eof=(fun s->s.eof);socket_size=(fun s->O.Buffer.length s.rx);socket_generation=(fun s->s.sgen);
 entry_mask=(fun e->e.ev);entry_last=(fun e->e.last);entry_lastgen=(fun e->e.lastgen);entry_object=(fun e->e.eobj);
 fold=(fun table callback initial->O.Hashtbl.fold(fun _ e before->callback e before)table initial)}
let buffer length=let value=Buffer.create(max 0 length)in if length>0 then Buffer.add_string value(String.make length 'x');value
let run implementation ?fault ?stop ?(mutation=0) operation kind a b c mask generation=
 O.events:=[];O.ordinal:=0;O.fault:=fault;O.stop:=stop;O.identities:=[];O.now:=c;
 let read={pbuf=buffer(max 0(a mod 17));readers=b;writers=b;pgen=generation}
 and write={pbuf=buffer(max 0(b mod 17));readers=a;writers=a;pgen=generation+1}in
 let tty={O.Tty.id=0;visible=(a<>0);in_gen=generation}in
 let queue=Queue.create()in if a<>0 then Queue.add()queue;
 let socket={stype=(if kind=12 then 2 else 1);rx=buffer(max 0(a mod 17));eof=(b<>0);serr=c;flow=(if b land 2=0 then None else Some());sgen=generation;udpq=queue}in
 let object_={k=match kind with
 |0->Reg 0|1->Dirh(0,ref None)|2->Null|3->Zero|4->Rand|5->Tty tty|6->PipeR read|7->PipeW read
 |8->Sockpair{rx=read;tx=write;creator_pid=1}|9->Event{cnt=a;sema=false;egen=generation}
 |10->Timer{next=b;interval=0;ticks=a}|11->Epoll(Hashtbl.create ~random:false 8)|_->Sock socket}in
 let entry={ev=mask;eobj=object_;last=a;lastgen=b}in
 let table=Hashtbl.create ~random:false 8 in
 (match object_.k with Epoll _->object_.k<-Epoll table;
  for index=0 to 5 do
   let child={k=if mutation=9 then Epoll table else if index=2 then Null else Event{cnt=index mod 2;sema=false;egen=index}}in
   Hashtbl.add table index{ev=mask;eobj=child;last=a;lastgen=b}
  done|_->());
 let once=ref false in
 O.hook:=(fun name->match mutation,name with
 |1,"buffer"->read.writers<-read.writers+1;read.readers<-read.readers+1;Buffer.clear read.pbuf
 |2,"buffer"->socket.eof<-not socket.eof;socket.serr<-socket.serr+1;socket.flow<-Some();Buffer.clear socket.rx
 |3,"terminal"->object_.k<-Event{cnt=17;sema=false;egen=generation+7};entry.ev<-entry.ev lxor 8193;entry.last<-b;entry.lastgen<-c;tty.in_gen<-tty.in_gen+1
 |4,"clock"->(match object_.k with Timer t->t.ticks<-100;t.next<-0|_->());object_.k<-PipeR read;read.pgen<-c
 |5,"visit"when not !once->once:=true;entry.ev<-0;Hashtbl.iter(fun _ e->e.ev<-e.ev lor 1; e.lastgen<-generation+1)table
 |6,"visit"->(match Hashtbl.find_opt table 0 with Some e->e.eobj.k<-Null|None->())
 |7,"fold"when not !once->once:=true;Hashtbl.add table 9{ev=1;eobj={k=Null};last=0;lastgen=0}
 |_->());
 let value=observe(fun()->match implementation,operation with
 |Original,0->`Poll(O.poll_obj object_) |Frozen,0->`Poll(A.poll_obj ops object_) |Source,0->`Poll(P.poll_obj(source_ops ops)object_)
 |Original,1->`Word(O.ready_mask object_ mask) |Frozen,1->`Word(A.ready_mask ops object_ mask)
 |Source,1->`Word(P.mask_for(source_ops ops)object_ mask)
 |Original,2->`Word(O.gen_of object_) |Frozen,2->`Word(A.gen_of ops object_) |Source,2->`Word(P.gen_of(source_ops ops)object_)
 |Original,_->`Word(O.epi_events entry) |Frozen,_->`Word(A.epi_events ops entry)
 |Source,_->`Word(P.epi_events(source_ops ops)entry))in
 value,List.rev !(O.events),entry.ev,entry.last,entry.lastgen,read.readers,read.writers,read.pgen,tty.in_gen,socket.eof,socket.serr
let check ?fault ?stop ?mutation operation kind a b c mask generation=
 let old=run Original ?fault ?stop ?mutation operation kind a b c mask generation in
 let frozen=run Frozen ?fault ?stop ?mutation operation kind a b c mask generation in
 let fresh=run Source ?fault ?stop ?mutation operation kind a b c mask generation in
 incr checked;if old<>fresh||frozen<>fresh then begin let _,left,_,_,_,_,_,_,_,_,_=old and _,right,_,_,_,_,_,_,_,_,_=fresh in
 failwith(Printf.sprintf"readiness #%d op=%d kind=%d\n%s\n%s" !checked operation kind
  (String.concat"|"(List.map(fun(name,args)->name^":"^String.concat","(List.map string_of_int args))left))
  (String.concat"|"(List.map(fun(name,args)->name^":"^String.concat","(List.map string_of_int args))right)))end
let ()=
 let words=[min_int;-1;0;1;4;8192;0x80000000;max_int]in
 for kind=0 to 13 do for operation=0 to 3 do
  List.iter(fun a->List.iter(fun b->check operation kind a b 100 0x80002005 7)words)words;
  for mutation=0 to 7 do
   check ~mutation operation kind 1 2 100 0x80002005 7;
   for fault=0 to 14 do check ~fault ~mutation operation kind 0 2 100 0x80002005 7 done
  done
 done done;
 let rng=Random.State.make[|1729;0x52454144|]in
 let word()=if Random.State.bool rng then List.nth words(Random.State.int rng(List.length words))else Random.State.bits rng in
 for _=1 to 20000 do check ~mutation:(Random.State.int rng 8)(Random.State.int rng 4)(Random.State.int rng 14)(word())(word())(word())(word())(word())done;
 for stop=0 to 40 do check ~stop ~mutation:9 3 11 0 0 0 0x80000001 0 done;
 Printf.printf"PASS: %d kernel readiness value/state/field-order/fold/mutation/fault and bounded-cycle comparisons matched\n" !checked
let ()=
 O.fault:=None;O.stop:=None;O.hook:=(fun _->());
 let object_={k=Null}in let entry={ev=0x80002005;eobj=object_;last=0;lastgen=0}in
 let live : Kernel_objects.Layout.obj = {k=Null; fl=0; pos=0; refs=1; opath=""} in
 let registration : Kernel_objects.Layout.epi = {ev=entry.ev;data=0;eobj=live;last=entry.last;lastgen=entry.lastgen} in
 if Kernel_ready_bindings.poll_obj live<>O.poll_obj object_||Kernel_ready_bindings.ready_mask live entry.ev<>O.ready_mask object_ entry.ev
 ||Kernel_ready_bindings.gen_of live<>O.gen_of object_||Kernel_ready_bindings.epi_events registration<>O.epi_events entry then failwith"production readiness bridge";
 checked:= !checked+4;
 Printf.printf"PASS: %d total kernel readiness comparisons including actual production bridge typechecks\n" !checked
let ()=
 for stop=0 to 20 do check ~stop ~mutation:9 3 11 0 0 0 0 0 done;
 (* The result is compared after the native fold visits every registration,
    even once its callback stops evaluating entry readiness. *)
 let run implementation=
  O.events:=[];O.ordinal:=0;O.fault:=None;O.stop:=None;O.identities:=[];O.hook:=(fun _->());
  let table=Hashtbl.create ~random:false 131072 in
  let leaf={k=Null}in
  for index=0 to 99999 do Hashtbl.add table index{ev=1;eobj=leaf;last=0;lastgen=0}done;
  let result=match implementation with
   |Original->O.poll_obj{k=Epoll table}|Frozen->A.poll_obj ops{k=Epoll table}|Source->P.poll_obj(source_ops ops){k=Epoll table}in
  let visits=List.fold_left(fun n(name,_)->if name="visit"then n+1 else n)0 !(O.events)in
  result,visits in
 let old=run Original and frozen=run Frozen and fresh=run Source in
 if old<>fresh||frozen<>fresh||fresh<>((true,false,false),100000)then failwith"large fold short-circuit visitation";
 incr checked;
 Printf.printf"PASS: %d final kernel readiness comparisons including zero-mask cycles and100k complete fold visits\n" !checked
let ()=
 let object_={k=Event{cnt=1;sema=false;egen=7}}in
 let measure label poll=
  Gc.full_major();let before=Gc.allocated_bytes()and start=Sys.time()in
  for _=1 to 1000000 do if poll object_<>(true,true,false)then failwith"poll benchmark result"done;
  Printf.printf"Readiness %s event1M: %.0f allocated bytes,%.6f CPU seconds\n%!"label(Gc.allocated_bytes()-.before)(Sys.time()-.start)in
 measure"native"O.poll_obj;measure"frozen"(A.poll_obj ops);measure"Source"(P.poll_obj(source_ops ops))

let collect()=Gc.full_major();Gc.full_major()
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let require label value=incr checked;if not value then failwith label
let[@inline never] socket_scope implementation=
 let socket={stype=1;rx=buffer 3;eof=false;serr=0;flow=Some();sgen=9;udpq=Queue.create()}in
 let wrapper={k=Sock socket}in
 let socket=weak socket and owner=weak wrapper in
 let checkpoints=ref [] in
 let check phase=
  collect();checkpoints:=(phase,Weak.check owner 0,Weak.check socket 0):: !checkpoints in
 let observe phase value=
  check phase;
  require "socket callback received the original physical handle"
   (match Weak.get socket 0 with Some original->value==original|None->false);
  ignore(Sys.opaque_identity value)in
 let observed={ops with A.kind=(fun o->check"kind";ops.kind o);
  socket_type=(fun s->observe"type"s;s.stype);
  socket_flow=(fun s->observe"flow"s;s.flow<>None);
  socket_error=(fun s->observe"error"s;s.serr);
  socket_eof=(fun s->observe"eof"s;s.eof);
  socket_size=(fun s->observe"size"s;Buffer.length s.rx)}in
 let result=if implementation=Frozen then A.poll_obj observed wrapper else P.poll_obj(source_ops observed)wrapper in
 result,List.rev !checkpoints
let[@inline never] timer_scope implementation =
 let node={k=Timer{next=31;interval=0;ticks=0}}in
 let owner=weak node and checkpoints=ref [] in
 let mark name=collect();checkpoints:=(name,Weak.check owner 0):: !checkpoints in
 let ops={ops with A.kind=(fun o->mark"kind";match o.k with
  |Timer timer->P.Timer((fun()->mark"ticks";timer.ticks),(fun()->mark"deadline";timer.next))
  |_->assert false);clock=(fun()->mark"clock";30)}in
 let result=if implementation=Frozen then A.poll_obj ops node else P.poll_obj(source_ops ops)node in
 result,List.rev !checkpoints
let[@inline never] fold_scope implementation =
 let table=Hashtbl.create 1 in
 let wrapper={k=Epoll table}in
 let owner=weak wrapper in
 let entry={ev=1;eobj={k=Null};last=0;lastgen=0}in
 let saved=ref None and context=Lwt.new_key()and events=ref [] in
 let record stage=collect();events:=(stage,Lwt.get context,Weak.check owner 0):: !events in
 let ops={ops with A.fold=(fun borrowed callback before->
  require "epoll keeps the original table alias and initial value"(borrowed==table&&not before);
  record"fold";saved:=Some callback;false);
  entry_object=(fun actual->require "fold received the original registration"(actual==entry);
   record"entry";actual.eobj)}in
 let result=Lwt.with_value context(Some 47)(fun()->
  if implementation=Frozen then A.poll_obj ops wrapper else P.poll_obj(source_ops ops)wrapper)in
 let callback=Option.get !saved in
 let later=Lwt.with_value context(Some 59)(fun()->callback entry false)in
 result,later,List.rev !events
let ()=
 let native,source=socket_scope Frozen,socket_scope Source in
 let render(_,trace)=String.concat","(List.map(fun(name,owner,socket)->Printf.sprintf"%s:%b/%b"name owner socket)trace)in
 Printf.printf "Socket owner/handle live at callbacks: frozen=%s Source=%s\n%!"(render native)(render source);
 require "socket caller Weak windows changed" (native=source);
 let native,source=timer_scope Frozen,timer_scope Source in
 let render(_,trace)=String.concat","(List.map(fun(name,owner)->Printf.sprintf"%s:%b"name owner)trace)in
 Printf.printf "Timer owner live at callbacks: frozen=%s Source=%s\n%!"(render native)(render source);
 require "timer caller Weak windows changed"(native=source);
 require "stored epoll fold callback arity, aliases and context changed"
  (fold_scope Frozen=fold_scope Source);
 Printf.printf "PASS: %d kernel readiness checks including socket/timer Weak windows and stored epoll callback aliases\n%!" !checked
