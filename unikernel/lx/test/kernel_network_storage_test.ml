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
