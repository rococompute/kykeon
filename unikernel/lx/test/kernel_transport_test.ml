module T = Kernel_transport
module Native = Kernel_transport_adapter
module R = Ocaml_kernel_transport_reference
open R
open Lwt.Infix
let rec effects k network =
  { Native.allowed=(fun ip port -> !Net.allowed ip port);
    random_byte=(fun ()->Char.code (Mirage_crypto_rng.generate 1).[0]);
    port=(fun ()->k.lport);
    set=(fun field value->match field with
      | T.Transport_port->k.lport<-value | T.Transport_error->k.serr<-value
      | T.Transport_eof->k.eof<-value<>0 | T.Transport_generation->k.sgen<-value);
    listen=(fun port->match network with None->assert false|Some net->
      net.Net.udp_listen port (fun ip port data->Native.perform (effects k network) (T.received k.sgen ip port data)));
    send=(fun source_port ip port data->match network with None->assert false|Some net->
      Lwt.async(fun ()->net.Net.udp_send ~src_port:source_port ip port data));
    queue_write=(fun data complete->match k.flow with None->assert false|Some flow->
      k.wq<-Lwt.bind k.wq (fun ()->flow.write data >|=fun result->complete(Result.is_ok result)));
    enqueue=(fun ip port data->Queue.add(ip,port,data) k.udpq);notify }
let send k data dest =
  let network= !Net.stack in
  Lwt.return(Native.perform (effects k network)
    (T.send_plan k.stype k.serr k.connecting (k.flow<>None) k.eof (network<>None) k.peer dest data (String.length data)))
let snapshot k = k.lport,k.serr,k.eof,k.sgen,List.of_seq(Queue.to_seq k.udpq)
let attempt f = try Ok(f()) with Fault->Error "fault"|exn->Error(Printexc.to_string exn)
let capture ?failure:failure_at ~kind ~error ~connecting ~flow ~eof ~network ~peer ~destination
    ~allowed ~local_port ~low ~high ~success ~delayed sender =
  events:=[];failure:=failure_at;index:=0;randoms:=[low;high];
  Lwt.async_exception_hook:=(fun exn->events:=("async_error",Printexc.to_string exn)::!events);
  let listener=ref None in
  Net.allowed:=(fun ip port->emit ("allowed:"^ip) (string_of_int port);allowed);
  Net.stack:=(if network then Some {
    Net.udp_listen=(fun port callback->emit "listen" (string_of_int port);listener:=Some callback);
    udp_send=(fun ~src_port ip port data->emit ("udp:"^ip^":"^ints[src_port;port]) data;Lwt.return_unit)
  } else None);
  let gate,wake=Lwt.wait() in
  let write data = emit "write" data;Lwt.pause() >|=fun ()->emit "completion" (string_of_bool success);
    if success then Ok() else Error "broken" in
  let k={stype=kind;serr=error;connecting;flow=(if flow then Some{write} else None);eof;peer;lport=local_port;
    sgen=max_int;udpq=Queue.create();wq=(if delayed then gate else Lwt.return_unit)} in
  let initial=attempt(fun ()->Lwt_main.run(sender k "first" destination),Lwt_main.run(sender k "second" destination)) in
  let before=snapshot k,List.rev !events in
  if delayed then Lwt.wakeup wake ();
  let drained=attempt(fun ()->Lwt_main.run k.wq) in
  let received=attempt(fun ()->Option.iter (fun callback->callback "10.0.0.1" 555 "reply";callback "10.0.0.2" 556 "next") !listener) in
  initial,before,drained,received,snapshot k,List.rev !events,!randoms
let checked=ref 0
let check ?failure kind error connecting flow eof network peer destination allowed local_port low high success delayed =
  let capture sender=capture ?failure ~kind ~error ~connecting ~flow ~eof ~network ~peer ~destination
    ~allowed ~local_port ~low ~high ~success ~delayed sender in
  let expected=capture(fun k data dest->R.sock_send () k () data dest) in
  let actual=capture send in
  incr checked;
  if expected<>actual then begin
    Printf.eprintf "Transport mismatch #%d kind=%d error=%d flow=%b eof=%b network=%b port=%d low=%d high=%d delayed=%b\n"
      !checked kind error flow eof network local_port low high delayed;
    let dump (_,_,_,_,(port,error,eof,generation,_),events,_) =
      Printf.eprintf "state=%d,%d,%b,%d\n" port error eof generation;
      List.iter(fun(a,b)->Printf.eprintf "  %s %S\n" a b)events in
    dump expected;dump actual;failwith "transport policy differs"
  end
let () =
  List.iter(fun kind->List.iter(fun error->List.iter(fun connecting->List.iter(fun flow->
    List.iter(fun eof->List.iter(fun network->List.iter(fun peer->List.iter(fun destination->
      List.iter(fun allowed->List.iter(fun local_port->List.iter(fun success->List.iter(fun delayed->
        check kind error connecting flow eof network peer destination allowed local_port 173 27 success delayed
      )[false;true])[false;true]) [0;1;max_int])[false;true]) [None;Some("dest",65432)])
      [None;Some("peer",1234)])[false;true])[false;true])[false;true])[false;true])
      [min_int;-1;0;111;max_int]) [1;2;3];
  for low=0 to 255 do for high=0 to 255 do
    check 2 0 false false false true None (Some("ip",99)) true 0 low high true false
  done done;
  List.iter(fun failure->List.iter(fun kind->List.iter(fun flow->List.iter(fun delayed->
    check ~failure kind 111 false flow false true (Some("peer",123)) (Some("dest",456)) true 0 221 13 false delayed
  )[false;true])[false;true]) [1;2]) (List.init 20 Fun.id);
  Printf.printf "PASS: %d transport initial/final-state and ordered-effect comparisons match original OCaml, including every random-byte pair, delayed write queues, receive callbacks and partial faults.\n" !checked
