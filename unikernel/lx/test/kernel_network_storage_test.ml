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
