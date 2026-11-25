module Host_vfs = Vfs
module Host_buffer = Buffer
module Host_queue = Queue
open Lwt.Infix
module R=Ocaml_kernel_object_io_reference
module Native=Production_object_io_binding
module Retention=Native.For_thread (struct type t = string ref end)
module P=Kernel_object_io
module A=Kernel_object_io_adapter
module I=Kernel_io
open R
let checks=ref 0 and comparisons=ref 0
let ensure text condition=incr checks;if not condition then failwith text
let error=function Harness_failure _ as exn->raise exn|Assert_failure _->"assert"|exn->Printexc.to_string exn
let phase promise=match Lwt.state promise with Lwt.Return value->`Return value|Lwt.Fail exn->`Fail(error exn)|Lwt.Sleep->`Pending
let pipe data readers writers generation=let buffer=Stdlib.Buffer.create 32 in Stdlib.Buffer.add_string buffer data;{pbuf=buffer;readers;writers;pgen=generation}
let kind_tag=function Reg _->0|Dirh _->1|Null->2|Zero->3|Rand->4|Tty _->5|PipeR _->6|PipeW _->7|Sockpair _->8|Event _->9|Timer _->10|Sock _->11|Epoll _->12
let operation_names=["snapshot-read";"snapshot-write";"buffer-read";"buffer-write";"ready-read";"ready-write";"read";"write";"send"]
type case={operation:int;kind:int;variant:int;flags:int;count:int;delivery:int;mutation:int;cancel:bool;waits:int;wait_answer:int;network:bool;destination:bool}
let base={operation=6;kind=0;variant=0;flags=0;count=8;delivery=0;mutation=0;cancel=false;waits=0;wait_answer=0;network=true;destination=false}
let capture ?fault_at ?(fault=Fault 77) original c=
 R.events:=[];R.ordinal:=0;R.failure:=None;R.hook:=(fun _->());R.delivery:=c.delivery;Stdlib.Queue.clear R.queue;R.raw:=[];
 R.wait_steps:=c.waits;R.wait_answer:=c.wait_answer;R.before_condition:=(fun()->());Hashtbl.reset shared_maps;
 let left=pipe(if c.variant land 1=0 then""else"abc") (if c.variant land 2=0 then 1 else 0) (if c.variant land 4=0 then 1 else 0) 19
 and right=pipe"right"1 1 29 in
 let tty={Tty.ready=c.variant land 1<>0;input="input"}and node={Vfs.ino=42;size=19}in
 let socket={stype=(if c.variant land 1=0 then 1 else 2);rx=Stdlib.Buffer.create 8;serr=(if c.variant land 2=0 then 0 else 104);
  eof=c.variant land 4<>0;flow=(if c.variant land 8=0 then None else Some 2);connecting=c.variant land 16<>0;
  udpq=Stdlib.Queue.create();peer=(if c.variant land 2=0 then None else Some("remote",53));lport=(if c.variant land 4=0 then 0 else 9000);sgen=13}in
 if c.variant land 8<>0 then Stdlib.Buffer.add_string socket.rx"rx";
 if c.variant land 16<>0 then Stdlib.Queue.add("peer",53,"datagram")socket.udpq;
 let event={cnt=(if c.variant land 1=0 then 0 else 7);sema=c.variant land 2<>0;egen=17}
 and timer={ticks=1;next=(if c.variant land 1=0 then 100 else 10);interval=(if c.variant land 2=0 then 0 else 3)}in
 let kind=match c.kind with 0->Reg node|1->Dirh()|2->Null|3->Zero|4->Rand|5->Tty tty|6->PipeR left|7->PipeW left|8->Sockpair{rx=left;tx=right}|9->Event event|10->Timer timer|11->Sock socket|_->Epoll()in
 let object_={k=kind;fl=c.flags;pos=2}in
 if c.variant land 16<>0 then Hashtbl.add shared_maps 42();
 Net.stack:=(if c.network then Some 7 else None);
 let once=ref false in
 R.hook:=(fun label->if not !once then match c.mutation,label with
 |1,"object.kind"->once:=true;object_.k<-Sock socket
 |2,"object.flags"->once:=true;object_.fl<-o_append
 |3,"object.flags"->once:=true;object_.k<-Null
 |4,"pipe.generation"->once:=true;left.readers<-0;right.readers<-0;left.pgen<-77
 |5,"pipe.writers"->once:=true;Stdlib.Buffer.add_string left.pbuf"changed";left.writers<-0
 |6,"event.generation"->once:=true;event.cnt<-8
 |7,"timer.interval"->once:=true;timer.next<-5;timer.ticks<-2
 |8,"socket.type"->once:=true;socket.stype<-2;socket.connecting<-true
 |9,"socket.connecting"->once:=true;socket.flow<-Some 9;socket.eof<-true
 |10,"network"->once:=true;Net.stack:=None;socket.peer<-Some("late",99)
 |11,"string.length"->once:=true;socket.serr<-88;socket.eof<-true;socket.stype<-2
 |12,"socket.peer"->once:=true;socket.eof<-true;socket.flow<-None
 |13,"wait"->once:=true;object_.k<-Null
 |14,"condition"->once:=true;object_.fl<-o_nonblock;left.writers<-0
 |15,"io.effects"->once:=true;object_.k<-Tty tty
 |16,"file.read"|16,"file.write"->once:=true;object_.pos<-100
 |_ ->());
 R.before_condition:=(fun()->if c.waits>0&& !(R.wait_steps)=0 then(left.writers<-0;right.readers<-0;object_.k<-Null));
 R.failure:=fault_at;R.fault:=fault;
 let text=Bytes.to_string(Bytes.of_string"abcdefgh")and address=64 in
 let destination=if c.destination then Some("explicit",54)else None in
 let start()=match c.operation with
 |0|1->let value=(if original then R.io_source else Native.io_source)~write:(c.operation=1)object_ in `Value(`Source value)
 |2|3->let buffer=if original then(match Observed.kind object_ with PipeR p|PipeW p->Observed.pipe_buffer p|Sockpair{rx;tx}->Observed.pipe_buffer(if c.operation=3 then tx else rx)|Sock s->Observed.socket_buffer s|_->assert false)
   else Kernel_object_io.native_buffer Native.object_io_native (c.operation=3)object_ in
   `Value(`Buffer(if buffer==left.pbuf then 0 else if buffer==right.pbuf then 1 else if buffer==socket.rx then 2 else 3))
 |4|5->let value=if original then(if I.wait_ready(R.io_source~write:(c.operation=5)object_)then Some()else None)
   else Kernel_object_io.native_ready Native.object_io_native (c.operation=5)object_ in `Value(`Ready value)
 |6->`Promise((if original then R.obj_read else Native.obj_read)()object_ address c.count)
 |7->`Promise((if original then R.obj_write else Native.obj_write)()object_ text)
 |_->`Promise((if original then R.sock_send else Native.sock_send)()socket object_ text destination)in
 let observed=Lwt.with_value R.context(Some"caller")(fun()->try start()with Harness_failure _ as exn->raise exn|exn->`Throw(error exn))in
 let get()=match observed with `Promise promise->`Phase(phase promise)|`Value value->`Value value|`Throw text->`Throw text in
 let states=ref[get()]and before=Stdlib.List.rev !(R.events)in
 (match observed with `Promise promise when c.cancel->Lwt.cancel promise|_->());
 while not(Stdlib.Queue.is_empty R.queue)do let wake=Stdlib.Queue.take R.queue in Lwt.with_value R.context(Some"resolver")wake;states:=get()::!states done;
 states:=get()::!states;
 let state=(kind_tag object_.k,object_.fl,object_.pos,left.readers,left.writers,left.pgen,Stdlib.Buffer.contents left.pbuf,
  right.readers,right.writers,right.pgen,Stdlib.Buffer.contents right.pbuf,tty.Tty.ready,tty.Tty.input,event.cnt,event.egen,timer.ticks,timer.next,timer.interval,
  socket.stype,socket.serr,socket.eof,socket.flow,socket.connecting,socket.peer,socket.lport,socket.sgen,Stdlib.Buffer.contents socket.rx,Stdlib.List.of_seq(Stdlib.Queue.to_seq socket.udpq), !(Net.stack))in
 let raws=Stdlib.List.map(fun promise->match Lwt.state promise with Lwt.Return()->"return"|Lwt.Fail e->error e|Lwt.Sleep->"pending")!(R.raw)in
 R.failure:=None;R.hook:=(fun _->());R.before_condition:=(fun()->());
 Stdlib.List.rev !states,before,Stdlib.List.rev !(R.events),state,raws
let compare_case ?fault_at ?fault c=
 let old=capture ?fault_at ?fault true c and fresh=capture ?fault_at ?fault false c in
 incr checks;incr comparisons;
 if old<>fresh then begin
  let show(states,_,events,_,_)=String.escaped(Marshal.to_string states[])^"\n"^String.concat"\n"(List.map(fun(n,v,s)->n^":"^String.concat"|"v^"@"^Option.value s~default:"none")events)in
  failwith(Printf.sprintf"object IO mismatch %d op%s kind%d variant%d flags%d delivery%d mutation%d fault%s\nOLD\n%s\nNEW\n%s" !comparisons(List.nth operation_names c.operation)c.kind c.variant c.flags c.delivery c.mutation(Option.fold~none:"none"~some:string_of_int fault_at)(show old)(show fresh))
 end;old
let ()=
 for operation=0 to 8 do for kind=0 to 12 do for variant=0 to 31 do
  ignore(compare_case{base with operation;kind;variant;flags=(if variant land 4=0 then o_nonblock else o_append);count=(if variant land 2=0 then 3 else 8)})
 done done done;
 Printf.printf"PASS: %d kind/flag/state observation and canonical checked-program comparisons\n%!" !comparisons
let ()=
 for operation=6 to 8 do for kind=0 to 12 do
  List.iter(fun variant->List.iter(fun delivery->for mutation=0 to 16 do
   ignore(compare_case{base with operation;kind;variant;delivery;mutation;flags=(if variant land 1=0 then 0 else o_nonblock lor o_append);cancel=delivery=5})
  done)[0;1;2;3;4;5])[0;3;24]
 done done;
 Printf.printf"PASS: %d ordered mutable-field/async-resolution/rejection/cancellation comparisons\n%!" !comparisons;
 List.iter(fun operation->for kind=0 to 12 do
  List.iter(fun variant->List.iter(fun delivery->
   let c={base with operation;kind;variant;delivery;flags=o_nonblock lor o_append;mutation=11}in
   let _,_,events,_,_=compare_case c in
   List.iteri(fun position _->ignore(compare_case~fault_at:position c))events
  )[0;3])[0;3;24]
 done)[0;1;2;3;4;5;6;7;8];
 Printf.printf"PASS: %d primitive-fault prefixes against the frozen original envelope\n%!" !comparisons;
 for mutation=0 to 16 do
  for operation=6 to 7 do
   ignore(compare_case{base with operation;kind=6;variant=0;waits=7;mutation});
   ignore(compare_case{base with operation;kind=5;variant=0;waits=3;mutation;cancel=true})
  done
 done;
 ignore(compare_case{base with kind=6;waits=100000});
 Printf.printf"PASS: live-object and readiness re-observation, cancellation, 100000 uncapped external wakes (%d total comparisons)\n%!" !comparisons
let last values=List.hd(List.rev values)
let ()=
 let completed c=let states,_,_,_,_=compare_case c in last states in
 ensure"file invocation throw became a failed promise"(match completed{base with delivery=2}with `Throw _->true|_->false);
 ensure"file rejection became a synchronous throw"(match completed{base with delivery=1}with `Phase(`Fail _)->true|_->false);
 List.iter(fun delivery->
  let c={base with delivery}in let _,_,events,_,_=compare_case c in
  let position=match List.filter_map(fun(index,(name,_,_))->if name="object.position"then Some index else None)(List.mapi(fun i event->i,event)events)|>List.rev with position::_->position|[]->raise(Harness_failure"file continuation had no position read")in
  let states,_,_,_,_=compare_case~fault_at:position c in
  ensure"resolved/pending bind fault phase changed"(match delivery,last states with 0,`Throw _|3,`Phase(`Fail _)->true|_->false);
  let guarded=try ignore(capture~fault_at:position~fault:(Harness_failure"driver")false c);false with Harness_failure"driver"->true in
  ensure"harness invariant became an ordinary compared native error"guarded
 )[0;3];
 List.iter(fun c->let _,_,events,_,_=compare_case c in ensure"asynchronous primitive resumed in resolver scope"(List.for_all(fun(_,_,scope)->scope=Some"caller")events))
 [{base with delivery=3};{base with operation=7;delivery=3};{base with kind=6;waits=3};{base with operation=8;kind=11;variant=24;mutation=10}];
 let states,_,_,_,_=compare_case{base with kind=6;variant=0}in
 ensure"nonprogress contract did not remain explicitly pending"(List.for_all((=)(`Phase `Pending))states);
 let _,_,events,_,_=compare_case{base with operation=8;kind=11;variant=24;mutation=10}in
 ensure"transport lost captured network after reentrant stack mutation"(List.exists(fun(name,values,_)->name="transport.effects"&&values=["7"])events);
 Printf.printf"PASS: explicit throw/fail/pending, strict driver, caller-scope and captured-network contracts (%d checks; %d comparisons)\n%!" !checks !comparisons
let weak value=let slot=Weak.create 1 in Weak.set slot 0(Some value);slot
let collect()=Gc.full_major();Gc.full_major()
let retention original write cancel=
 let setup()=
  R.failure:=None;R.hook:=(fun _->());R.events:=[];R.ordinal:=0;R.delivery:=(if cancel then 5 else 3);R.raw:=[];Stdlib.Queue.clear R.queue;
  let marker=Bytes.to_string(Bytes.make 1048576 'T')in let thread=ref marker in
  let node={Vfs.ino=77;size=19}in let object_={k=Reg node;fl=0;pos=0}in
  let data=Bytes.to_string(Bytes.make 1048576 'D')in
  let watches=[weak(Obj.repr thread);weak(Obj.repr marker);weak(Obj.repr object_);weak(Obj.repr node)]@(if write then[weak(Obj.repr data)]else[])in
  let promise=if write then(if original then R.obj_write else Retention.obj_write)thread object_ data
   else(if original then R.obj_read else Retention.obj_read)thread object_ 64 8 in
  let pending=match !(R.raw)with p::_->p|[]->raise(Harness_failure"retention fixture has no observable pending file IO")in
  promise,pending,watches in
 let promise,pending,watches=setup()in
 ensure"retention file primitive was not pending"(phase promise=`Pending);collect();
 let before=List.map(fun slot->Weak.check slot 0)watches in
 ensure"pending checked IO lost its original retry capabilities"(List.for_all Fun.id before);
 if cancel then Lwt.cancel promise else begin
  let wake=if Stdlib.Queue.is_empty R.queue then raise(Harness_failure"missing file completion")else Stdlib.Queue.take R.queue in
  Lwt.with_value R.context(Some"foreign-resolver")wake
 end;
 ensure"file IO did not settle"(phase promise<>`Pending);
 ensure"retention cancellation did not propagate"(not cancel||match Lwt.state pending with Lwt.Fail Lwt.Canceled->true|_->false);
 collect();ensure"cancelled IO retained thread/object/data"(List.for_all(fun slot->not(Weak.check slot 0))watches);
 before
let ()=
 List.iter(fun write->List.iter(fun cancel->ensure"raw/production pending retry retention differed"(retention true write cancel=retention false write cancel))[false;true])[false;true];
 Printf.printf"PASS: raw-original/current-production thread/object/node/write-data retry retention and settle/cancel release (%d checks; %d comparisons)\n%!" !checks !comparisons
let ()=
 List.iter(fun count->List.iter(fun flags->for kind=0 to 12 do
  ignore(compare_case{base with count;flags;kind;variant=24});
  ignore(compare_case{base with operation=7;count;flags;kind;variant=3})
 done)[min_int;-1;0;o_append;o_nonblock;o_append lor o_nonblock;max_int])[min_int;-1;0;1;7;8;9;max_int];
 List.iter(fun network->List.iter(fun destination->List.iter(fun variant->for mutation=0 to 16 do
  ignore(compare_case{base with operation=8;kind=11;variant;network;destination;mutation})
 done)[0;3;24;31])[false;true])[false;true];
 Printf.printf"PASS: native-word count/flag boundaries and all network/destination branches (%d checks; %d comparisons)\n%!" !checks !comparisons

let () =
 let marker = Fault 213 in
 let socket = {stype=1;rx=Buffer.create 8;serr=0;eof=false;flow=Some 2;
  connecting=false;udpq=Stdlib.Queue.create ();peer=None;lport=12;sgen=0} in
 let object_ = {k=Sock socket;fl=0;pos=0} in
 let payload = Bytes.to_string (Bytes.make 4096 'p') in
 let observe execute =
  let phases = ref [] in
  let transport actual network =
   ensure "send passed a different socket" (actual == socket);
   phases := network :: !phases;
   raise marker
  in
  let matched = try ignore (execute transport () socket object_ payload None); false
    with caught -> caught == marker in
  matched,List.rev !phases
 in
 let effects = Native.object_io_effects in
 let frozen transport =
  A.send {A.native=effects.P.native;io=effects.io;perform=effects.perform;transport;
    perform_transport=effects.perform_transport}
 and checked transport = P.send {effects with P.transport} in
 R.failure := None;
 R.hook := (fun _ -> ());
 Net.stack := Some 7;
 let expected = observe frozen and actual = observe checked in
 ensure "frozen send changed synchronous transport exception or captured stack" (expected = actual && actual = (true,[Some 7]));
 Printf.printf "PASS: frozen send preserves physical socket, captured stack and exact synchronous exception.\n%!"

let () =
  let module Vfs = Host_vfs in
  let module Buffer = Host_buffer in
  let module Queue = Host_queue in
  let open Kernel_objects.Layout in
  let pipe = {pbuf=Buffer.create 4;readers=2;writers=3;pgen=5} in
  let socket = {
    domain=2;stype=2;flow=None;connecting=false;rx=Buffer.create 4;eof=false;serr=0;
    lport=0;peer=None;udpq=Queue.create ();wq=Lwt.return_unit;sgen=7
  } in
  let file = Vfs.new_file "z" in
  let node = {k=Reg file;fl=2;pos=3;refs=1;opath="/checked"} in
  let observed = ref [] in
  let invalid = Failure "wrong object kind" in
  let fail () = raise invalid in
  let waiter, wake = Lwt.wait () in
  let provider = Kernel_io_effect_provider.make ((=) file.ino)
    (fun inode offset data -> observed := (inode,offset,data)::!observed)
    (fun count -> String.make count 'r') (fun () -> pipe.pbuf)
    (fun deadline condition -> assert (deadline=9 && condition () = Some ()); waiter)
    (fun () -> Some ()) Kernel_object_io.native_wait_result
    (fun () -> 7) (fun () -> ()) fail fail fail fail fail fail node
    (fun data -> Lwt.return (String.length data)) (fun () -> Lwt.return 0) in
  assert (provider.file_size () = 1 && provider.shared () && provider.position () = 3);
  provider.mirror 13 "borrowed";
  assert (!observed = [(file.ino,13,"borrowed")]);
  provider.set I.Io_position 17;
  assert (node.pos = 17);
  node.k <- Event {cnt=2;sema=true;egen=3};
  provider.set I.Io_count 5;
  provider.set I.Io_generation 7;
  (match node.k with Event {cnt;egen;_} -> assert (cnt=5 && egen=7) | _ -> assert false);
  node.k <- Timer {next=2;interval=3;ticks=5};
  provider.set I.Io_ticks 11;
  provider.set I.Io_next 13;
  (match node.k with Timer {ticks;next;_} -> assert (ticks=11 && next=13) | _ -> assert false);
  node.k <- PipeW pipe;
  provider.set I.Io_generation 19;
  assert (pipe.pgen = 19);
  node.k <- Sockpair {rx=pipe;tx=pipe;creator_pid=2};
  provider.set I.Io_generation 23;
  assert (pipe.pgen = 23);
  provider.buffer_add "live";
  assert (provider.buffer_sub 1 2 = "iv");
  provider.buffer_clear ();
  assert (Buffer.length pipe.pbuf = 0);
  node.k <- Sock socket;
  provider.set I.Io_error 29;
  assert (socket.serr = 29);
  let payload = Bytes.to_string (Bytes.of_string "datagram") in
  Queue.add ("peer",31,payload) socket.udpq;
  assert (Option.get (provider.take_datagram ()) == payload && Queue.is_empty socket.udpq);
  let waited = provider.wait 9 in
  assert (Lwt.is_sleeping waited);
  Lwt.wakeup wake (`Ok ());
  assert (Lwt.state waited = Lwt.Return true);
  (try ignore (provider.shared ()); assert false with fault -> assert (fault == invalid));
  print_endline "PASS: checked object I/O effects use the live file, event, timer, pipe, packet, wait and fault owners."
