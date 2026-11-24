module P = Kernel_ready
module Old = Frozen_kernel_ready_native
open Kernel_objects.Layout

let[@inline never] classify_with_weak_owners classify =
 let kind = Event {cnt=17;sema=false;egen=21} in
 let obj = { k=kind;fl=2;pos=0;refs=1;opath="/" } in
 let object_scope = Weak.create 1 and kind_scope = Weak.create 1 in
 Weak.set object_scope 0 (Some obj);
 Weak.set kind_scope 0 (Some kind);
 let chosen = classify obj in
 chosen, object_scope, kind_scope

let () =
 let old = Old.readiness_effects in
 let fresh = Kernel_ready_native.assemble old.kind_of old.clock in
 let checked = Kernel_ready_native.assemble Kernel_event_providers.readiness_classifier old.clock in
 assert (fresh.kind_of == old.kind_of && fresh.clock == old.clock && fresh.readable == old.readable);
 let pipe = { pbuf = Buffer.create 4; readers = 2; writers = 3; pgen = 4 } in
 let socket = {
   domain=2; stype=2; flow=None; connecting=false; rx=Buffer.create 4;
   eof=false; serr=0; lport=0; peer=None; udpq=Queue.create ();
   wq=Lwt.return_unit; sgen=1
 } in
 let make kind = { k=kind; fl=2; pos=0; refs=1; opath="/" } in
 let object_ = make (Sock socket) in
 let entry = { ev=1; data=2; eobj=object_; last=4; lastgen=5 } in
 let table = Hashtbl.create 8 in
 Hashtbl.add table 14 entry;
 let tty = Tty.create () in
 let test fields =
   let observed = ref [] in
   let fold = fields.P.fold table (fun item before ->
     observed := item :: !observed;
     item == entry && not before) false in
   assert (fold && (match !observed with [actual] -> actual == entry | _ -> false));
   assert (fields.entry_object entry == object_);
   let ready = P.poll_obj fields object_ in
   let pipe_state = P.poll_obj fields (make (PipeR pipe)) in
   let socket_state = fields.socket_type socket, fields.socket_queue socket, fields.socket_flow socket,
     fields.socket_error socket, fields.socket_eof socket, fields.socket_size socket,
     fields.socket_generation socket in
   let entry_state = fields.entry_mask entry, fields.entry_last entry, fields.entry_lastgen entry in
   ready, pipe_state, socket_state, entry_state,
   fields.terminal_generation tty, fields.clock () in
 assert (test old = test fresh && test old = test checked);
 pipe.readers <- 0;
 pipe.writers <- 0;
 pipe.pgen <- 27;
 Buffer.add_string pipe.pbuf "ready";
 Buffer.add_string socket.rx "socket";
 Queue.add ("host", 7, "data") socket.udpq;
 socket.serr <- 14;
 socket.eof <- true;
 socket.sgen <- 8;
 entry.ev <- 6;
 entry.last <- 7;
 entry.lastgen <- 8;
 tty.in_gen <- 9;
 Old.clock_value := 10;
 let flow : Net.flow = {
    read = (fun () -> failwith "read not requested");
    write = (fun _ -> failwith "write not requested");
    close = (fun () -> Lwt.return_unit)
 } in
 socket.flow <- Some flow;
 assert (test old = test fresh && test old = test checked);
 assert (fresh.socket_flow socket && fresh.socket_queue socket && fresh.socket_size socket = 6);
 assert (fresh.pipe_generation pipe = 27 && fresh.terminal_generation tty = 9);
 let chosen = [old.kind_of;checked.kind_of] in
 List.iter (fun classify ->
   let event = Event {cnt=18;sema=false;egen=24} in
   let timer = Timer {next=32;interval=0;ticks=12} in
   let ev = make event and tm = make timer in
   match classify ev, classify tm with
   | P.Event (count,epoch), P.Timer (ticks,next) ->
       ev.k <- Null;
       tm.k <- Null;
       (match event,timer with
       | Event e, Timer t -> e.cnt <- 44; e.egen <- 100; t.ticks <- 27; t.next <- 80
       | _ -> assert false);
       assert ((count (),epoch (),ticks (),next ()) = (44,100,27,80))
   | _ -> assert false) chosen;
 List.iter (fun classify ->
   match classify (make (PipeW pipe)), classify (make (Epoll table)),
         classify (make (Tty tty)), classify object_ with
   | P.Writer p, P.Epoll h, P.Terminal t, P.Socket s ->
       assert (p==pipe && h==table && t==tty && s==socket)
   | _ -> assert false) chosen;
 List.iter (fun classify ->
   let chosen, object_scope, kind_scope = classify_with_weak_owners classify in
   Gc.full_major ();
   match chosen with
   | P.Event (count,epoch) ->
       assert (not (Weak.check object_scope 0) && Weak.check kind_scope 0);
       assert (count () = 17 && epoch () = 21)
   | _ -> assert false) chosen;
 let ordinary = make Null in
 let allocation classify =
   let bytes = Gc.allocated_bytes () in
   for _ = 1 to 40000 do ignore (Sys.opaque_identity (classify ordinary)) done;
   Gc.allocated_bytes () -. bytes in
 let frozen_bytes = allocation old.kind_of and checked_bytes = allocation checked.kind_of in
 Printf.printf "Unconditional readiness classification allocated %.0f/%.0f bytes over 40000 calls, original/checked.\n"
   frozen_bytes checked_bytes;
 print_endline "PASS: real kernel readiness providers retain native handles, callback aliases and live mutations."
