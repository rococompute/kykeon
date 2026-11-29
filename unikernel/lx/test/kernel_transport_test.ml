module Host_net = Net
module Host_queue = Queue
module T = Kernel_transport
module Native = Kernel_transport_adapter
module R = Ocaml_kernel_transport_reference
open R
open Lwt.Infix
let source_ops (ops:Native.effects) : T.effects = {
 T.allowed=ops.allowed;random_byte=ops.random_byte;port=ops.port;set=ops.set;
 listen=ops.listen;send=ops.send;queue_write=ops.queue_write;enqueue=ops.enqueue;notify=ops.notify;
}
let perform source effects current =
 if source then T.perform (source_ops effects) current else Native.perform effects current
let rec effects source k network =
  { Native.allowed=(fun ip port -> !Net.allowed ip port);
    random_byte=(fun ()->Char.code (Mirage_crypto_rng.generate 1).[0]);
    port=(fun ()->k.lport);
    set=(fun field value->match field with
      | T.Transport_port->k.lport<-value | T.Transport_error->k.serr<-value
      | T.Transport_eof->k.eof<-value<>0 | T.Transport_generation->k.sgen<-value);
    listen=(fun port->match network with None->assert false|Some net->
      net.Net.udp_listen port (fun ip port data->perform source (effects source k network) (T.received k.sgen ip port data)));
    send=(fun source_port ip port data->match network with None->assert false|Some net->
      Lwt.async(fun ()->net.Net.udp_send ~src_port:source_port ip port data));
    queue_write=(fun data complete->match k.flow with None->assert false|Some flow->
      k.wq<-Lwt.bind k.wq (fun ()->flow.write data >|=fun result->complete(Result.is_ok result)));
    enqueue=(fun ip port data->Queue.add(ip,port,data) k.udpq);notify }
