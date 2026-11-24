open Lwt.Infix
module O=Ocaml_boot_network_reference
module A=Boot_network_adapter
type implementation = Original | Frozen_adapter | Source

let make implementation ops =
 match implementation with
 | Original -> O.make ()
 | Frozen_adapter -> A.make ops
 | Source -> Boot_network.make {
  Boot_network.address=ops.A.address;address_text=ops.address_text;
  to_buffer=ops.to_buffer;to_text=ops.to_text;
  tcp=ops.tcp;connect=ops.connect;read=ops.read;write=ops.write;close=ops.close;
  error=ops.error;write_error=ops.write_error;
  udp=ops.udp;send=ops.send;listen=ops.listen;
  ip=ops.ip;prefixes=ops.prefixes;prefix_address=ops.prefix_address
 }

let checked=ref 0
let observe f=try Ok(f())with e->Error(Printexc.to_string e)
let phase ?(cancel=false) f render=match try `Promise(f())with e->`Thrown(Printexc.to_string e)with
 |`Thrown e->"throw",Error e
 |`Promise promise->let state=match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->"fail:"^Printexc.to_string e|Lwt.Sleep->"sleep"in
  (if cancel then Lwt.cancel promise);
  state,observe(fun()->render(Lwt_main.run promise))
let run ?fault ?(kind=0) ?(mode=0) ?(reply=0) ?(ip="127.0.0.1") ?(port=443) ?(prefixes=["10.0.0.1/8";"::1/64"])
 ?(data="payload\000\255") ?(immediate=false) ?(reentrant=false) ?(callback_fail=false) ?connect_mode ?flow_mode ?udp_mode implementation=
 O.reset ?after:fault ~kind();let reads=ref 0 and close_promise=ref None and callbacks=ref[]and received=ref[]in
 let pending=ref[]in
 let selected name=Option.value (if String.starts_with ~prefix:"connect"name then connect_mode else if String.starts_with ~prefix:"send"name then udp_mode else flow_mode)~default:mode in
 let buffers=ref[] in let buffer_id buffer=match List.find_opt(fun(_,old)->old==buffer)!buffers with
  |Some(id,_)->id|None->let id=List.length !buffers in buffers:=(id,buffer)::!buffers;id in
 let perform name compute=
  O.emit(name^".start");let finish()=O.emit(name^".finish");compute()in
  let promise=match selected name with 0->Lwt.return(finish())|1->Lwt.pause()>|=finish|2->Lwt.fail(Failure(name^" failed"))
  |3->failwith(name^" threw")|5->let promise,_=Lwt.task()in promise
  |_->Lwt.pause() >>=fun()->O.emit(name^".finish");Lwt.fail(Failure(name^" rejected"))in
  pending:=(name,(fun()->match Lwt.state promise with Lwt.Return _->"return"|Lwt.Fail e->Printexc.to_string e|Lwt.Sleep->"sleep"))::!pending;promise in
 let packet=Cstruct.of_string "packet"and address=Ipaddr.of_string_exn "::1"in
 let invoke callback=callback address (-1)packet in
 let ops:O.operations={
  A.address=(fun text->O.emit("address:"^text);incr O.generation;Ipaddr.of_string_exn text);
  address_text=(fun address->O.emit("address-text:"^Ipaddr.to_string address);incr O.generation;Ipaddr.to_string address);
  to_buffer=(fun text->O.emit("buffer:"^text);incr O.generation;let buffer=Cstruct.of_string text in ignore(buffer_id buffer);buffer);
  to_text=(fun buffer->O.emit("text:"^string_of_int(buffer_id buffer));incr O.generation;Cstruct.to_string buffer);
  tcp=(fun()->O.emit"tcp";100+ !(O.generation));
  connect=(fun stack(address,port)->perform(Printf.sprintf"connect:%d:%s:%d"stack(Ipaddr.to_string address)port)(fun()->if reply=1 then Error"connect error"else Ok 77));
  read=(fun flow->perform("read:"^string_of_int flow)(fun()->let n= !reads in incr reads;
   match n mod 3 with 0->Ok(`Data packet)|1->Ok`Eof|_->Error"read error"));
  write=(fun flow buffer->perform(Printf.sprintf"write:%d:%d:%s"flow(buffer_id buffer)(Cstruct.to_string buffer))(fun()->if reply=2 then Error"write error"else Ok()));
  close=(fun flow->let promise=perform("close:"^string_of_int flow)(fun()->())in close_promise:=Some promise;promise);
  error=Fmt.to_to_string O.S.TCP.pp_error;write_error=Fmt.to_to_string O.S.TCP.pp_write_error;
  udp=(fun()->O.emit"udp";200+ !(O.generation));
  send=(fun stack source address port buffer->perform(Printf.sprintf"send:%d:%d:%s:%d:%d:%s"stack source(Ipaddr.to_string address)port(buffer_id buffer)(Cstruct.to_string buffer))
   (fun()->if reply=3 then Error"udp ignored"else Ok()));
  listen=(fun stack port callback->O.emit(Printf.sprintf"listen:%d:%d"stack port);callbacks:=callback::!callbacks;if immediate then ignore(Lwt_main.run(invoke callback)));
  ip=(fun()->O.emit"ip";300+ !(O.generation));
  prefixes=(fun stack->O.emit("prefixes:"^string_of_int stack);List.map Ipaddr.Prefix.of_string_exn prefixes);
  prefix_address=(fun prefix->O.emit("prefix-address:"^Ipaddr.Prefix.to_string prefix);incr O.generation;Ipaddr.Prefix.address prefix);
 }in
 O.effects:=Some ops;let net=make implementation ops in
 let flow=ref None in
 let connection=Lwt.with_value O.context(Some 42)(fun()->phase ~cancel:(selected "connect"=5)(fun()->net.Net.connect ip port)(function Ok value->flow:=Some value;Ok()|Error e->Error e))in
 let flow_results=match !flow with None->None|Some flow->
  Some(Lwt.with_value O.context(Some 99)(fun()->
   let reads=List.init 3(fun _->phase ~cancel:(selected "read"=5)flow.Net.read Fun.id)in
   let written=phase ~cancel:(selected "write"=5)(fun()->flow.write data)Fun.id in
   let close_alias=ref false in
   let closed=phase ~cancel:(selected "close"=5)(fun()->let promise=flow.close()in close_alias:=(match !close_promise with Some raw->promise==raw|None->false);promise)Fun.id in
   reads,written,closed,!close_alias))in
 let udp=Lwt.with_value O.context(Some 19)(fun()->phase ~cancel:(selected "send"=5)(fun()->net.udp_send ~src_port:(-7)ip port data)Fun.id)in
 let callback address source text=O.emit(Printf.sprintf"callback:%s:%d:%s"address source text);received:=(address,source,text)::!received;
  if reentrant then ignore(net.local_ip());if callback_fail then failwith"user callback"in
 let listened=Lwt.with_value O.context(Some 23)(fun()->observe(fun()->net.udp_listen port callback))in
 let replay=List.map(fun callback->Lwt.with_value O.context(Some 71)(fun()->phase(fun()->invoke callback)Fun.id))!callbacks in
 let local=Lwt.with_value O.context(Some 13)(fun()->observe net.local_ip)in
 connection,flow_results,udp,listened,replay,local,List.rev !(O.events),!(O.generation),!received,List.rev_map(fun(name,view)->name,view())!pending
let check ?fault ?kind ?mode ?reply ?ip ?port ?prefixes ?data ?immediate ?reentrant ?callback_fail ?connect_mode ?flow_mode ?udp_mode ()=
 let compare=run ?fault ?kind ?mode ?reply ?ip ?port ?prefixes ?data ?immediate ?reentrant ?callback_fail ?connect_mode ?flow_mode ?udp_mode in
 let old=compare Original in
 List.iter(fun implementation->
 let fresh=compare implementation in
 incr checked;if old<>fresh then begin
  Printf.eprintf"Boot network mismatch #%d fault=%s mode=%d\n" !checked(match fault with None->"none"|Some n->string_of_int n)(Option.value mode~default:0);
  let _,_,_,_,_,_,oe,_,_,_=old and _,_,_,_,_,_,ne,_,_,_=fresh in
  let rec first i left right=match left,right with a::aa,b::bb when a=b->first(i+1)aa bb|a::_,b::_->Printf.eprintf"event %d old=%s new=%s\n"i a b|_->Printf.eprintf"event lengths old=%d new=%d\n"(List.length oe)(List.length ne)in first 0 oe ne;
  failwith"network differs"end)[Frozen_adapter;Source]
(* A retained flow, registered listener or pending connect mapper must
   release Net.t's unrelated stack accessors. The oracle body is frozen. *)
let gc_listener:(Ipaddr.t->int->Cstruct.t->unit Lwt.t)option ref=ref None
let gc_operations marker promise : O.operations={
 A.address=Ipaddr.of_string_exn;address_text=Ipaddr.to_string;
 to_buffer=Cstruct.of_string;to_text=Cstruct.to_string;
 tcp=(fun()->Bytes.length marker);connect=(fun _ _->promise);
 read=(fun _->Lwt.return(Ok(`Data(Cstruct.of_string "data"))));
 write=(fun _ _->Lwt.return(Ok()));close=(fun _->Lwt.return_unit);
 error=Fun.id;write_error=Fun.id;
 udp=(fun()->Bytes.length marker);send=(fun _ _ _ _ _->Lwt.return(Ok()));
 listen=(fun _ _ callback->gc_listener:=Some callback);
 ip=(fun()->Bytes.length marker);prefixes=(fun _->[]);prefix_address=Ipaddr.Prefix.address;
}
let gc_baseline=gc_operations(Bytes.create 0)(Lwt.return(Ok 7))
let[@inline never] retained_flow implementation=
 let marker=Bytes.make(1024*1024)'x'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let ops=gc_operations marker(Lwt.return(Ok 7))in O.effects:=Some ops;
 let net=match implementation with Original->O.make marker|other->make other ops in
 let flow=match Lwt_main.run(net.Net.connect "127.0.0.1"1)with Ok flow->flow|Error _->assert false in
 O.effects:=Some gc_baseline;weak,flow
let[@inline never] retained_listener implementation=
 let marker=Bytes.make(1024*1024)'x'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let ops=gc_operations marker(Lwt.return(Ok 7))in O.effects:=Some ops;
 let net=match implementation with Original->O.make marker|other->make other ops in
 net.Net.udp_listen 1(fun _ _ _->());let callback=Option.get !gc_listener in gc_listener:=None;
 O.effects:=Some gc_baseline;weak,callback
let[@inline never] retained_connect implementation=
 let marker=Bytes.make(1024*1024)'x'in let weak=Weak.create 1 in Weak.set weak 0(Some marker);
 let promise,wake=Lwt.task()in let ops=gc_operations marker promise in O.effects:=Some ops;
 let net=match implementation with Original->O.make marker|other->make other ops in
 let mapped=net.Net.connect "127.0.0.1"1 in O.effects:=Some gc_baseline;weak,mapped,wake
let gc_regression ()=
 List.iter(fun implementation->
  let weak,flow=retained_flow implementation in
  Gc.full_major();Gc.full_major();
  if Weak.check weak 0 then failwith "retained flow keeps unrelated stack";
  ignore(Lwt_main.run(flow.Net.read()));
  let weak,callback=retained_listener implementation in
  Gc.full_major();Gc.full_major();
  if Weak.check weak 0 then failwith "retained listener keeps unrelated stack";
  let address=Ipaddr.of_string_exn "127.0.0.1"and buffer=Cstruct.of_string "data"in
  ignore(Lwt_main.run(callback address 1 buffer));
  let weak,pending,wake=retained_connect implementation in
  Gc.full_major();Gc.full_major();
  if Weak.check weak 0 then failwith "pending connect mapper keeps unrelated stack";
  if not(Lwt.is_sleeping pending)then failwith "pending connect resolved early";
  Lwt.wakeup wake(Ok 7);
  let flow=match Lwt_main.run pending with Ok flow->flow|Error _->assert false in
  ignore(Lwt_main.run(flow.Net.read()))
 )[Original;Frozen_adapter;Source];
 Printf.printf "PASS: frozen-reference Weak/GC regressions release stacks with retained flow, listener and pending connect mapper\n"

let phase_identity () =
 List.iter(fun implementation ->
  let reason=Failure "original exception object" in
  let ops={gc_baseline with A.connect=(fun _ _->raise reason)} in
  let net=make implementation ops in
  if not(try ignore(net.Net.connect "127.0.0.1" 1);false with e->e==reason) then
   failwith "connect provider synchronous exception identity";
  let raw,wake=Lwt.task() in
  let ops={gc_baseline with A.connect=(fun _ _->raw)} in
  let mapped=(make implementation ops).Net.connect "127.0.0.1" 1 in
  Lwt.wakeup_exn wake reason;
  (match Lwt.state mapped with
   |Lwt.Fail actual when actual==reason->()
   |_->failwith "pending connect rejected with a different exception");
  let calls=ref 0 in
  let ops={gc_baseline with A.send=(fun _ _ _ _ _->incr calls;Lwt.return(Ok()))} in
  let net=make implementation ops in
  let send=net.Net.udp_send ~src_port:(-11) in
  let to_addr=send "127.0.0.1" in
  let to_port=to_addr max_int in
  if !calls<>0 then failwith "partially applied UDP sender ran its provider";
  Lwt_main.run(to_port "data");
  if !calls<>1 then failwith "completed UDP sender did not run its provider once"
 )[Frozen_adapter;Source];
 Printf.printf "PASS: frozen adapter and Source agree on exact exception identity and UDP partial application\n"
let collect weak =
 Gc.full_major();
 Gc.full_major();
 Weak.check weak 0

let scoped_lifetimes () =
 let scopes implementation =
  let discarded_prefix=Weak.create 1 and input_buffer=Weak.create 1 in
  let live_prefix=ref None and live_buffer=ref None in
  let create_prefixes _ =
   let trailing=Ipaddr.Prefix.of_string_exn "192.0.2.7/32" in
   Weak.set discarded_prefix 0 (Some trailing);
   [Ipaddr.Prefix.of_string_exn "127.0.0.1/32";trailing]
  in
  let prefix_address prefix =
   live_prefix:=Some(collect discarded_prefix);
   Ipaddr.Prefix.address prefix
  in
  let address_text address =
   live_buffer:=Some(collect input_buffer);
   Ipaddr.to_string address
  in
  let net=make implementation {gc_baseline with A.prefixes=create_prefixes;prefix_address;address_text} in
  ignore(net.Net.local_ip());
  net.Net.udp_listen 1 (fun _ _ _ -> ());
  let callback=Option.get !gc_listener in
  gc_listener:=None;
  let[@inline never] send callback =
   let buffer=Cstruct.of_string "input packet" in
   Weak.set input_buffer 0 (Some buffer);
   callback (Ipaddr.of_string_exn "127.0.0.1") 11 buffer
  in
  Lwt_main.run(send callback);
  !live_prefix,!live_buffer
 in
 let expected=scopes Frozen_adapter and actual=scopes Source in
 if expected<>actual then begin
  let show=function Some value->string_of_bool value|None->"unobserved" in
  let prefix,buffer=expected and actual_prefix,actual_buffer=actual in
  Printf.eprintf "primitive owner lifetime differs: frozen prefix=%s buffer=%s, Source prefix=%s buffer=%s\n"
   (show prefix)(show buffer)(show actual_prefix)(show actual_buffer);
  failwith "native primitive owner lifetime"
 end;
 Printf.printf "PASS: discarded prefix-tail and consumed receive-buffer lifetimes agree at the next primitive\n"

let check_net_state () =
  let module Original = Ocaml_net_reference in
  assert (Option.is_none !Original.stack && Option.is_none !Net.stack);
  List.iter (fun address ->
    List.iter (fun port ->
      assert ((!Original.allowed) address port = (!Net.allowed) address port))
      [min_int; -1; 0; 443; max_int])
    [""; "127.0.0.1"; "::1"; "bad address"];
  let initial_policy = !Net.allowed in
  let policy address port = address = "test" && port = 443 in
  Net.allowed := policy;
  assert (!Net.allowed == policy);
  assert ((!Net.allowed) "test" 443 && not ((!Net.allowed) "test" (-1)));
  Net.allowed := initial_policy;
  Printf.printf "PASS: Net defaults and shared destination-policy cell match original behavior.\n%!"

let ()=
 check_net_state ();
 List.iter(fun mode->List.iter(fun reply->List.iter(fun ip->List.iter(fun prefixes->
  check ~mode ~reply ~ip ~prefixes();check ~mode ~reply ~ip ~prefixes ~immediate:true ~reentrant:true()
 )[[];["1.2.3.4/32"];["10.0.0.0/8";"::/0"]])["127.0.0.1";"::1";"bad"]) [0;1;2;3])[0;1;2;3;4];
 List.iter(fun mode->List.iter(fun reply->let _,_,_,_,_,_,events,_,_,_=run ~mode ~reply ~immediate:true ~reentrant:true Original in
  for kind=0 to 2 do for fault=0 to List.length events do check ~fault ~kind ~mode ~reply ~immediate:true ~reentrant:true()done done
 )[0;1;2;3])[0;1];
 List.iter(fun flow_mode->check ~connect_mode:0 ~flow_mode ~udp_mode:flow_mode ~callback_fail:true ~immediate:true ~reentrant:true())[0;1;2;3;4;5];
 check ~connect_mode:5 ~flow_mode:0 ~udp_mode:0();
 List.iter(fun port->List.iter(fun ip->check ~port ~ip ~mode:1~reply:3~reentrant:true())
  ["";"bad";"0.0.0.0";"255.255.255.255";"::1";"::ffff:127.0.0.1"])[min_int;-1;0;1;65535;65536;max_int];
 let random=Random.State.make[|1729;0x4e4554|]in
 for _=1 to 5000 do
  let data=String.init(Random.State.int random 100)(fun _->Char.chr(Random.State.int random 256))in
  check ~data ~port:(Random.State.bits random)~mode:(Random.State.int random 6)~reply:(Random.State.int random 4)
   ~immediate:(Random.State.bool random)~reentrant:(Random.State.bool random)~callback_fail:(Random.State.bool random)()
 done;
 check ~data:(String.make(1024*1024)'x')~mode:1~prefixes:(List.init 20000(fun _->"10.0.0.0/8"))();
 gc_regression();
 phase_identity();
 scoped_lifetimes();
 Printf.printf"PASS: %d boot stack/flow/UDP/local-IP primitive, callback, state, fault/cancellation and promise-phase cases matched\n" !checked
