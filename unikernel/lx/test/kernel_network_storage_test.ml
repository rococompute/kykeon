module Storage = Kernel_objects.Layout
module Policy = Kernel_network
module Source = Kernel_network_storage

let frozen_socket capacity (initial : Net.flow Policy.socket_view) : Storage.sock =
  { domain = initial.socket_domain; stype = initial.socket_type;
    flow = initial.socket_flow; connecting = initial.socket_connecting;
    rx = Buffer.create capacity; eof = initial.socket_eof;
    serr = initial.socket_error; lport = initial.socket_port;
    peer = initial.socket_peer; udpq = Queue.create (); wq = Lwt.return_unit;
    sgen = initial.socket_generation }

let frozen_pipe capacity readers writers generation : Storage.pipe =
  { pbuf = Buffer.create capacity; readers; writers; pgen = generation }

let allocation make =
  let before = Gc.allocated_bytes () in
  for i = 0 to 49_999 do
    ignore (Sys.opaque_identity (make (16 + (i land 31))))
  done;
  Gc.allocated_bytes () -. before

let () =
  let flow : Net.flow =
    { read = (fun () -> Lwt.return `Eof);
      write = (fun _ -> Lwt.return (Ok ())); close = (fun () -> Lwt.return_unit) } in
  let initial : Net.flow Policy.socket_view =
    { socket_domain = -3; socket_type = 2; socket_flow = Some flow;
      socket_connecting = true; socket_eof = false; socket_error = -11;
      socket_port = 9; socket_peer = Some (Bytes.to_string (Bytes.of_string "live"), 177);
      socket_generation = min_int } in
  let first = Source.socket 16 initial and second = Source.socket 16 initial in
  assert (first.domain = -3 && first.stype = 2 && first.flow == initial.socket_flow);
  assert (first.connecting && not first.eof && first.serr = -11 && first.lport = 9);
  assert (first.sgen = min_int && first.peer == initial.socket_peer && first.wq == Lwt.return_unit);
  assert (first.rx != second.rx && first.udpq != second.udpq);
  Buffer.add_string first.rx "response";
  Queue.add ("peer", 117, "payload") first.udpq;
  first.wq <- Lwt.fail Exit;
  assert (Buffer.length second.rx = 0 && Queue.is_empty second.udpq && second.wq == Lwt.return_unit);
  let pipe = Source.make_pipe_storage 16 2 3 min_int in
  let idle = Source.idle_pipe 16 in
  assert (pipe.readers = 2 && pipe.writers = 3 && pipe.pgen = min_int && pipe.pbuf != idle.pbuf);
  assert (idle.readers = 0 && idle.writers = 0 && idle.pgen = 0);
  let frozen_sock = allocation (fun capacity -> frozen_socket capacity initial) in
  let generated_sock = allocation (fun capacity -> Source.socket capacity initial) in
  let frozen_pipe_bytes = allocation (fun capacity -> frozen_pipe capacity 2 3 min_int) in
  let generated_pipe = allocation (fun capacity -> Source.make_pipe_storage capacity 2 3 min_int) in
  assert (frozen_sock = generated_sock && frozen_pipe_bytes = generated_pipe);
  Printf.printf "PASS: raw sockets and pipes preserve borrowed aliases, live mutation and allocation (%g/%g B).\n"
    generated_sock generated_pipe

let () =
  let invalid () = raise Exit in
  let view, (state, (get, (set, (set_peer, (set_flow, (append, (empty, (peek, peek_opt)))))))) =
    Kernel_network_provider.socket_operations invalid in
  let initial = Policy.initial_socket 2 1 in
  let socket = Source.socket 16 initial in
  let raw kind : Storage.obj = { k = kind; fl = 17; pos = 0; refs = 1; opath = "" } in
  let pipe = Source.idle_pipe 16 in
  let owner = raw (Storage.Sock socket) in
  let snap = view owner in
  assert (snap.Policy.object_flags = 17);
  (match snap.object_type with Policy.Object_socket found -> assert (found == socket) | _ -> assert false);
  owner.k <- Storage.Sockpair { rx = pipe; tx = pipe; creator_pid = 13 };
  assert ((view owner).object_type = Policy.Object_pair);
  List.iter (fun kind -> assert ((view (raw kind)).object_type = Policy.Object_other))
    [Storage.Null; Storage.Zero; Storage.Rand; Storage.PipeR pipe; Storage.PipeW pipe];
  assert (state socket = initial);
  assert (get socket Policy.Socket_domain = 2 && get socket Policy.Socket_type = 1);
  (try set socket Policy.Socket_type 11; assert false with Exit -> ());
  (try set socket Policy.Socket_domain 11; assert false with Exit -> ());
  let mismatches = ref 0 in
  let values = [0; 1; -1; min_int; max_int] in
  for index = 0 to 49_999 do
    let value = List.nth values (index mod List.length values) in
    set socket Policy.Socket_connecting value;
    set socket Policy.Socket_eof value;
    set socket Policy.Socket_error value;
    set socket Policy.Socket_port value;
    set socket Policy.Socket_generation value;
    if socket.connecting <> (value <> 0) || socket.eof <> (value <> 0) ||
       get socket Policy.Socket_connecting <> Bool.to_int socket.connecting ||
       get socket Policy.Socket_eof <> Bool.to_int socket.eof ||
       get socket Policy.Socket_error <> value || get socket Policy.Socket_port <> value ||
       get socket Policy.Socket_generation <> value then incr mismatches
  done;
  assert (!mismatches = 0);
  let ip = Bytes.to_string (Bytes.of_string "live.ip")
  and data = Bytes.to_string (Bytes.of_string "payload") in
  let peer = ip, -1 in
  let flow : Net.flow =
    { read = (fun () -> Lwt.return `Eof);
      write = (fun _ -> Lwt.return (Ok ())); close = (fun () -> Lwt.return_unit) } in
  set_peer socket peer;
  set_flow socket flow;
  append socket data;
  let current = state socket in
  assert (Option.get current.socket_peer == peer && Option.get current.socket_flow == flow);
  assert (current.socket_connecting && current.socket_eof && current.socket_generation = max_int);
  assert (Buffer.contents socket.rx = data && empty socket && peek_opt socket = None);
  (try ignore (peek socket); assert false with Queue.Empty -> ());
  Queue.add (ip, -1, data) socket.udpq;
  let observe ((got_ip, got_port), got_data) =
    assert (got_ip == ip && got_port = -1 && got_data == data) in
  assert (not (empty socket) && Queue.length socket.udpq = 1);
  observe (peek socket);
  observe (Option.get (peek_opt socket));
  assert (Queue.length socket.udpq = 1);
  let text = Bytes.to_string (Bytes.init 256 Char.chr) in
  let native = Kernel_network_provider.data_operations in
  assert (native.data_length text = String.length text);
  for offset = 0 to 255 do
    assert (native.data_byte text offset = offset)
  done;
  assert (native.data_slice text 11 237 = String.sub text 11 237);
  Printf.printf "PASS: checked live network views, sockets and datagram projections match native storage across 50,000 mutations.\n"