let send source k data dest =
  let network= !Net.stack in
  Lwt.return(perform source (effects source k network)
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
(* Receive EOF intentionally no longer rejects the reverse write direction.
   Exercise the frozen sender's write branch for that case, retaining the
   original read-EOF state and its independent queue/completion implementation. *)
let reference_send k data destination =
  if k.stype<>2 && k.flow<>None && k.eof then begin
    k.eof<-false;
    Fun.protect ~finally:(fun ()->k.eof<-true)
      (fun ()->R.sock_send () k () data destination)
  end else R.sock_send () k () data destination
let check ?failure kind error connecting flow eof network peer destination allowed local_port low high success delayed =
  let capture sender=capture ?failure ~kind ~error ~connecting ~flow ~eof ~network ~peer ~destination
    ~allowed ~local_port ~low ~high ~success ~delayed sender in
  let expected=capture reference_send in
  let frozen=capture (send false) and actual=capture (send true) in
  incr checked;
  if expected<>actual || frozen<>actual then begin
    Printf.eprintf "Transport mismatch #%d kind=%d error=%d flow=%b eof=%b network=%b port=%d low=%d high=%d delayed=%b\n"
      !checked kind error flow eof network local_port low high delayed;
    let dump (_,_,_,_,(port,error,eof,generation,_),events,_) =
      Printf.eprintf "state=%d,%d,%b,%d\n" port error eof generation;
      List.iter(fun(a,b)->Printf.eprintf "  %s %S\n" a b)events in
    dump expected;dump frozen;dump actual;failwith "transport policy differs"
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
  Printf.printf "PASS: %d transport state/effect comparisons, with the receive-EOF correction, including every random-byte pair, delayed write queues, receive callbacks and partial faults.\n" !checked

let context = Lwt.new_key ()
exception Queue_fault of string
let empty_effects : Native.effects =
 let unexpected _=assert false in
 { allowed=(fun _ _->assert false);random_byte=unexpected;port=unexpected;
   set=(fun _ _->assert false);listen=unexpected;send=(fun _ _ _ _->assert false);
   queue_write=(fun _ _->assert false);enqueue=(fun _ _ _->assert false);notify=unexpected }

let[@inline never] borrowed_queue source =
 let data_slot=Weak.create 1 and work_slot=Weak.create 1 in
 let saved=Stdlib.Queue.create () and trace=ref [] in
 let checkpoint stage =
  Gc.full_major ();Gc.full_major ();
  trace:=(stage,Weak.check data_slot 0,Weak.check work_slot 0,Lwt.get context):: !trace in
 let result=ref 37 in
 let[@inline never] work () =
  let payload=Bytes.to_string (Bytes.of_string "queue payload") in
  let complete success =
   if success then failwith "expected failed write callback";
   checkpoint "complete";
   T.Transport_queue_write ("nested packet",(fun _->checkpoint "nested completion";T.Transport_done ()),
     T.Transport_notify (T.Transport_done ())) in
  let current=T.Transport_queue_write(payload,complete,T.Transport_done result) in
  Weak.set data_slot 0 (Some payload); Weak.set work_slot 0 (Some current);current in
 let provider payload callback =
  if Stdlib.Queue.is_empty saved && !trace=[] then begin
   match Weak.get data_slot 0 with
   |Some original when payload==original->()
   |_->failwith "transport copied queue data"
  end;
  checkpoint "provider"; Stdlib.Queue.add callback saved in
 let effects={empty_effects with Native.queue_write=provider;notify=(fun()->checkpoint "notify")} in
 let returned=Lwt.with_value context (Some 23) (fun()->perform source effects (work ())) in
 if returned!=result then failwith "transport copied its terminal result";
 checkpoint "queued";
 Lwt.with_value context (Some 37) (fun()->(Stdlib.Queue.take saved) false);
 Lwt.with_value context (Some 41) (fun()->(Stdlib.Queue.take saved) true);
 checkpoint "after";
 List.rev !trace
let () =
 let frozen=borrowed_queue false and fresh=borrowed_queue true in
 incr checked;
 if frozen<>fresh then begin
  let print label items=List.iter(fun (stage,data,work,scope)->
   Printf.eprintf "%s %s data=%b work=%b scope=%s\n" label stage data work
    (Option.fold ~none:"none" ~some:string_of_int scope))items in
  print "Frozen" frozen;print "Source" fresh;failwith "transport queued callback changed Weak scopes"
 end;
 let reason=Queue_fault (Sys.opaque_identity "queue invocation") in
 let effects={empty_effects with Native.queue_write=(fun _ _->raise reason)} in
 List.iter(fun source->
  match perform source effects
     (T.Transport_queue_write ("packet",(fun _->assert false),T.Transport_done 31)) with
  | exception error when error==reason -> incr checked
  | _ -> failwith "transport changed the exact synchronous queue fault") [false;true];
 Printf.printf "PASS: transport queue invocation and escaping nested completions preserve exact fault, alias and Weak/context scopes\n%!"

let () =
 let payload=String.make (16*1024*1024) 'w' in
 let branches=100001 in
 let work=List.fold_left (fun next _->T.Transport_notify next) (T.Transport_done ())
  (List.init branches Fun.id) in
 let measure source =
  let count=ref 0 in
  let effects={empty_effects with
   Native.send=(fun _ _ _ data->if data!=payload then failwith "transport copied raw packet");
   notify=(fun()->incr count)} in
  let action=T.Transport_send (23,"raw-peer",25,payload,work) in
  Gc.full_major ();let before=Gc.allocated_bytes () in
  perform source effects action;
  let amount=Gc.allocated_bytes () -. before in
  if !count<>branches then failwith "transport truncated long synchronous notifications";
  amount in
 let frozen=measure false and fresh=measure true in
 if fresh -. frozen>4096. then failwith "transport allocated per effect or copied the packet";
 incr checked;
 Printf.printf "PASS: %d total transport cases; 16 MiB packet, %d notifications, frozen %.0f B Source %.0f B\n%!"
  !checked branches frozen fresh

let () =
 let module Net = Host_net in
 let module Queue = Host_queue in
 let open Kernel_objects.Layout in
 let open Kernel_transport in
 let socket = {
   domain=2;stype=2;flow=None;connecting=false;rx=Buffer.create 4;eof=false;serr=0;
   lport=0;peer=None;udpq=Queue.create ();wq=Lwt.return_unit;sgen=7
 } in
 let listener = ref None in
 let output = ref [] in
 let notifications = ref 0 in
 let network : Net.t = {
   connect=(fun _ _ -> assert false);
   udp_send=(fun ~src_port ip port data ->
     output := (src_port,ip,port,data)::!output; Lwt.return_unit);
   udp_listen=(fun port receive -> listener := Some (port,receive));
   local_ip=(fun () -> "local")
 } in
 let random = Queue.create () in
 Queue.add "\007" random;
 Queue.add "\003" random;
 let make net =
   Kernel_transport_provider.make
     (fun count -> assert (count = 1); Queue.take random)
     (fun _ _ _ -> assert false) (fun () -> incr notifications)
     (fun () -> raise Not_found) socket net in
 let prior = !Net.allowed in
 Fun.protect ~finally:(fun () -> Net.allowed := prior) (fun () ->
   Net.allowed := (fun _ _ -> false);
   let provider = make (Some network) in
   let send = send_plan 2 0 false false false true None (Some ("server",9)) "body" 4 in
   assert (perform provider send = -1 && socket.lport = 0);
   Net.allowed := (fun ip port -> ip = "server" && port = 9);
   assert (perform provider send = 4 && socket.lport = (32768 + 3 * 64 + 7));
   let port,receive = Option.get !listener in
   assert (port = socket.lport && !output = [(port,"server",9,"body")]);
   socket.sgen <- 20;
   let text = Bytes.to_string (Bytes.of_string "borrowed") in
   receive "peer" 11 text;
   let _,_,packet = Queue.take socket.udpq in
   assert (packet == text && socket.sgen = 21 && !notifications = 1);
   provider.set Transport_eof (-1);
   provider.set Transport_error 19;
   assert (socket.eof && socket.serr = 19);
   let missing = make None in
   (try missing.listen 0; assert false with Not_found -> ());
   (try missing.send 0 "" 0 ""; assert false with Not_found -> ()));
 print_endline "PASS: checked transport provider uses the live allowlist, socket, UDP listener and original payload."
