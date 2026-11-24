module P = Kernel_object_io
module O = Kernel_objects.Layout

let () =
  let invalid () = raise Exit in
  let native = Kernel_object_provider.make invalid invalid in
  let owned k : O.obj = { k; fl = 17; pos = 0; refs = 1; opath = "" } in
  let pipe = Kernel_network_storage.make_pipe_storage 8 2 3 4 in
  let object_ = owned (O.PipeR pipe) in
  Buffer.add_string pipe.pbuf "original";
  assert (P.source native false object_ = P.Io_pipe_read (8,3));
  assert (Option.get (P.buffer native false object_) == pipe.pbuf);
  object_.k <- O.PipeW pipe;
  assert (P.source native true object_ = P.Io_pipe_write (8,2,4));
  pipe.pgen <- 80;
  assert (P.source native true object_ = P.Io_pipe_write (8,2,80));
  let pair = owned (O.Sockpair { rx=pipe; tx=Kernel_network_storage.idle_pipe 8; creator_pid=17 }) in
  assert (Option.get (P.buffer native false pair) == pipe.pbuf);
  assert (P.source native true pair = P.Io_pipe_write (0,0,0));
  let kind = O.Event { cnt = 9; sema = true; egen = -1 } in
  let event = owned kind in
  (match native.view event with P.Event actual -> assert (actual == kind) | _ -> assert false);
  (match kind with O.Event record -> record.cnt <- 10 | _ -> assert false);
  assert (P.source native false event = P.Io_event (10,true,-1));
  let kind = O.Timer { ticks = 4; next = min_int; interval = 100 } in
  let timer = owned kind in
  (match native.view timer with P.Timer actual -> assert (actual == kind) | _ -> assert false);
  (match kind with O.Timer record -> record.interval <- 110 | _ -> assert false);
  assert (P.source native false timer = P.Io_timer (4,min_int,110));
  (try ignore (native.kind_word kind P.Event_count); assert false with Exit -> ());
  (try ignore (native.semaphore kind); assert false with Exit -> ());
  let datagram = Kernel_network_storage.socket 16 (Kernel_network.initial_socket 2 2) in
  let socket = owned (O.Sock datagram) in
  assert (P.source native false socket = P.Io_datagram false);
  Queue.add ("peer", 5, "body") datagram.udpq;
  assert (P.source native false socket = P.Io_datagram true);
  assert (Option.get (P.buffer native false socket) == datagram.rx);
  assert (native.flags socket = 17);
  socket.fl <- -7;
  assert (native.flags socket = -7);
  assert (P.source native false (owned O.Null) = P.Io_null);
  assert (P.source native false (owned O.Zero) = P.Io_zero);
  assert (P.source native false (owned O.Rand) = P.Io_random);
  Printf.printf "PASS: real object I/O providers preserve inline variant owners, aliases, faults and live fields.\n"
