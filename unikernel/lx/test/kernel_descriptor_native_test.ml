module D = Kernel_descriptor
open Kernel_objects.Layout

let frozen_kind o = match o.k with
 | Reg _ -> D.Descriptor_regular | Dirh _ -> D.Descriptor_directory
 | Tty _ -> D.Descriptor_terminal
 | Null | Zero | Rand -> D.Descriptor_character
 | PipeR p -> D.Descriptor_reader p | PipeW p -> D.Descriptor_writer p
 | Sockpair {rx;tx;_} -> D.Descriptor_pair (rx,tx)
 | Sock s -> D.Descriptor_socket s | _ -> D.Descriptor_other

let () =
 let get_object,(cloexec,(word,(kind,(pipe_word,flow)))) = Kernel_descriptor_native.providers in
 let read = {pbuf=Buffer.create 4;readers=2;writers=3;pgen=5} in
 let write = {pbuf=Buffer.create 4;readers=7;writers=11;pgen=13} in
 let socket = {domain=2;stype=2;flow=None;connecting=false;rx=Buffer.create 4;
   eof=false;serr=0;lport=0;peer=None;udpq=Queue.create ();wq=Lwt.return_unit;sgen=0} in
 let object_ = {k=Null;fl=2;pos=9;refs=3;opath="/borrowed"} in
 let registered = {obj=object_;cloexec=false} in
 let table = Hashtbl.create 3 in
 let variants = [Reg Vfs.root; Dirh (Vfs.root,ref None); Tty (Tty.create ());
                 PipeR read; PipeW write; Sockpair {rx=read;tx=write;creator_pid=7};
                 Event {cnt=5;sema=true;egen=8}; Epoll table;
                 Timer {next=11;interval=8;ticks=7}; Null; Zero; Rand; Sock socket] in
 List.iter (fun raw ->
   object_.k <- raw;
   let observed = kind object_ in
   assert (observed = frozen_kind object_);
   match observed with
   | D.Descriptor_reader p -> assert (p == read)
   | D.Descriptor_writer p -> assert (p == write)
   | D.Descriptor_pair (r,w) -> assert (r == read && w == write)
   | D.Descriptor_socket s -> assert (s == socket)
   | _ -> ()) variants;
 assert (get_object registered == object_ && not (cloexec registered));
 registered.cloexec <- true;
 assert (cloexec registered);
 object_.refs <- min_int; object_.fl <- max_int; object_.pos <- -7;
 assert (word object_ D.Object_refs = min_int && word object_ D.Object_flags = max_int &&
         word object_ D.Object_position = -7);
 read.readers <- 19; read.writers <- 23; read.pgen <- 29;
 assert (pipe_word read D.Pipe_readers = 19 && pipe_word read D.Pipe_writers = 23 &&
         pipe_word read D.Pipe_generation = 29);
 let live : Net.flow = {read=(fun () -> assert false); write=(fun _ -> assert false);
                        close=(fun () -> Lwt.return_unit)} in
 let owned = Some live in
 socket.flow <- owned;
 assert (flow socket == owned);
 socket.flow <- None;
 assert (flow socket = None);
 let allocation evaluator =
   Gc.full_major ();
   let before = Gc.allocated_bytes () in
   for _ = 1 to 100_000 do ignore (Sys.opaque_identity (evaluator object_)) done;
   Gc.allocated_bytes () -. before in
 object_.k <- Sockpair {rx=read;tx=write;creator_pid=7};
 let expected = allocation frozen_kind and actual = allocation kind in
 assert (actual <= expected +. 4096.);
 Printf.printf "PASS: production descriptor classifier preserves native payloads, live fields and allocation (%.0f/%.0f bytes).\n" expected actual
