module N=Kernel_network
module A=Kernel_network_adapter
module R=Ocaml_kernel_network_reference
module P=Kernel_process
module D=Kernel_syscall
open R
open Lwt.Infix
let effects arg={
 A.arg;pid=(fun p->p.process_state.P.proc_pid);
 pipe=(fun capacity readers writers generation->{pbuf=Buffer.create capacity;readers;writers;pgen=generation});
 pair=(fun flags creator rx tx->R.mkobj ~fl:flags(Sockpair{rx;tx;creator_pid=creator}));
 socket=(fun capacity initial->{domain=initial.N.socket_domain;stype=initial.N.socket_type;flow=initial.N.socket_flow;connecting=initial.N.socket_connecting;
  rx=Buffer.create capacity;eof=initial.N.socket_eof;serr=initial.N.socket_error;lport=initial.N.socket_port;peer=initial.N.socket_peer;
  udpq=Queue.create();wq=Lwt.return_unit;sgen=initial.N.socket_generation});
 object_=(fun flags socket->R.mkobj ~fl:flags(Sock socket));install=(fun p o cloexec->R.install_fd ~cloexec p o);
 write16=Guest.set_u16;write32=Guest.set_u32;read32=Guest.get_u32;
 fd=(fun p fd->Option.map(fun f->f.obj)(R.get_fd p fd));
 view=(fun o->{N.object_flags=o.fl;object_type=(match o.k with Sock k->N.Object_socket k|Sockpair _->N.Object_pair|Other->N.Object_other)});
 state=(fun k->{N.socket_domain=k.domain;socket_type=k.stype;socket_flow=k.flow;socket_connecting=k.connecting;socket_eof=k.eof;
  socket_error=k.serr;socket_port=k.lport;socket_peer=k.peer;socket_generation=k.sgen});
 get=R.get_word;set=R.set_word;peer=R.set_peer;read_address=R.read_sockaddr;write_address=R.write_sockaddr;
 stack=(fun()-> !(Net.stack));local_ip=(fun net->net.Net.local_ip());allowed=(fun ip port-> !(Net.allowed)ip port);
 denied=(fun p ip port->Log.info(fun m->m "[%d] connect to %s:%d denied by egress policy"p.process_state.P.proc_pid ip port));
 trace=(fun()-> !(R.trace));log_connect=(fun p ip port->Log.info(fun m->m "[%d] connect %s:%d"p.process_state.P.proc_pid ip port));
 connect=(fun net ip port->net.Net.connect ip port);async=R.Lwt.async;flow=R.set_flow;append=(fun k data->Buffer.add_string k.rx data);
 read=(fun flow->flow.Net.read());notify=R.notify;
 log_failed=(fun p ip port message->Log.info(fun m->m "[%d] connect %s:%d failed: %s"p.process_state.P.proc_pid ip port message))
}
let action p=function D.Sys_socketpair->N.sys_socketpair p|D.Sys_socket->N.sys_socket p|D.Sys_connect->N.sys_connect p|D.Sys_bind->N.sys_bind p|D.Sys_sockname local->N.sys_sockname p local|_->assert false
let err=function R.Fault->"fault"|R.Foreign n->"foreign:"^string_of_int n|e->Printexc.to_string e
let promise_state unitpromise=match Real_lwt.state unitpromise with Real_lwt.Sleep->`Sleep|Real_lwt.Return()->`Return|Real_lwt.Fail e->`Fail(err e)
let int_state promise=match Real_lwt.state promise with Real_lwt.Sleep->`Sleep|Real_lwt.Return n->`Return n|Real_lwt.Fail e->`Fail(err e)
type config={args:int array;object_kind:int;stype:int;domain:int;flags:int;flow:bool;connecting:bool;eof:bool;serr:int;lport:int;peer:(string*int)option;
 generation:int;network:bool;allowed:bool;destination:(string*int)option;capacity:int;delay:int;connect_error:string option;connect_reject:exn option;
 read_replies:[`Data of string|`Eof|`Error of string]list;read_reject:exn option;trace:bool;mutation:int}
let base={args=[|0;0x1000;0x2000;0x3000;0;0|];object_kind=0;stype=1;domain=2;flags=0;flow=false;connecting=false;eof=false;serr=0;lport=0;peer=None;
 generation=max_int;network=true;allowed=true;destination=Some("192.0.2.1",443);capacity=128;delay=0;connect_error=None;connect_reject=None;
 read_replies=[`Data"hello";`Data"\000world";`Eof];read_reject=None;trace=false;mutation=0}
