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

let () =
 let get_object,(cloexec,(word,(kind,(pipe_word,flow)))) = Kernel_descriptor_native.providers in
 let impossible = Failure "descriptor kind" in
 let invalid () = raise impossible in
 let queue = ref [] in
 let push event = queue := event :: !queue in
 let table = Hashtbl.create 3 in
 let make table =
   Kernel_descriptor_provider.make get_object cloexec word kind pipe_word flow
     (fun _ _ -> push "close") (fun () -> push "notify")
     (fun _ _ -> push "write16") (fun _ -> push "read32"; 7)
     (fun _ _ -> push "write32")
     (fun address count -> assert (address = 17 && count = 2); push "peek"; "AZ")
     (fun address bytes offset count ->
       assert (address = 17 && offset = 0 && count = 2);
       push (Bytes.sub_string bytes offset count))
     invalid invalid table (fun _ -> 19) in
 let effects = make (Some table) in
 let object_ = {k=Null;fl=2;pos=9;refs=3;opath="/checked"} in
 effects.insert 11 object_ true;
 let entry = effects.required 11 in
 assert (effects.member 11 && effects.keys () = [11]);
 assert (Option.get (effects.lookup 11) == entry && effects.object_of entry == object_);
 effects.set_cloexec entry false;
 assert (not entry.cloexec);
 effects.set object_ D.Object_refs 13;
 effects.set object_ D.Object_flags 17;
 effects.set object_ D.Object_position 19;
 assert ((object_.refs,object_.fl,object_.pos) = (13,17,19));
 let pipe = {pbuf=Buffer.create 4;readers=2;writers=3;pgen=5} in
 effects.pipe_set pipe D.Pipe_readers 23;
 effects.pipe_set pipe D.Pipe_writers 29;
 effects.pipe_set pipe D.Pipe_generation 31;
 assert ((pipe.readers,pipe.writers,pipe.pgen) = (23,29,31));
 object_.k <- PipeR pipe;
 Buffer.add_string pipe.pbuf "pipe";
 assert (effects.buffer_length object_ = 4);
 object_.k <- PipeW pipe;
 (try ignore (effects.buffer_length object_); assert false with fault -> assert (fault == impossible));
 let snapshot = ref (Some [|"live", Vfs.root|]) in
 object_.k <- Dirh (Vfs.root,snapshot);
 effects.clear_directory object_;
 assert (!snapshot = None);
 let tty = Tty.create () in
 object_.k <- Tty tty;
 effects.terminal_group object_ 37;
 assert (effects.terminal_get object_ D.Terminal_group = 37);
 effects.termios_in object_ 17 2;
 effects.termios_out object_ 17 2;
 assert (!queue = ["AZ"; "peek"]);
 effects.remove 11;
 assert (effects.lookup 11 = None && effects.keys () = []);
 let missing = make None in
 assert (missing.arg 1 = 19);
 (try ignore (missing.lookup 11); assert false with Invalid_argument _ -> ());
 print_endline "PASS: checked descriptor factory uses the live descriptor table, owners and terminal bytes."

let () =
 let module O = Kernel_proc_layout.Layout in
 let get_object,(cloexec,(word,(kind,(pipe_word,flow)))) = Kernel_descriptor_native.providers in
 let invalid () = assert false in
 let factory =
   Kernel_descriptor_provider.make get_object cloexec word kind pipe_word flow
     (fun _ _ -> invalid ()) (fun () -> ()) (fun _ _ -> invalid ()) (fun _ -> invalid ())
     (fun _ _ -> invalid ()) (fun _ _ -> invalid ()) (fun _ _ _ _ -> invalid ()) invalid invalid in
 let describe, (prepare, (allocate, (install, (acquire, (release, (close, sweep)))))) =
   Kernel_descriptor_api.make factory (fun _ -> invalid ()) in
 let table = Hashtbl.create 8 in
 let owner : O.proc = {
   process_state=Kernel_process.initial 42 None table (Hashtbl.create 8)
 } in
 let object_ = {k=Null;fl=2;pos=3;refs=0;opath="/checked"} in
 acquire object_;
 assert (object_.refs = 1);
 release object_;
 assert (object_.refs = 0 && allocate owner = 0);
 acquire object_;
 acquire object_;
 assert (install ~cloexec:true ~min:8 owner object_ = 8);
 assert (install ~min:8 owner object_ = 9 && allocate ~min:8 owner = 10);
 let entry8 = Hashtbl.find table 8 and entry9 = Hashtbl.find table 9 in
 assert (entry8.obj == object_ && entry9.obj == object_ && entry8.cloexec && not entry9.cloexec);
 let provided = prepare ~arg:(fun index -> index * 3) owner in
 assert (provided.arg 11 = 33 && provided.required 9 == entry9);
 let object_only = describe ~table ~arg:(fun _ -> 7) () in
 assert (object_only.required 8 == entry8 && object_only.arg 0 = 7);
 sweep owner;
 assert (not (Hashtbl.mem table 8) && Hashtbl.find table 9 == entry9 && object_.refs = 1);
 assert (close owner 9 = 0 && object_.refs = 0 && Hashtbl.length table = 0);
 print_endline "PASS: checked descriptor API preserves optional defaults, current handles and close-on-exec mutation."