let () =
  let open Storage in
  let _, create = Kernel_creation_provider.make in
  let owner =
    Kernel_creation.process (create (ref 700) (Hashtbl.create 3) Hashtbl.create Hashtbl.create) None in
  let socket = Source.socket 8 (Policy.initial_socket 2 2) in
  let make_obj flags kind = {k=kind;fl=flags;pos=0;refs=1;opath="/checked"} in
  let object_ = make_obj 5 (Sock socket) in
  let entry = {obj=object_;cloexec=false} in
  let socket_read = Bytes.to_string (Bytes.of_string "borrowed") in
  let flow : Net.flow = {
    read=(fun () -> Lwt.return (`Data socket_read));
    write=(fun _ -> Lwt.return (Ok ())); close=(fun () -> Lwt.return_unit)
  } in
  let net : Net.t = {
    connect=(fun ip port -> assert (ip="peer" && port=19); Lwt.return (Ok flow));
    udp_send=(fun ~src_port:_ _ _ _ -> assert false);
    udp_listen=(fun _ _ -> assert false); local_ip=(fun () -> "local")
  } in
  let trace = ref false in
  let provider =
    Kernel_network_effects.make (fun () -> raise Exit) trace make_obj
      (fun p obj cloexec -> assert (p == owner && obj == object_ && cloexec); 11)
      (fun p number -> assert (p == owner); if number=7 then Some entry else None)
      (fun _ _ -> ()) (fun _ _ -> ()) (fun _ -> 0) (fun _ -> None)
      (fun _ _ _ _ _ -> ()) (fun _ _ _ -> ()) (fun _ _ _ -> ())
      (fun _ _ _ _ -> ()) (fun _ -> ()) (fun () -> ())
      (fun _ _ -> "") (fun _ -> 0) (fun _ _ -> ())
      (fun o _ count -> assert (o == object_); Lwt.return count)
      (fun o data -> assert (o == object_); Lwt.return (String.length data))
      (fun owned o data _ -> assert (owned == socket && o == object_); Lwt.return (String.length data))
      (fun index -> index + 1) in
  let expected_pid = Kernel_process.read_pid owner.Kernel_proc_layout.Layout.process_state in
  assert (provider.pid owner = expected_pid && provider.arg 10 = 11);
  owner.process_state <- Kernel_process.with_ppid owner.process_state 111;
  assert (Option.get (provider.fd owner 7) == object_ && provider.fd owner 29 = None);
  assert (provider.install owner object_ true = 11);
  let read = provider.pipe 4 1 2 3 and write = provider.pipe 5 7 11 13 in
  (match (provider.pair 23 expected_pid read write).k with
   | Sockpair {rx;tx;creator_pid} -> assert (rx == read && tx == write && creator_pid=expected_pid)
   | _ -> assert false);
  (match (provider.object_ 17 socket).k with Sock borrowed -> assert (borrowed == socket) | _ -> assert false);
  trace := true;
  assert (provider.trace ());
  let old_stack = !Net.stack and old_allow = !Net.allowed in
  Fun.protect ~finally:(fun () -> Net.stack := old_stack; Net.allowed := old_allow) (fun () ->
    Net.stack := Some net;
    Net.allowed := (fun ip port -> ip="peer" && port=19);
    assert (Option.get (provider.stack ()) == net && provider.allowed "peer" 19);
    assert (provider.local_ip net = "local");
    (match Lwt.state (provider.connect net "peer" 19) with
     | Lwt.Return (Ok raw) -> assert (raw == flow)
     | _ -> assert false);
    (match Lwt.state (provider.read flow) with
     | Lwt.Return (`Data raw) -> assert (raw == socket_read)
     | _ -> assert false);
    let builder = provider.builder 4 in
    provider.builder_char builder 65;
    provider.builder_append builder "B";
    assert (provider.builder_length builder = 2 && Buffer.contents builder = "AB");
    assert (Lwt.state (provider.send socket object_ "body" None) = Lwt.Return 4));
  print_endline "PASS: checked network syscall effects use live process/descriptors, socket layouts and the current native stack."