let count=ref 0
let capture ?failure ?(error=R.Fault)c kind original=
 R.failure:=None;R.error:=error;R.hook:=(fun _->());R.events:=[];R.index:=0;R.jobs:=[];R.sockets:=[];
 R.next_object:=100;R.Buffer.next:=0;R.Queue.next:=0;Hashtbl.clear Guest.memory;Hashtbl.clear Guest.words;Hashtbl.clear R.addresses;
 let pending:(unit->unit)list ref=ref[]in
 let defer bit promise=if c.delay land bit=0 then promise else let gate,resolver=Real_lwt.wait()in
  pending:= !pending@[fun()->Real_lwt.on_any promise(fun value->Real_lwt.wakeup_later resolver value)(fun e->Real_lwt.wakeup_later_exn resolver e)];gate in
 let replies=ref c.read_replies in
 let flow={Net.id=1;read=(fun()->R.emit "flow.read"[1][];
  let promise=match c.read_reject with Some e->Lwt.fail e|None->let reply=match !replies with []->`Eof|reply::rest->replies:=rest;reply in Lwt.return reply in defer 2 promise);
  write=(fun _->Lwt.return(Ok()));close=(fun()->Lwt.return_unit)}in
 let k={domain=c.domain;stype=c.stype;flow=(if c.flow then Some flow else None);connecting=c.connecting;rx=Buffer.create 4096;eof=c.eof;serr=c.serr;
  lport=c.lport;peer=c.peer;udpq=Queue.create();wq=Lwt.return_unit;sgen=c.generation}in ignore(R.socket_id k);
 let second={k with rx=Buffer.create 4096;flow=None;sgen=17}in ignore(R.socket_id second);
 let x={pbuf=Buffer.create 4096;readers=3;writers=4;pgen=5}and y={pbuf=Buffer.create 4096;readers=6;writers=7;pgen=8}in
 let obj={oid=10;k=(match c.object_kind with 0->Sock k|1->Sockpair{rx=x;tx=y;creator_pid=7}|_->Other);fl=c.flags;pos=11;refs=12;opath="/original"}in
 let p={process_state=P.initial 7 None(Hashtbl.create 8)()}in
 if c.object_kind<>3 then Hashtbl.replace p.process_state.P.proc_fds c.args.(0){obj;cloexec=false};
 let th={proc=p;ctx={Guest.id=9;registers=Array.make 40 0}}in Array.iteri(fun i value->th.ctx.registers.(i)<-value)c.args;
 Hashtbl.replace Guest.words c.args.(2)c.capacity;Hashtbl.replace R.addresses c.args.(1)c.destination;
 let net={Net.id=2;connect=(fun ip port->R.emit "connect"[port][ip];let result=match c.connect_reject with Some e->Lwt.fail e|None->Lwt.return(match c.connect_error with None->Ok flow|Some message->Error message)in defer 1 result);
  local_ip=(fun()->R.emit "local.ip"[][];"192.0.2.9")}in
 R.Net.stack:=(if c.network then Some net else None);R.Net.allowed:=(fun ip port->R.emit "allowed"[port][ip];c.allowed);R.trace:=c.trace;
 Real_lwt.async_exception_hook:=(fun e->R.events:=("async.error",[],[err e],Real_lwt.get R.scope)::!(R.events));
 let once=ref false in
 R.hook:=(fun name->match c.mutation,name with
 |1,"address.read"->obj.fl<-obj.fl lor 0x800
 |2,"address.read"->obj.k<-Sock second
 |3,"allowed"->R.Net.stack:=None;k.flow<-Some flow
 |4,"notify"->k.sgen<-k.sgen+19
 |5,"buffer.append"->k.sgen<-42
 |6,"socket.connecting"->k.sgen<-max_int
 |7,"local.ip"->k.lport<-99
 |8,"install"->p.process_state<-{p.process_state with P.proc_pid=p.process_state.P.proc_pid+1}
 |9,"object.new"->th.ctx.registers.(1)<-0x80000
 |10,"register" when not !once->once:=true;th.ctx.registers.(1)<-c.args.(1)lor 0x800
 |11,"connect"->obj.fl<-0;k.sgen<-99
 |12,"socket.peer"->R.trace:=true
 |13,"socket.flow"->k.sgen<-(-1)
 |14,"notify"->k.flow<-None
 |15,"write32"->th.ctx.registers.(3)<-0x4000
 |16,"write16"->th.ctx.registers.(2)<-0x5000
 |17,"local.ip"->obj.k<-Other
 |18,"allowed"->k.connecting<-true
 |19,"notify"->th.ctx.registers.(1)<-0x9999;p.process_state<-{p.process_state with P.proc_pid=31}
 |20,"address.read"->Hashtbl.replace p.process_state.P.proc_fds c.args.(0){obj={obj with oid=99;k=Other};cloexec=true}
 |_->());
 R.events:=[];R.index:=0;R.failure:=failure;
 let run()=if original then R.syscall th kind else A.perform(effects(R.reg th))(action p kind)in
 let answer=try Ok(Real_lwt.with_value R.scope(Some 700)run)with e->Error(err e)in
 let sock_snapshot (k:R.sock)=k.domain,k.stype,Option.map(fun (f:Net.flow)->f.Net.id)k.flow,k.connecting,Real_buffer.contents k.rx.raw,k.eof,k.serr,k.lport,k.peer,k.udpq.qid,
  List.of_seq(Real_queue.to_seq k.udpq.raw),promise_state k.wq,k.sgen in
 let pipe_snapshot b=b.pbuf.bid,Real_buffer.contents b.pbuf.raw,b.readers,b.writers,b.pgen in
 let object_snapshot o=let data=match o.k with Other->`Other|Sock k->`Sock(R.socket_id k)|Sockpair{rx;tx;creator_pid}->`Pair(pipe_snapshot rx,pipe_snapshot tx,creator_pid)in
  o.oid,data,o.fl,o.pos,o.refs,o.opath in
 let snap()=
  let status=match answer with Error s->`Throw s|Ok p->(int_state p:>[`Sleep|`Return of int|`Fail of string|`Throw of string])in
  let fds=Hashtbl.fold(fun fd f xs->(fd,f.cloexec,object_snapshot f.obj)::xs)p.process_state.P.proc_fds[]|>List.sort compare in
  let sockets=List.map(fun(k,id)->id,sock_snapshot k)!(R.sockets)|>List.sort compare in
  let memory=Hashtbl.fold(fun address text xs->(address,text)::xs)Guest.memory[]|>List.sort compare in
  status,List.rev !(R.events),(p.process_state.P.proc_pid,fds,sockets,object_snapshot obj,pipe_snapshot x,pipe_snapshot y,memory,Array.to_list th.ctx.registers,
   List.map promise_state !(R.jobs),!replies,!(R.next_object),!(R.Buffer.next),!(R.Queue.next),Option.map(fun n->n.Net.id)!(R.Net.stack),!(R.trace))in
 let phases=ref[snap()]in
 let rec drain limit=if limit=0 then failwith"fake network queue did not quiesce"else match !pending with []->()|wake::rest->pending:=rest;
  Real_lwt.with_value R.scope(Some 999)(fun()->R.events:=("wake",[],[],Real_lwt.get R.scope)::!(R.events);wake());
  phases:=snap()::!phases;drain(limit-1)in drain 1000;List.rev !phases
let check ?failure ?error c kind=
 let expected=capture ?failure ?error c kind true in let actual=capture ?failure ?error c kind false in incr count;
 if expected<>actual then begin
 Printf.eprintf"Network mismatch #%d kind=%s obj=%d stype=%d flags=%#x mutation=%d delay=%d failure=%s\n" !count
  (match kind with D.Sys_socketpair->"socketpair"|D.Sys_socket->"socket"|D.Sys_connect->"connect"|D.Sys_bind->"bind"|D.Sys_sockname b->if b then"getsockname"else"getpeername"|_->"?")c.object_kind c.stype c.flags c.mutation c.delay(match failure with None->"none"|Some n->string_of_int n);
 let dump phases=List.iteri(fun i(status,events,_)->Printf.eprintf"phase=%d status=%s\n"i(match status with `Sleep->"sleep"|`Return n->"return:"^string_of_int n|`Fail e->"fail:"^e|`Throw e->"throw:"^e);
  List.iter(fun(name,values,strings,scope)->Printf.eprintf" %s [%s] [%s] scope=%s\n"name(String.concat","(List.map string_of_int values))(String.concat","(List.map String.escaped strings))(match scope with None->"none"|Some n->string_of_int n))events)phases in
 dump expected;dump actual;failwith"network policy differs"end;expected
let has name events=List.exists(fun(n,_,_,_)->n=name)events
let last xs=List.hd(List.rev xs)
let assert_contract label condition=incr count;if not condition then failwith("network contract: "^label)
let contracts()=
 let c={base with delay=3}in
 let phases=capture c D.Sys_connect true in let(before,events,_)=List.hd phases and(after,after_events,_)=last phases in
 assert_contract "blocking connect suspends before completion"(before=`Sleep&&has"connect"events&&not(has"socket.flow"events));
 assert_contract "blocking connect finishes while pump drains"(after=`Return 0&&has"flow.read"after_events);
 assert_contract "connect and pump callbacks retain caller scope"(List.for_all(fun(name,_,_,scope)->not(List.mem name["socket.flow";"flow.read";"buffer.append";"notify"])||scope=Some 700)after_events);
 assert_contract "wake driver uses a distinct scope"(List.for_all(fun(name,_,_,scope)->name<>"wake"||scope=Some 999)after_events);
 let phases=capture{base with flags=0x800;delay=1}D.Sys_connect true in let(before,events,_)=List.hd phases in
 assert_contract "nonblocking connect returns EINPROGRESS before completion"(before=`Return(-115)&&not(has"socket.flow"events));
 let(_,events,_)=last(capture{base with object_kind=3}D.Sys_connect true)in
 assert_contract "missing descriptor still decodes sockaddr"(has"address.read"events);
 let(status,events,_)=last(capture{base with stype=2;network=false;allowed=false;flow=true;connecting=true}D.Sys_connect true)in
 assert_contract "datagram connect only stores peer"(status=`Return 0&&has"socket.peer"events&&not(has"allowed"events)&&not(has"connect"events));
 let(status,events,_)=last(capture{base with allowed=false}D.Sys_connect true)in
 assert_contract "egress denial logs without setting connecting"(status=`Return(-13)&&has"log"events&&not(has"socket.connecting"events));
 let(status,events,_)=last(capture{base with flow=true}D.Sys_connect true)in
 assert_contract "existing flow rejected before egress guard"(status=`Return(-106)&&not(has"allowed"events))
let control_cases()=
 let cases=ref[]in let add kind c=cases:=(kind,c)::!cases in
 List.iter(fun domain->for low=0 to 255 do List.iter(fun high->
  add D.Sys_socket{base with args=[|domain;low lor high;0;0;0;0|]}
 )[0;0x800;0x80000;0x80800]done)[-1;0;1;2;10;17;min_int;max_int];
 List.iter(fun flags->List.iter(fun out->add D.Sys_socketpair{base with args=[|(-1);flags;(-1);out;0;0|]})[0;0x2000;max_int-2;min_int])
 [0;1;2;0x800;0x80000;0x80800;min_int;max_int];
 for object_kind=0 to 3 do
  List.iter(fun stype->List.iter(fun flow->List.iter(fun connecting->List.iter(fun network->List.iter(fun allowed->
   List.iter(fun destination->List.iter(fun flags->List.iter(fun connect_error->for delay=0 to 3 do
    List.iter(fun read_replies->List.iter(fun trace->
     add D.Sys_connect{base with object_kind;stype;flow;connecting;network;allowed;destination;flags;connect_error;delay;read_replies;trace}
    )[false;true])[[`Data"first";`Data"\000second";`Eof];[`Eof];[`Data"last";`Error"reset"]]
   done)[None;Some"refused"])[0;0x800])[None;Some("192.0.2.1",443)])
  [false;true])[false;true])[false;true])[false;true]) [0;1;2;17];
  List.iter(fun destination->add D.Sys_bind{base with object_kind;destination})[None;Some("",0);Some("peer",1);Some("peer",-1);Some("peer",max_int)];
  List.iter(fun local->List.iter(fun network->List.iter(fun lport->List.iter(fun peer->List.iter(fun capacity->List.iter(fun domain->
   add(D.Sys_sockname local){base with object_kind;network;lport;peer;capacity;domain}
  )[2;10;17;min_int])[-1;0;1;2;128;max_int])[None;Some("peer",99)])[0;1;-1;max_int])[false;true])[false;true]
 done;
 List.iter(fun delay->List.iter(fun connect_reject->List.iter(fun flags->add D.Sys_connect{base with delay;connect_reject;flags})[0;0x800])
  [Some R.Fault;Some(R.Foreign 13);Some(Failure"connect failure")]) [0;1;2;3];
 List.iter(fun delay->List.iter(fun read_reject->add D.Sys_connect{base with delay;read_reject})
 [Some R.Fault;Some(R.Foreign 104);Some(Failure"read failure")])[0;1;2;3];
 List.rev !cases
let large_pump()=
 R.failure:=None;R.hook:=(fun _->());R.events:=[];R.jobs:=[];
 let replies=ref 100000 in
 let flow={Net.id=1;read=(fun()->if !replies=0 then Lwt.return `Eof else(decr replies;Lwt.return(`Data"")));
 write=(fun _->Lwt.return(Ok()));close=(fun()->Lwt.return_unit)}in
 let k={domain=2;stype=1;flow=Some flow;connecting=false;rx=Buffer.create 1;eof=false;serr=0;lport=0;peer=None;udpq=Queue.create();wq=Lwt.return_unit;sgen=0}in
 R.events:=[];
 let original()=let rec read()=flow.Net.read() >>=function
  |`Data data->Buffer.add_string k.rx data;R.set_word k N.Socket_generation(k.sgen+1);R.notify();read()
  |`Eof->R.set_word k N.Socket_eof 1;R.set_word k N.Socket_generation(k.sgen+1);R.notify();Lwt.return_unit
  |`Error _->assert false in read()in
 ignore(original());let expected=k.eof,k.sgen,List.rev !(R.events)in
 replies:=100000;k.eof<-false;k.sgen<-0;R.events:=[];
 ignore(A.pump(effects(fun _->assert false))(N.pump_step k flow));
 assert_contract "100k immediate detached-read pump steps"(expected=(k.eof,k.sgen,List.rev !(R.events)));R.events:=[]
let ()=
 contracts();let cases=control_cases()in
 List.iter(fun(kind,c)->ignore(check c kind))cases;
 let targeted=List.filteri(fun i _->i mod 499=0)cases@
  [D.Sys_socketpair,{base with args=[|0;0x80800;0;0x2000;0;0|]};D.Sys_socket,{base with args=[|2;0x80801;0;0;0;0|]};
   D.Sys_connect,{base with delay=3;trace=true};D.Sys_connect,{base with delay=3;flags=0x800;connect_error=Some"refused"};
   D.Sys_sockname true,{base with object_kind=1;capacity=16};D.Sys_sockname true,base]in
 let errors=[R.Fault;R.Foreign 17;Failure"primitive failure"]in
 List.iter(fun(kind,c)->for mutation=0 to 20 do
  let c={c with mutation}in let(_,events,_)=last(check c kind)in
  List.iteri(fun failure _->List.iter(fun error->ignore(check ~failure ~error c kind))errors)
   (List.filter(fun(name,_,_,_)->name<>"wake"&&name<>"async.error")events)
 done)targeted;
 let rng=Random.State.make[|0x4e455457;0x534f4d41|]in
 let word()=Random.State.bits rng lxor(Random.State.bits rng lsl 30)lxor(Random.State.int rng 8 lsl 60)in
 for _=1 to 10000 do
  let kind,c=List.nth cases(Random.State.int rng(List.length cases))in
  let c={c with flags=word();generation=word();lport=word();serr=word();eof=Random.State.bool rng;mutation=Random.State.int rng 21}in
  ignore(check c kind)
 done;
 large_pump();
 Printf.printf"PASS: %d socket-control comparisons match original OCaml, including creation/defaults, descriptor/address order, bind/names, egress and nonblocking connect, scoped detached pumps, live state, async exceptions, fault prefixes and100k unbounded read steps.\n" !count
