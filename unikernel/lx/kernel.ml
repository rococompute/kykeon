(* The Linux personality: processes, threads, file descriptors and the
   system-call table. Policies are migrating to Soma; guest-machine and Lwt
   operations are interpreted by native adapters inside the unikernel.

   Scheduling is cooperative at system-call granularity: a guest thread runs
   (Guest.enter) until it traps; the trap is handled by an Lwt promise.  A
   blocking call (futex wait, read on an empty tty, wait4, a pending dummy
   shell action) just leaves that thread's promise pending while every other
   thread, timer and network flow keeps going.  That is how asynchronous
   actions are handled: an action is a promise, and the agent's process is
   parked on it without blocking the VM. *)

open Lwt.Infix

let src = Logs.Src.create "lx" ~doc:"Linux personality"

module Log = (val Logs.src_log src : Logs.LOG)

module Policy = Kernel_policy
module Dispatch = Kernel_syscall
module Abi = Kernel_abi
module Abi_memory = Kernel_abi_adapter.Make(Guest)
module Descriptor = Kernel_descriptor
module Descriptor_runtime = Kernel_descriptor
module Clone = Kernel_clone
module Lifecycle = Kernel_lifecycle
module Lifecycle_runtime = Kernel_lifecycle
module Process = Kernel_process
module Image = Kernel_image
let image_memory : Image.memory_operations = {
  make_bad = (fun message -> Elf.Bad message);
  move = Guest.raw_memmove;
  new_space = Guest.space_new;
  free_space = Guest.space_free;
}
module Memory = Kernel_memory
module Memory_runtime = Kernel_memory
module Mapping = Kernel_mapping
module Mapping_runtime = Kernel_mapping
module Vector = Kernel_vector
module Transport = Kernel_transport
module Transport_runtime = Kernel_transport_adapter
module Io = Kernel_io
module Io_runtime = Kernel_io
module Socket = Kernel_socket
module Socket_memory = Kernel_socket_adapter.Make(Guest)
module Signal = Kernel_signal
let signal_memory = {
  Signal.get_register=Guest.get;set_register=Guest.set;get_u32=Guest.get_u32;get_u64=Guest.get_u64;
  memset=Guest.memset;set_u32=Guest.set_u32;set_u64=Guest.set_u64;memmove=Guest.memmove;
}

let trace = ref false
let ( let* ) = Lwt.bind

(* errno *)
let eperm = 1 and enoent = 2 and esrch = 3 and eintr = 4 and eio = 5 and ebadf = 9
and echild = 10 and eagain = 11 and enomem = 12 and eacces = 13 and efault = 14
and eexist = 17 and enotdir = 20 and eisdir = 21 and einval = 22 and emfile = 24
and enotty = 25 and espipe = 29 and epipe = 32 and erange = 34 and enosys = 38
and enotempty = 39 and enotsock = 88 and enoprotoopt = 92 and eopnotsupp = 95 and eafnosupport = 97
and etimedout = 110 and econnrefused = 111

(* ---------------- time ---------------- *)

let mono_ns () = Int64.to_int (Mirage_mtime.elapsed_ns ())
let real_s () = Ptime.to_float_s (Mirage_ptime.now ())
let sleep_ns n = Kernel_small_adapter.sleep Int64.of_int Mirage_sleep.ns n

(* ---------------- open file objects ---------------- *)

type pipe = { pbuf : Buffer.t; mutable readers : int; mutable writers : int; mutable pgen : int }

type obj = {
  mutable k : okind;
  mutable fl : int; (* O_* status flags *)
  mutable pos : int;
  mutable refs : int;
  mutable opath : string;
}

and okind =
  | Reg of Vfs.node
  | Dirh of Vfs.node * (string * Vfs.node) array option ref
  | Tty of Tty.t
  | PipeR of pipe
  | PipeW of pipe
  | Sockpair of { rx : pipe; tx : pipe; creator_pid : int }
  | Event of { mutable cnt : int; sema : bool; mutable egen : int }
  | Epoll of (int, epi) Hashtbl.t (* fd -> registration *)
  | Timer of { mutable next : int; mutable interval : int; mutable ticks : int } (* ns, mono *)
  | Null
  | Zero
  | Rand
  | Sock of sock

(* An internet socket over the unikernel's TCP/IP stack. *)
and sock = {
  domain : int; (* AF_INET / AF_INET6 (v4-mapped addresses only) *)
  stype : int; (* SOCK_STREAM / SOCK_DGRAM *)
  mutable flow : Net.flow option;
  mutable connecting : bool;
  rx : Buffer.t;
  mutable eof : bool;
  mutable serr : int; (* pending SO_ERROR *)
  mutable lport : int;
  mutable peer : (string * int) option;
  udpq : (string * int * string) Queue.t;
  mutable wq : unit Lwt.t; (* serialises writes *)
  mutable sgen : int;
}

(* An epoll registration.  [last] is the readiness last reported, for
   EPOLLET: an edge-triggered event is reported when a bit rises. *)
and epi = { mutable ev : int; mutable data : int; eobj : obj; mutable last : int; mutable lastgen : int }

type fd = { obj : obj; mutable cloexec : bool }

let o_wronly = 1 and o_rdwr = 2 and o_creat = 0o100 and o_excl = 0o200 and o_trunc = 0o1000
and o_append = 0o2000 and o_nonblock = 0o4000 and o_directory = 0o40000
and o_nofollow = 0o100000 and o_cloexec = 0o2000000 and o_path = 0o10000000

let mkobj ?(fl = o_rdwr) ?(path = "") k = { k; fl; pos = 0; refs = 1; opath = path }

(* ---------------- processes and threads ---------------- *)

type proc = {
  mutable process_state : ((int,fd) Hashtbl.t, thread, unit Lwt.u, Guest.space, hvm, (int,string) Hashtbl.t) Process.process_state
}

(* Reservations above 4 GiB (V8 reserves a sandbox of hundreds of GiB),
   backed page by page on first touch from 2 MiB chunks of guest memory. *)
and hvm = { mutable high_state : (int,int) Hashtbl.t Memory.space_state }

and thread = {
  tid : int;
  mutable proc : proc;
  ctx : Guest.ctx;
  mutable clear_tid : int;
  mutable alive : bool;
  mutable sigmask : int;
  mutable altstack : int * int * int; (* ss_sp, ss_flags, ss_size *)
  mutable pending : int list; (* asynchronous signals to deliver *)
  mutable interrupt : (unit -> unit) option; (* wakes a blocked syscall *)
}

let process_owned p = Option.map (fun ((root,private_address),length) -> root,private_address,length)
  p.process_state.Process.proc_owned_space

let procs : (int, proc) Hashtbl.t = Hashtbl.create 16
let next_pid = ref 1
let changed : unit Lwt_condition.t = Lwt_condition.create ()
let notify () = Lwt_condition.broadcast changed ()
let console_tty : Tty.t option ref = ref None
let syscalls = ref 0

(* Hook for the dummy shell's unknown commands: canned stub answers (stubs.ml) unless the unikernel installs something that really runs them. *)
let action_hook :
    (cwd:string -> string list -> stdin:(unit -> string Lwt.t) -> (int * string * string) option Lwt.t) ref =
  ref Stubs.run

let init_exit, init_exit_u = Lwt.wait ()
let init_pid = ref 0

(* ---------------- helpers ---------------- *)

let reg th i = Guest.get th.ctx i
let set_reg th i v = Guest.set th.ctx i v
let u32 = Policy.u32
let s32 = Policy.s32

let get_fd p n = Hashtbl.find_opt (p).process_state.Process.proc_fds n

let descriptor_effects ?table ?(arg=(fun _ -> assert false)) () = {
  Descriptor_runtime.arg;
  lookup=(fun n -> Hashtbl.find_opt (Option.get table) n);
  required=(fun n -> Hashtbl.find (Option.get table) n);
  member=(fun n -> Hashtbl.mem (Option.get table) n);
  insert=(fun n obj cloexec -> Hashtbl.replace (Option.get table) n {obj;cloexec});
  remove=(fun n -> Hashtbl.remove (Option.get table) n);
  object_of=(fun f -> f.obj); get_cloexec=(fun f -> f.cloexec); set_cloexec=(fun f v -> f.cloexec <- v);
  get=(fun o -> function Descriptor.Object_refs -> o.refs | Descriptor.Object_flags -> o.fl | Descriptor.Object_position -> o.pos);
  set=(fun o field value -> match field with Descriptor.Object_refs -> o.refs <- value | Descriptor.Object_flags -> o.fl <- value | Descriptor.Object_position -> o.pos <- value);
  kind=(fun o -> match o.k with
    | Reg _ -> Descriptor.Descriptor_regular | Dirh _ -> Descriptor.Descriptor_directory
    | Tty _ -> Descriptor.Descriptor_terminal
    | Null | Zero | Rand -> Descriptor.Descriptor_character
    | PipeR p -> Descriptor.Descriptor_reader p | PipeW p -> Descriptor.Descriptor_writer p
    | Sockpair {rx;tx;_} -> Descriptor.Descriptor_pair (rx,tx)
    | Sock s -> Descriptor.Descriptor_socket s | _ -> Descriptor.Descriptor_other);
  pipe_get=(fun p -> function Descriptor.Pipe_readers -> p.readers | Descriptor.Pipe_writers -> p.writers | Descriptor.Pipe_generation -> p.pgen);
  pipe_set=(fun p field v -> match field with Descriptor.Pipe_readers -> p.readers <- v | Descriptor.Pipe_writers -> p.writers <- v | Descriptor.Pipe_generation -> p.pgen <- v);
  flow=(fun s -> s.flow); clear_flow=(fun s -> s.flow <- None);
  async_close=(fun s f -> Kernel_flow_runtime.async_close Kernel_flow_runtime.native_operators {
    Kernel_flow_runtime.close_function=(fun (flow:Net.flow)->flow.Net.close);
    close_queue=(fun (socket:sock)->socket.wq);
  } s f);
  notify;
  size=(fun o -> match o.k with Reg n -> Vfs.size n | _ -> assert false);
  clear_directory=(fun o -> match o.k with Dirh (_,snapshot) -> snapshot := None | _ -> assert false);
  write16=Guest.set_u16; read32=Guest.get_u32; write32=Guest.set_u32;
  termios_out=(fun o address length -> match o.k with Tty t -> Guest.poke_sub address t.termios 0 length | _ -> assert false);
  termios_in=(fun o address length -> match o.k with Tty t -> Bytes.blit_string (Guest.peek address length) 0 t.termios 0 length | _ -> assert false);
  terminal_get=(fun o field -> match o.k with Tty t -> (match field with Descriptor.Terminal_rows -> t.ws_rows | Descriptor.Terminal_columns -> t.ws_cols | Descriptor.Terminal_group -> t.pgrp) | _ -> assert false);
  terminal_group=(fun o group -> match o.k with Tty t -> t.pgrp <- group | _ -> assert false);
  terminal_resize=(fun o rows columns -> match o.k with Tty t -> Tty.resize t rows columns | _ -> assert false);
  buffer_length=(fun o -> match o.k with Tty t -> Buffer.length t.input | PipeR p -> Buffer.length p.pbuf | Sock s -> Buffer.length s.rx | _ -> assert false);
  keys=(fun () -> Hashtbl.fold (fun n _ acc -> n::acc) (Option.get table) [])
}
let fd_effects ?arg p = descriptor_effects ~table:p.process_state.Process.proc_fds ?arg ()
let alloc_fd ?(min=0) p = Descriptor_runtime.perform (fd_effects p) (Descriptor.Descriptor_scan (min,(fun value -> Descriptor.Descriptor_done value)))
let install_fd ?(cloexec=false) ?(min=0) p obj = Descriptor_runtime.perform (fd_effects p) (Descriptor.install min obj cloexec (fun value -> Descriptor.Descriptor_done value))
let obj_open o = Descriptor_runtime.perform (descriptor_effects ()) (Descriptor.open_object o (Descriptor.Descriptor_done ()))
let obj_close o = Descriptor_runtime.perform (descriptor_effects ()) (Descriptor.close_object o (Descriptor.Descriptor_done ()))
let close_fd p number = Descriptor_runtime.perform (fd_effects p) (Descriptor.close number (fun value -> Descriptor.Descriptor_done value))

let pipe_cap = Policy.pipe_capacity

(* MAP_SHARED file mappings: the same (file, range) always maps to the same
   guest memory, so several mappers (SQLite's WAL index, one per connection)
   see each other's stores.  write(2) on the file is mirrored into them. *)
let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 8 (* ino -> (foff, len, addr) *)

let shared_map_entries ino = Hashtbl.find_opt shared_maps ino

let shared_ranges ino =
  Kernel_small_adapter.ranges shared_map_entries ino

let shared_lookup ino off len = Policy.shared_lookup (shared_ranges ino) off len

module Sysio = Kernel_sysio
module Sysio_runtime = Kernel_sysio
let sysio_mirror_effects = {
  Sysio_runtime.MirrorBindings.mirror_length=String.length;mirror_ranges=shared_ranges;
  mirror_sub=String.sub;mirror_poke=Guest.poke;
}
let shared_mirror_write inode position data =
  Sysio_runtime.mirror sysio_mirror_effects (Sysio.mirror_start inode position data)

(* Live object fields and native table observation; readiness policy is Source. *)
let readiness_effects = {
  Kernel_ready_adapter.kind=(fun o -> match o.k with
    | Reg _ | Dirh _ | Null | Zero | Rand -> Kernel_ready.Always
    | Tty t -> Kernel_ready.Terminal t
    | PipeR p -> Kernel_ready.Reader p | PipeW p -> Kernel_ready.Writer p
    | Sockpair s -> Kernel_ready.Pair (s.rx,s.tx)
    | Event e -> Kernel_ready.Event ((fun () -> e.cnt),(fun () -> e.egen))
    | Timer t -> Kernel_ready.Timer ((fun () -> t.ticks),(fun () -> t.next))
    | Epoll table -> Kernel_ready.Epoll table | Sock s -> Kernel_ready.Socket s);
  readable=Tty.readable;terminal_generation=(fun t -> t.Tty.in_gen);
  pipe_size=(fun p -> Buffer.length p.pbuf);pipe_readers=(fun p -> p.readers);
  pipe_writers=(fun p -> p.writers);pipe_generation=(fun p -> p.pgen);clock=mono_ns;
  socket_type=(fun s -> s.stype);socket_queue=(fun s -> not (Queue.is_empty s.udpq));
  socket_flow=(fun s -> s.flow <> None);socket_error=(fun s -> s.serr);socket_eof=(fun s -> s.eof);
  socket_size=(fun s -> Buffer.length s.rx);socket_generation=(fun s -> s.sgen);
  entry_mask=(fun e -> e.ev);entry_last=(fun e -> e.last);entry_lastgen=(fun e -> e.lastgen);entry_object=(fun e -> e.eobj);
  fold=(fun table callback initial -> Hashtbl.fold (fun _ e before -> callback e before) table initial);
}
let poll_obj o = Kernel_ready_adapter.poll_obj readiness_effects o
let ready_mask o mask = Kernel_ready_adapter.ready_mask readiness_effects o mask
let gen_of o = Kernel_ready_adapter.gen_of readiness_effects o
let epi_events e = Kernel_ready_adapter.epi_events readiness_effects e

let deliverable th = Policy.signals_deliverable th.sigmask th.pending

let wait_effects = {
  Kernel_wait.alive=(fun th -> th.alive);signals=deliverable;clock=mono_ns;
  changed=(fun () -> Lwt_condition.wait changed);sleep=sleep_ns;pick=Lwt.pick;
}
let wait_until ?deadline th condition = Kernel_wait.wait_until wait_effects deadline th condition

let apply_abi_writes = Abi_memory.writes
let ts_ns = Abi_memory.timespec

let write_ts a ns = apply_abi_writes (fun () -> 0) (Abi.timespec_plan a ns)

(* ---------------- read / write on objects ---------------- *)

let tty_write t s = Tty.write t s

module Object_io=Kernel_object_io
module Object_io_runtime=Kernel_object_io_adapter
let object_io_native = {
  Object_io.view=(fun o -> let kind=o.k in match kind with
    |Reg _->Object_io.File|Dirh _->Object_io.Directory|Null->Object_io.Null|Zero->Object_io.Zero|Rand->Object_io.Random
    |Tty tty->Object_io.Terminal tty|PipeR pipe->Object_io.Reader pipe|PipeW pipe->Object_io.Writer pipe
    |Sockpair pair->Object_io.Pair(pair.rx,pair.tx)|Event _->Object_io.Event kind|Timer _->Object_io.Timer kind
    |Sock socket->Object_io.Socket socket|_->Object_io.Other);
  flags=(fun o->o.fl);readable=Tty.readable;pipe_buffer=(fun p->p.pbuf);
  pipe_word=(fun p field->match field with Object_io.Pipe_readers->p.readers|Object_io.Pipe_writers->p.writers|Object_io.Pipe_generation->p.pgen);
  kind_word=(fun kind field->match kind,field with
    |Event e,Object_io.Event_count->e.cnt|Event e,Object_io.Event_generation->e.egen
    |Timer t,Object_io.Timer_ticks->t.ticks|Timer t,Object_io.Timer_next->t.next|Timer t,Object_io.Timer_interval->t.interval|_->assert false);
  semaphore=(function Event event->event.sema|_->assert false);
  socket_word=(fun socket field->match field with Object_io.Socket_type->socket.stype|Object_io.Socket_error->socket.serr);
  socket_flag=(fun socket field->match field with Object_io.Socket_connecting->socket.connecting|Object_io.Socket_eof->socket.eof);
  flow=(fun socket->socket.flow);socket_buffer=(fun socket->socket.rx);
  queue_empty=(fun socket->Queue.is_empty socket.udpq);peer=(fun socket->socket.peer);stack=(fun()-> !Net.stack);
  buffer_length=Buffer.length;length=String.length;
  ready_source=Object_io_runtime.ready_source;read_plan=Object_io_runtime.read_plan String.length;write_plan=Object_io_runtime.write_plan String.length;transport_plan=Transport.send_plan;
}
let io_source ~write o=Object_io_runtime.canonical_source(Object_io.source object_io_native write o)

let io_effects th o ~write ~send ~retry =
  let buffer () = Object_io_runtime.buffer object_io_native ~write o in
  { Io_runtime.read_file = (fun address length -> match o.k with
      | Reg n -> Vfs.pread_guest n o.pos address length | _ -> assert false);
    write_file = (fun position data -> match o.k with
      | Reg n -> Vfs.write_bytes n position (Bytes.unsafe_of_string data) 0 (String.length data) | _ -> assert false);
    position = (fun () -> o.pos);
    file_size = (fun () -> match o.k with Reg n -> Vfs.size n | _ -> assert false);
    shared = (fun () -> match o.k with Reg n -> Hashtbl.mem shared_maps n.ino | _ -> assert false);
    mirror = (fun position data -> match o.k with Reg n -> shared_mirror_write n.ino position data | _ -> assert false);
    set = (fun field value -> match field, o.k with
      | Io.Io_position, _ -> o.pos <- value
      | Io.Io_count, Event e -> e.cnt <- value
      | Io.Io_generation, Event e -> e.egen <- value
      | Io.Io_generation, PipeW p -> p.pgen <- value
      | Io.Io_generation, Sockpair {tx;_} -> tx.pgen <- value
      | Io.Io_ticks, Timer t -> t.ticks <- value
      | Io.Io_next, Timer t -> t.next <- value
      | Io.Io_error, Sock k -> k.serr <- value
      | _ -> assert false);
    random = (fun length -> Mirage_crypto_rng.generate length);
    tty_read = (fun length -> match o.k with Tty t -> Tty.read t length | _ -> assert false);
    tty_write = (fun data -> match o.k with Tty t -> tty_write t data | _ -> assert false);
    buffer_sub = (fun offset length -> Buffer.sub (buffer ()) offset length);
    buffer_clear = (fun () -> Buffer.clear (buffer ()));
    buffer_add = (fun data -> Buffer.add_string (buffer ()) data);
    take_datagram = (fun () -> match o.k with Sock k -> Option.map (fun (_,_,data) -> data) (Queue.take_opt k.udpq) | _ -> assert false);
    send; clock = mono_ns; notify;
    wait = (fun deadline -> wait_until ~deadline th (fun () -> Object_io_runtime.ready object_io_native ~write o)
      >|= Object_io_runtime.wait_result);
    retry }

let rec transport_effects k network =
  { Transport_runtime.allowed = (fun ip port -> !Net.allowed ip port);
    random_byte = (fun () -> Char.code (Mirage_crypto_rng.generate 1).[0]);
    port = (fun () -> k.lport);
    set = (fun field value -> match field with
      | Transport.Transport_port -> k.lport <- value
      | Transport.Transport_error -> k.serr <- value
      | Transport.Transport_eof -> k.eof <- value <> 0
      | Transport.Transport_generation -> k.sgen <- value);
    listen = (fun port -> match network with None -> assert false | Some net ->
      net.Net.udp_listen port (fun ip port data ->
        Transport_runtime.perform (transport_effects k network) (Transport.received k.sgen ip port data)));
    send = (fun source_port ip port data -> match network with None -> assert false | Some net ->
      Lwt.async (fun () -> net.Net.udp_send ~src_port:source_port ip port data));
    queue_write = (fun data complete -> Kernel_flow_runtime.queue_write Kernel_flow_runtime.native_operators {
      Kernel_flow_runtime.queue_flow=(fun (socket:sock)->socket.flow);
      queue_current=(fun (socket:sock)->socket.wq);queue_publish=(fun (socket:sock) promise->socket.wq<-promise);
      flow_write=(fun (flow:Net.flow) data->flow.Net.write data);no_flow=(fun()->assert false);
    } k data complete);
    enqueue = (fun ip port data -> Queue.add (ip,port,data) k.udpq);
    notify }

let object_io_effects = {
  Object_io_runtime.native=object_io_native;io=io_effects;
  perform=Io_runtime.perform {memset=Guest.memset;poke=Guest.poke;store64=Guest.set_u64};
  transport=transport_effects;perform_transport=Transport_runtime.perform;
}
let obj_read th o address length=Object_io_runtime.read object_io_effects th o address length
let obj_write th o data=Object_io_runtime.write object_io_effects th o data
let sock_send th socket object_ data destination=Object_io_runtime.send object_io_effects th socket object_ data destination

(* ---------------- filesystem primitives ---------------- *)

module Filesystem = Kernel_filesystem
(* Individual effects for syscall I/O; control and Vector policy compose in Source. *)
let sysio_effects th arg = {
  Sysio_runtime.NativeBindings.arg;descriptor=get_fd;object_=(fun (fd:fd)->fd.obj);
  view=(fun object_->match object_.k with
    |Reg node->Sysio.Object_regular node|Dirh(node,snapshot)->Sysio.Object_directory(node,snapshot)
    |Null->Sysio.Object_null|Zero->Sysio.Object_zero|Rand->Sysio.Object_random|_->Sysio.Object_other);
  position=(fun object_->object_.pos);assign_position=(fun object_ position->object_.pos<-position);
  peek=Guest.peek;trace=(fun()-> !trace);pid=(fun process->process.process_state.Process.proc_pid);
  length=String.length;substring=String.sub;
  log=(fun render->Log.info(fun m->let pid,text=render()in m "[%d] stderr: %S" pid text));
  read=(fun object_ address length->obj_read th object_ address length);
  write=(fun object_ data->obj_write th object_ data);
  pread=Vfs.pread_guest;bytes=Bytes.of_string;
  pwrite=(fun node offset data count->Vfs.write_bytes node offset data 0 count);
  inode=(fun node->node.Vfs.ino);dtype=Vfs.dtype;shared=(Hashtbl.mem shared_maps);mirror=sysio_mirror_effects;
  snapshot_get=( ! );snapshot_set=(fun snapshot entries->snapshot:=Some entries);
  entries=Vfs.entries;fold=Hashtbl.fold;sort=(List.sort compare);
  array_new=Array.of_list;array_length=Array.length;array_get=Array.get;
  slot_new=(fun()->ref None);slot_get=( ! );slot_set=(fun slot buffer->slot:=Some buffer);
  buffer_new=Buffer.create;buffer_add=Buffer.add_string;buffer_contents=Buffer.contents;
  read64=Guest.get_u64;zero=(fun address length->Guest.memset address 0 length);
  store64=Guest.set_u64;store16=Guest.set_u16;store32=Guest.set_u32;
  char=(fun address value->Guest.poke address (String.make 1 (Char.chr value)));poke=Guest.poke;
  pipe_buffer=Buffer.create;
  pipe_new=(fun pbuf readers writers pgen->{pbuf;readers;writers;pgen});
  pipe_object=(fun pipe writer flags->mkobj ~fl:flags (if writer then PipeW pipe else PipeR pipe));
  install=(fun cloexec process object_->install_fd ~cloexec process object_);
}

module Filesystem_runtime = Kernel_filesystem.NativeBindings
let filesystem_native = {
  Filesystem.parse_int=int_of_string_opt; length=String.length; substring=String.sub; basename=Filename.basename;
  sort_ranges=(fun compare ranges -> List.sort compare ranges);
  render_map=(fun low high suffix -> Printf.sprintf "%012x-%012x rwxp 00000000 00:00 0%s\n" low high suffix);
  render_stat=(fun pid name parent group last_group -> Printf.sprintf "%d (%s) R %d %d %d 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 0 0 0\n" pid name parent group last_group);
  time_zero=0.
}
let filesystem_effects = {
  Filesystem_runtime.text=(fun p -> function Filesystem.Process_cwd -> p.process_state.Process.proc_cwd | Filesystem.Process_exe -> p.process_state.Process.proc_exe);
  texts=(fun p -> function Filesystem.Process_cmdline -> p.process_state.Process.proc_cmdline | Filesystem.Process_env -> p.process_state.Process.proc_env);
  word=(fun p -> function Filesystem.Process_pid -> p.process_state.Process.proc_pid | Filesystem.Process_ppid -> p.process_state.Process.proc_ppid
    | Filesystem.Process_pgid -> p.process_state.Process.proc_pgid | Filesystem.Process_umask -> p.process_state.Process.proc_umask);
  ranges=(fun p files -> if files then p.process_state.Process.proc_fmaps else p.process_state.Process.proc_maps);
  threads=(fun p -> p.process_state.Process.proc_threads); sp=(fun th -> reg th Guest.r_sp);
  fd=(fun p number -> Option.map (fun f -> f.obj) (get_fd p number));
  view=(fun o -> {Filesystem.object_path=o.opath; object_type=(match o.k with
    | Reg n -> Filesystem.Object_regular n | Dirh (n,_) -> Filesystem.Object_directory n
    | Tty _ -> Filesystem.Object_terminal | Null | Zero | Rand -> Filesystem.Object_character
    | PipeR _ | PipeW _ -> Filesystem.Object_pipe | Sockpair _ | Sock _ -> Filesystem.Object_socket | _ -> Filesystem.Object_other)});
  node=(fun n -> match n.Vfs.kind with Dir d -> Filesystem.Node_directory d | Chr name -> Filesystem.Node_character name
    | Symlink target -> Filesystem.Node_symlink target | _ -> Filesystem.Node_other);
  node_time=(fun n -> n.Vfs.mtime); node_ino=(fun n -> n.Vfs.ino); node_mode=(fun n -> n.Vfs.mode); node_size=Vfs.size; node_type=Vfs.s_ifmt;
  normalize=Vfs.normalize;
  resolve=(fun follow cwd path -> try Ok (Vfs.resolve ~follow ~cwd path) with Vfs.Err error -> Error error);
  parent=(fun cwd path -> try Ok (Vfs.parent ~cwd path) with Vfs.Err error -> Error error);
  file=(fun mode contents -> Vfs.new_file ?mode contents);
  make=(fun flags path kind -> mkobj ~fl:flags ~path (match kind with
    | Filesystem.Make_regular node -> Reg node | Filesystem.Make_directory node -> Dirh (node,ref None)
    | Filesystem.Make_terminal terminal -> Tty terminal | Filesystem.Make_null -> Null | Filesystem.Make_zero -> Zero | Filesystem.Make_random -> Rand));
  console=(fun () -> !console_tty); add=Vfs.add;
  arg=(fun _ -> assert false); path_arg=(fun _ -> assert false);
  lookup=(fun follow cwd path -> Vfs.lookup ~follow ~cwd path);
  directory=(fun mode -> Vfs.mk (Dir (Hashtbl.create 8)) mode); symlink=(fun target mode -> Vfs.mk (Symlink target) mode);
  entries=Vfs.entries; find=Hashtbl.find_opt; table_length=Hashtbl.length; remove=Hashtbl.remove;
  now=real_s; mtime=(fun node time -> node.Vfs.mtime <- time);
  set_cwd=(fun p cwd -> p.process_state <- Process.with_cwd p.process_state cwd);
  install=(fun p obj cloexec -> install_fd ~cloexec p obj);
  poke=Guest.poke; zero=(fun address size -> Guest.memset address 0 size); write64=Guest.set_u64;
  write_stat=(fun legacy address value ->
    apply_abi_writes (fun () -> int_of_float value.Filesystem.stat_time)
      ((if legacy then Abi.stat_plan else Abi.statx_plan) address value.Filesystem.stat_mode value.Filesystem.stat_ino value.Filesystem.stat_size value.Filesystem.stat_device));
  truncate=Vfs.truncate
}
let filesystem_perform action = Filesystem.native_perform filesystem_effects action
(* ---------------- memory ---------------- *)

let add_map p a l = (let __kykeon_process_value = ((a, l) :: (p).process_state.Process.proc_maps) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_maps __kykeon_process_target.process_state __kykeon_process_value)

let remove_range p a l =
  (let __kykeon_process_value = (Policy.remove_ranges a l (p).process_state.Process.proc_maps) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_maps __kykeon_process_target.process_state __kykeon_process_value);
  Mem.release a l

let map_len_at p a = Policy.map_len_at (p).process_state.Process.proc_maps a

(* ---------------- fixed-address images ----------------

   An ET_EXEC program must sit at its link address.  The first process to
   run it maps it there; a later process running the same file (Bun's
   `claude` re-executes itself, e.g. as its embedded ripgrep) shares the
   read-only segments and gets a private page table whose writable range
   maps to frames of its own (Guest.space_new).  The span stays reserved
   until the last process using it is gone. *)

type fimg = { span : int * int; segs : (int * int * bool) list; mutable refs : int }

let fixed_images : (int, fimg) Hashtbl.t = Hashtbl.create 4

let in_resv h a = Policy.in_reservations a (h).high_state.Memory.space_resv

let memory_effects = {
  Memory_runtime.allocate = (fun alignment length -> Mem.alloc ~align:alignment length);
  fault=Guest.Fault;raw_memset=Guest.raw_memset;raw_memmove=Guest.raw_memmove;space_map=Guest.space_map;space_unmap=Guest.space_unmap;
  snapshot = (fun h -> Memory.space_memory_view h.high_state);
  current = (fun h value -> (let __kykeon_space_value = (value) in let __kykeon_space_target = (h) in __kykeon_space_target.high_state <- Memory.space_with_cur __kykeon_space_target.high_state __kykeon_space_value)); set_end = (fun h value -> (let __kykeon_space_value = (value) in let __kykeon_space_target = (h) in __kykeon_space_target.high_state <- Memory.space_with_cur_end __kykeon_space_target.high_state __kykeon_space_value));
  spare = (fun h values -> (let __kykeon_space_value = (values) in let __kykeon_space_target = (h) in __kykeon_space_target.high_state <- Memory.space_with_spare __kykeon_space_target.high_state __kykeon_space_value)); chunks = (fun h values -> (let __kykeon_space_value = (values) in let __kykeon_space_target = (h) in __kykeon_space_target.high_state <- Memory.space_with_chunks __kykeon_space_target.high_state __kykeon_space_value));
  lookup = (fun h page -> Hashtbl.find_opt (h).high_state.Memory.space_pages page);
  parent_lookup = (fun h page -> match (h).high_state.Memory.space_parent_pages with Some pages -> Hashtbl.find_opt pages page | None -> assert false);
  store_page = (fun h page frame -> Hashtbl.replace (h).high_state.Memory.space_pages page frame);
  remove_page = (fun h page -> Hashtbl.remove (h).high_state.Memory.space_pages page);
  count = (fun h -> Hashtbl.length (h).high_state.Memory.space_pages);
  entries = (fun h -> Hashtbl.fold (fun page frame acc -> (page,frame)::acc) (h).high_state.Memory.space_pages [])
}

let hvm_frame h = Memory_runtime.perform memory_effects (Memory.frame h (memory_effects.snapshot h) (fun value -> Memory.Memory_done value))

let hvm_page p address = Memory_runtime.perform memory_effects (Memory.page (p).process_state.Process.proc_hvm (p).process_state.Process.proc_space address)

let hvm_release h space address length = Memory_runtime.perform memory_effects (Memory.release h space address length)

let resv_remove h a len = (let __kykeon_space_value = (Policy.remove_ranges a len (h).high_state.Memory.space_resv) in let __kykeon_space_target = (h) in __kykeon_space_target.high_state <- Memory.space_with_resv __kykeon_space_target.high_state __kykeon_space_value)

let high_init_effects = {
  Kernel_high_init_adapter.root=(fun p -> p.process_state.Process.proc_space);
  high=(fun p -> p.process_state.Process.proc_hvm);new_root=(fun () -> Guest.space_new 0 0 0);
  set_root=(fun p root -> p.process_state <- Process.with_space p.process_state root);
  set_owned=(fun p root -> p.process_state <- Process.with_owned_space p.process_state (Some ((root,0),0)));
  initial=(fun p -> {high_state=Memory.space_initial Guest.high_base p.process_state.Process.proc_pid (Hashtbl.create 1024)});
  set_high=(fun p h -> p.process_state <- Process.with_hvm p.process_state (Some h));
  window=(fun p -> p.process_state.Process.proc_gspace);
  window_view=(fun g -> (g.Guest.lo,g.Guest.hi),g.Guest.delta);
  set_window=(fun p lo hi delta cow_lo cow_hi -> p.process_state <- Process.with_gspace p.process_state
    (Some {Guest.lo;hi;delta;page=hvm_page p;cow_lo;cow_hi}));
  low=(fun () -> Mem.lo);limit=(fun () -> !Mem.hi);
  new_readonly=(fun low high -> Guest.space_new_ro 0 0 0 low high);
  snapshot=(fun h -> h.high_state);
  fork=(fun p low high parent_state -> {high_state=Memory.space_fork Guest.high_base p.process_state.Process.proc_pid low high (Hashtbl.create 64) parent_state});
  fault=(fun () -> Guest.Fault);
}
let ensure_hvm p = Kernel_high_init_adapter.ensure high_init_effects p

(* A fork child (clone without CLONE_VM): guest memory read-only in its page
   table, copied page by page on write, so that what it does before execve
   (musl's fork-child bookkeeping, pre_exec hooks, Rust setting `environ`
   to the child's envp) never reaches the parent, whose other threads keep
   running.  A parent with high memory (big reservations) lends its high
   pages too: the child copies each one when it first touches it. *)
let make_cow_child ~(parent : proc) p = Kernel_high_init_adapter.cow_child high_init_effects ~parent p

(* Decide where process [p]'s new fixed image goes (Elf.claim). *)
let image_segments segments = List.map (fun (address,length,writable) -> ((address,length),writable)) segments

let image_effects p = {
  Image.lookup = (fun inode -> Hashtbl.find_opt fixed_images inode);
  snapshot = (fun f -> { Image.image_low = fst f.span; image_high = snd f.span;
    image_segments = image_segments f.segs; image_refs = f.refs });
  spans = (fun () -> Hashtbl.fold (fun _ f acc -> f.span::acc) fixed_images []);
  is_free = Mem.is_free; allocate = (fun length -> Mem.alloc length); release = Mem.release;
  reserve = Mem.reserve_at; holes = Mem.reserve_free_in;
  refs = (fun f refs -> f.refs <- refs); remove = (fun inode -> Hashtbl.remove fixed_images inode);
  register = (fun inode low high segments -> Hashtbl.replace fixed_images inode {span=(low,high);segs=segments;refs=1});
  add_fixed = (fun inode -> (let __kykeon_process_value = (inode::(p).process_state.Process.proc_fixed) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_fixed __kykeon_process_target.process_state __kykeon_process_value)); clear_fixed = (fun () -> (let __kykeon_process_value = ([]) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_fixed __kykeon_process_target.process_state __kykeon_process_value));
  add_maps = (fun ranges -> List.iter (fun (address,length) -> add_map p address length) ranges);
  clear_maps = (fun () -> (let __kykeon_process_value = ([]) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_maps __kykeon_process_target.process_state __kykeon_process_value)); space = (fun space -> (let __kykeon_process_value = (space) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_space __kykeon_process_target.process_state __kykeon_process_value));
  window = (fun lo hi delta -> (let __kykeon_process_value = (Some {Guest.lo;hi;delta;page=(fun address -> hvm_page p address);cow_lo=0;cow_hi=0}) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value));
  clear_window = (fun () -> (let __kykeon_process_value = (None) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value));
  owned = (fun space private_address length -> (let __kykeon_process_value = (Some (space,private_address,length)) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value)));
  clear_owned = (fun () -> (let __kykeon_process_value = (None) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value))); clear_high = (fun () -> (let __kykeon_process_value = (None) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_hvm __kykeon_process_target.process_state __kykeon_process_value));
  log_shared = (fun length private_address low high -> Log.info (fun m -> m "[%d] second instance of a fixed-address image: private %d MiB at %#x for %#x-%#x" (p).process_state.Process.proc_pid (length lsr 20) private_address low high));
  log_private = (fun low high length private_address -> Log.info (fun m -> m "[%d] fixed-address image %#x-%#x overlaps another program: private %d MiB at %#x" (p).process_state.Process.proc_pid low high (length lsr 20) private_address))
}

let release_all p = Image.perform image_memory (image_effects p) (Image.release_all (p).process_state.Process.proc_maps)
let leave_fixed p = Image.perform image_memory (image_effects p) (Image.leave (p).process_state.Process.proc_fixed)
let drop_space p =
  let high = Option.map (fun h -> (h).high_state.Memory.space_owner,(h).high_state.Memory.space_chunks) (p).process_state.Process.proc_hvm in
  let owned = Option.map (fun (space,private_address,length) -> ((space,private_address),length)) (process_owned (p)) in
  Image.perform image_memory (image_effects p) (Image.drop_space (p).process_state.Process.proc_pid high owned)

let claim_fixed p ~ino segs =
  match Image.perform image_memory (image_effects p) (Image.claim ino (image_segments segs)) with
  | Image.Image_fresh -> `Fresh
  | Image.Image_shared false -> `Shared None
  | Image.Image_shared true -> `Shared (p).process_state.Process.proc_gspace
  | Image.Image_private -> `Private (p).process_state.Process.proc_gspace

let mapping_state p = {
  Mapping.map_ranges = (p).process_state.Process.proc_maps; file_ranges = (p).process_state.Process.proc_fmaps;
  break_lower = (p).process_state.Process.proc_brk_lo; break_current = (p).process_state.Process.proc_brk; break_upper = (p).process_state.Process.proc_brk_hi;
  has_high = (p).process_state.Process.proc_hvm <> None
}

let mapping_high_log p address stop =
  Log.info (fun m -> m "[%d] high reservation %#x-%#x" (p).process_state.Process.proc_pid address stop)

let mapping_effects p =
  let high () = match (p).process_state.Process.proc_hvm with Some h -> h | None -> assert false in
  { Mapping_runtime.is_free = Mem.is_free;
    reserve = Mem.reserve_at; allocate = (fun length -> Mem.alloc length);
    file = (fun fd -> match get_fd p fd with Some {obj={k=Reg n;_};_} -> Some n | _ -> None);
    shared_lookup = (fun n offset length -> shared_lookup n.Vfs.ino offset length);
    record_shared = (fun n offset length address ->
      Kernel_small_adapter.record
        (fun n -> Hashtbl.find_opt shared_maps n.Vfs.ino)
        (fun offset length address -> (offset,length,address))
        (fun n entries -> Hashtbl.replace shared_maps n.Vfs.ino entries)
        n offset length address);
    read_file = Vfs.pread_guest; memmove = Guest.memmove; memset = Guest.memset; sync_icache = Guest.sync_icache;
    add_map = add_map p; remove_map = remove_range p;
    file_add = (fun address length -> (let __kykeon_process_value = ((address,length)::(p).process_state.Process.proc_fmaps) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_fmaps __kykeon_process_target.process_state __kykeon_process_value));
    ensure_high = (fun () -> let h=ensure_hvm p in (h).high_state.Memory.space_next_va,(h).high_state.Memory.space_resv);
    high_release = (fun address length -> hvm_release (high ()) (p).process_state.Process.proc_space address length);
    high_add = (fun address length -> let h=high () in (let __kykeon_space_value = ((address,length)::(h).high_state.Memory.space_resv) in let __kykeon_space_target = (h) in __kykeon_space_target.high_state <- Memory.space_with_resv __kykeon_space_target.high_state __kykeon_space_value));
    high_remove = (fun address length -> resv_remove (high ()) address length);
    high_next = (fun address -> (let __kykeon_space_value = (address) in let __kykeon_space_target = ((high ())) in __kykeon_space_target.high_state <- Memory.space_with_next_va __kykeon_space_target.high_state __kykeon_space_value));
    high_log = (fun address stop -> Kernel_small_adapter.high_log !trace
      mapping_high_log
      p address stop);
    store_break = (fun value -> (let __kykeon_process_value = (value) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk __kykeon_process_target.process_state __kykeon_process_value)); store_break_upper = (fun value -> (let __kykeon_process_value = (value) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk_hi __kykeon_process_target.process_state __kykeon_process_value))
  }

(* ---------------- process lifecycle ---------------- *)

let futexes : (int, (thread * unit Lwt.u) list) Hashtbl.t = Hashtbl.create 64

let lifecycle_effects = {
  Lifecycle_runtime.process=(fun p -> {Lifecycle.lifecycle_pid=p.process_state.Process.proc_pid;
    lifecycle_ppid=p.process_state.Process.proc_ppid; lifecycle_status=p.process_state.Process.proc_status;
    lifecycle_vfork=p.process_state.Process.proc_vfork_waiter});
  thread=(fun t -> {Lifecycle.lifecycle_alive=t.alive; lifecycle_clear_tid=t.clear_tid; lifecycle_owner=t.proc;
    lifecycle_mask=t.sigmask; lifecycle_pending=t.pending; lifecycle_interrupt=t.interrupt});
  threads=(fun p -> p.process_state.Process.proc_threads);
  write_threads=(fun p threads -> p.process_state <- Process.with_threads p.process_state threads);
  alive=(fun t value -> t.alive <- value); pending=(fun t pending -> t.pending <- pending); interrupt=(fun f -> f ());
  translate=Guest.tr; waiters=(fun a -> Hashtbl.find_opt futexes a);
  futex_remove=(fun a -> Hashtbl.remove futexes a); futex_store=(fun a values -> Hashtbl.replace futexes a values);
  wake=(fun u -> Lwt.wakeup_later u ()); write32=Guest.set_u32;
  clear_vfork=(fun p -> p.process_state <- Process.with_vfork_waiter p.process_state None);
  with_translation=(fun p f -> Guest.with_space p.process_state.Process.proc_gspace f);
  status=(fun p status -> p.process_state <- Process.with_status p.process_state (Some status));
  close_descriptors=(fun p -> Hashtbl.iter (fun _ f -> obj_close f.obj) p.process_state.Process.proc_fds);
  reset_descriptors=(fun p -> Hashtbl.reset p.process_state.Process.proc_fds);
  release_maps=release_all; leave_images=leave_fixed; drop_space;
  processes=(fun f -> Hashtbl.iter (fun _ p -> f p) procs);
  parent=(fun p pid -> p.process_state <- Process.with_ppid p.process_state pid);
  init_pid=(fun () -> !init_pid); init_exit=(fun status -> Lwt.wakeup_later init_exit_u status);
  find_process=(fun pid -> Hashtbl.find_opt procs pid);
  sigaction=(fun p signo -> Hashtbl.find_opt p.process_state.Process.proc_sigact signo);
  notify
}
let futex_wake address count = Lifecycle_runtime.perform lifecycle_effects (Lifecycle.futex_wake address count (fun n -> Lifecycle.Lifecycle_done n))
let thread_exit th = Lifecycle_runtime.perform lifecycle_effects (Lifecycle.thread_exit (==) th (Lifecycle.Lifecycle_done ()))
let release_vfork p = Lifecycle_runtime.perform lifecycle_effects (Lifecycle.release_vfork p (Lifecycle.Lifecycle_done ()))
let proc_exit p status = Lifecycle_runtime.perform lifecycle_effects (Lifecycle.process_exit (==) p status)

module Creation=Kernel_creation
module Creation_runtime=Kernel_creation_adapter
(* Cache the native triple once, as the original literal was shared by all
   newly allocated threads. Its field values remain Source configuration. *)
let creation_stack=let defaults=Creation.defaults in
 (defaults.Creation.default_stack_pointer,defaults.default_stack_flags,defaults.default_stack_size)
let creation_effects={
 Creation_runtime.counter=(fun()-> !next_pid);next_identifier=Process.next_identifier;
 set_counter=(fun value->next_pid:=value);
 signal_table=Hashtbl.create;descriptor_table=Hashtbl.create;
 snapshot=(fun (parent:proc)->parent.process_state);initial=Process.initial;
 process_record=(fun state->{process_state=state});register=(fun identifier process->Hashtbl.replace procs identifier process);
 thread_record=(fun defaults tid proc ctx->{tid;proc;ctx;clear_tid=defaults.Creation.default_clear_tid;
  alive=defaults.default_alive;sigmask=defaults.default_mask;altstack=creation_stack;
  pending=defaults.default_pending;interrupt=defaults.default_interrupt});
 threads=(fun process->process.process_state.Process.proc_threads);
 publish=(fun process threads->process.process_state<-Process.with_threads process.process_state threads);
}
let new_proc ?parent ()=Creation_runtime.process creation_effects parent
let new_thread ?tid process context=Creation_runtime.thread creation_effects tid process context

(* ---------------- exec ---------------- *)

let close_cloexec p =
  Hashtbl.filter_map_inplace (fun _ f -> Descriptor_runtime.perform (fd_effects p) (Descriptor.filter_entry f)) (p).process_state.Process.proc_fds

let builtin_of_node (n : Vfs.node) = match n.kind with Builtin b -> Some b | _ -> None

module Exec = Kernel_exec
module Exec_runtime = Kernel_exec
let exec_search_effects = {
  Exec_runtime.SearchBindings.cwd=(fun p -> p.process_state.Process.proc_cwd);
  lookup=(fun cwd path -> Vfs.lookup ~cwd path); normalize=Vfs.normalize
}
let find_exec p env path = Exec_runtime.find_exec_native exec_search_effects p env path

let spawn_thread_ref : (thread -> unit) ref = ref (fun _ -> ())

let do_execve_ref : (thread -> string -> string list -> string list -> int Lwt.t) ref = ref (fun _ _ _ _ -> Lwt.return (-enosys))

(* The dummy shell's [spawn] hook for process [p]: run argv.(0), when it is
   an ELF in the guest's filesystem, as a child process of [p].  Its stdout
   and stderr are pipes drained into [out] and [err] as it writes; its stdin
   is the given input (then end of file) or, when the shell has none of its
   own to give, [p]'s fd 0, as a real shell's child inherits it.  The answer
   is its exit status, or None for a name that is not such a program. *)
module Program = Kernel_program
module Program_runtime = Kernel_program
let program_effects = {
  Program_runtime.NativeBindings.find=(fun p cwd env path -> let lookup={process_state=Process.with_cwd p.process_state cwd} in find_exec lookup env path);
  mode=(fun node -> match node.Vfs.kind with File _ -> Some node.mode | _ -> None);
  head=Elf.head;input=(fun input -> input ());make_sink=Fun.id;
  new_process=(fun parent -> new_proc ?parent ());pid=(fun p -> p.process_state.Process.proc_pid);
  space=(fun p value -> p.process_state <- Process.with_space p.process_state value);
  reset=(fun p field -> p.process_state <- match field with
    | Program.Program_gspace -> Process.with_gspace p.process_state None
    | Program.Program_hvm -> Process.with_hvm p.process_state None
    | Program.Program_owned -> Process.with_owned_space p.process_state None);
  cwd=(fun p cwd -> p.process_state <- Process.with_cwd p.process_state cwd);
  normalize=(fun cwd path -> Vfs.normalize ~cwd path);length=String.length;
  buffer=(fun capacity -> {pbuf=Buffer.create capacity;readers=0;writers=0;pgen=0});
  pipe=(fun capacity readers writers pgen -> {pbuf=Buffer.create capacity;readers;writers;pgen});
  append=(fun buffer text -> Buffer.add_string buffer.pbuf text);
  object_new=(fun fl kind -> mkobj ~fl (match kind with Program.Program_null -> Null | Program.Program_pipe_read p -> PipeR p | Program.Program_pipe_write p -> PipeW p));
  install=(fun p object_ -> ignore (install_fd p object_));fd=(fun p number -> Option.map (fun fd -> fd.obj) (get_fd p number));open_object=obj_open;
  context=Guest.ctx_new;thread=(fun p tid ctx -> new_thread ~tid p ctx);
  trace=(fun () -> !trace);
  log_spawn=(fun p argv child -> Log.info (fun m -> m "[%d] shell runs %s as [%d]" p.process_state.Process.proc_pid (String.concat " " argv) child.process_state.Process.proc_pid));
  exec=(fun th path argv env -> !do_execve_ref th path argv env);exit=proc_exit;
  reaped=(fun p -> p.process_state <- Process.with_reaped p.process_state true);
  remove=(fun pid -> Hashtbl.remove procs pid);
  error_text=(fun path errno -> Printf.sprintf "sh: %s: cannot execute (errno %d)\n" path errno);
  sink=(fun sink text -> sink text);threads=(fun p -> p.process_state.Process.proc_threads);spawn=(fun thread -> !spawn_thread_ref thread);
  contents=(fun buffer -> Buffer.contents buffer.pbuf);size=(fun buffer -> Buffer.length buffer.pbuf);clear=(fun buffer -> Buffer.clear buffer.pbuf);
  writers=(fun pipe -> pipe.writers);readers=(fun pipe value -> pipe.readers <- value);
  status=(fun p -> p.process_state.Process.proc_status);put_status=(fun p value -> p.process_state <- Process.with_status p.process_state (Some value));
  notify;wait=(fun () -> Lwt_condition.wait changed);
  index=(fun text -> String.index_opt text '=');slice=String.sub;
  read_view=(fun object_ -> match object_.k with PipeR p | Sockpair {rx=p;_} -> Program.Program_read_pipe p | Tty t -> Program.Program_read_tty t | Reg n -> Program.Program_read_regular n | _ -> Program.Program_read_other);
  buffer_slice=(fun buffer offset length -> Buffer.sub buffer.pbuf offset length);
  tty_readable=Tty.readable;tty_read=Tty.read;read_string=Vfs.read_string;
  position=(fun object_ -> object_.pos);put_position=(fun object_ position -> object_.pos <- position);write=obj_write;
  dummy=(fun proc ctx spec -> {tid=spec.Program.program_tid;proc;ctx;clear_tid=spec.Program.program_clear_tid;alive=spec.Program.program_alive;
    sigmask=spec.Program.program_mask;altstack=(spec.Program.program_stack_pointer,spec.Program.program_stack_flags,spec.Program.program_stack_size);
    pending=spec.Program.program_pending;interrupt=None});
  make_io=(fun p spawn read write env -> Shell.make_io ~spawn:(fun ~cwd ~env argv ~stdin ~out ~err -> spawn cwd env argv stdin out err)
    ~read ~write ~cwd:p.process_state.Process.proc_cwd ~env ~action:!action_hook ());
  shell_run=Shell.run;log_builtin=(fun p name status -> Log.info (fun m -> m "[%d] builtin %s exited %d" p.process_state.Process.proc_pid name status));async=Lwt.async
}
let spawn_program p ~cwd ~env argv ~stdin ~out ~err =
  Program_runtime.perform program_effects (Program.spawn_program p cwd env argv stdin out err)

let run_program ~cwd ~env argv =
  Program_runtime.run_program_native program_effects cwd env argv (fun () -> Lwt.return "")

(* Run a dummy-shell builtin as the body of process [p]. *)
let run_builtin p name argv env = Program_runtime.run_builtin_native program_effects p 0 name argv env

let exec_effects = {
  Exec_runtime.NativeBindings.search=exec_search_effects;
  sp_register=Guest.r_sp; pc_register=Guest.r_pc; pstate_register=Guest.r_pstate; tls_register=Guest.r_tpidr;
  parent=(fun th -> th.proc); builtin=builtin_of_node;
  threads=(fun p -> p.process_state.Process.proc_threads); same_thread=(==);
  alive=(fun th value -> th.alive <- value);
  assign_threads=(fun p threads -> p.process_state <- Process.with_threads p.process_state threads);
  close=close_cloexec;
  text=(fun p Exec.Exec_exe value -> p.process_state <- Process.with_exe p.process_state value);
  texts=(fun p field value -> p.process_state <- (match field with
    | Exec.Exec_cmdline -> Process.with_cmdline p.process_state value
    | Exec.Exec_env -> Process.with_env p.process_state value));
  word=(fun p field value -> p.process_state <- (match field with
    | Exec.Exec_sigreturn -> Process.with_sigreturn_pc p.process_state value
    | Exec.Exec_brk_low -> Process.with_brk_lo p.process_state value
    | Exec.Exec_brk -> Process.with_brk p.process_state value
    | Exec.Exec_brk_high -> Process.with_brk_hi p.process_state value));
  brk_read=(fun p -> p.process_state.Process.proc_brk_lo);
  release=release_vfork; run_builtin;
  classify=(function Elf.Bad message -> Exec.Exec_bad_error message | Vfs.Err errno -> Exec.Exec_fs_error errno
    | error -> Exec.Exec_unknown_error error);
  head=Elf.head;
  clear_maps=(fun p -> p.process_state <- Process.with_maps p.process_state []);
  leave_fixed; drop_space;
  without_translation=(fun body -> Guest.with_space None body);
  load=(fun p node -> Elf.load ~claim:(claim_fixed p) ~resolve:(fun path -> Vfs.lookup ~cwd:"/" path) node);
  image=(fun img -> {Exec.exec_maps=img.Elf.maps; exec_fixed=List.map (fun (address,length,_) -> address,length) img.Elf.fixed;
    exec_break=img.Elf.brk; exec_entry=img.Elf.entry});
  add_map; file_maps=(fun p maps -> p.process_state <- Process.with_fmaps p.process_state maps);
  stack=(fun img argv env full -> Elf.setup_stack img ~argv ~envp:env ~execfn:full);
  allocate=Mem.alloc; bad=(fun message -> Elf.Bad message); poke=Guest.poke; sync=Guest.sync_icache;
  register=set_reg; warn=(fun full message -> Log.warn (fun f -> f "execve %s: %s" full message))
}
let do_execve th path argv env = Exec_runtime.execute exec_effects th path argv env

(* ---------------- clone ---------------- *)

let clone_effects = {
  Clone.parent=(fun t -> t.proc); copy_context=(fun t -> Guest.ctx_copy t.ctx); register=Guest.set;
  new_thread=(fun p tid context -> new_thread ?tid p context);
  copy_mask=(fun source target -> target.sigmask <- source.sigmask);
  copy_altstack=(fun source target -> target.altstack <- source.altstack);
  thread_id=(fun t -> t.tid); process_id=(fun p -> p.process_state.Process.proc_pid);
  write32=Guest.set_u32; clear_tid=(fun t address -> t.clear_tid <- address);
  spawn=(fun t -> !spawn_thread_ref t); allocate_process=(fun parent -> new_proc ~parent ());
  inherit_field=(fun source target -> function
    | Clone.Inherit_exe -> target.process_state <- Process.with_exe target.process_state source.process_state.Process.proc_exe
    | Clone.Inherit_cmdline -> target.process_state <- Process.with_cmdline target.process_state source.process_state.Process.proc_cmdline
    | Clone.Inherit_env -> target.process_state <- Process.with_env target.process_state source.process_state.Process.proc_env
    | Clone.Inherit_umask -> target.process_state <- Process.with_umask target.process_state source.process_state.Process.proc_umask
    | Clone.Inherit_brk_low -> target.process_state <- Process.with_brk_lo target.process_state source.process_state.Process.proc_brk_lo
    | Clone.Inherit_brk -> target.process_state <- Process.with_brk target.process_state source.process_state.Process.proc_brk
    | Clone.Inherit_brk_high -> target.process_state <- Process.with_brk_hi target.process_state source.process_state.Process.proc_brk_hi);
  descriptors=(fun source target -> Hashtbl.iter (fun n f -> Descriptor_runtime.perform (fd_effects target) (Descriptor.copy_entry n f)) source.process_state.Process.proc_fds);
  cow_state=(fun p -> let high=p.process_state.Process.proc_hvm in
    let low,upper,borrowed=match high with None -> 0,0,false | Some h ->
      let lo,hi=h.high_state.Memory.space_cow in lo,hi,Option.is_some h.high_state.Memory.space_parent_pages in
    {Clone.clone_has_high=Option.is_some high; clone_translation=Option.map (fun g -> g.Guest.lo,g.Guest.hi) p.process_state.Process.proc_gspace;
      clone_space=p.process_state.Process.proc_space; clone_cow_low=low; clone_cow_high=upper; clone_borrowed_pages=borrowed});
  make_cow=(fun parent child -> make_cow_child ~parent child);
  stack_pointer=(fun t index -> Guest.get t.ctx index); maps=(fun p -> p.process_state.Process.proc_maps); peek=Guest.peek;
  waiter=Lwt.wait; store_waiter=(fun p waiter -> p.process_state <- Process.with_vfork_waiter p.process_state (Some waiter));
  await=(fun promise -> promise); poke=Guest.poke
}
let do_clone th flags newsp ptid tls ctid =
  Clone.perform clone_effects (Clone.begin_clone Guest.r_sp Guest.r_tpidr th flags newsp ptid tls ctid)

(* ---------------- epoll / poll ---------------- *)

module Events = Kernel_events
module Events_runtime = Events.NativeBindings
let events_effects ?(arg=(fun _ -> assert false)) ?(wait=(fun _ _ -> assert false)) () = {
  Events_runtime.arg;fd=(fun p number -> Option.map (fun f -> f.obj) (get_fd p number));
  view=(fun object_ -> let kind=object_.k in match kind with Epoll table -> Events.Object_epoll table | Timer _ -> Events.Object_timer kind | _ -> Events.Object_other);
  table=(fun capacity -> Hashtbl.create capacity);
  resource=(function Events.Resource_event (count,semaphore,generation) -> Event {cnt=count;sema=semaphore;egen=generation}
    | Events.Resource_timer (next,interval,ticks) -> Timer {next;interval;ticks} | Events.Resource_epoll table -> Epoll table);
  make=(fun flags kind -> mkobj ~fl:flags kind);install=(fun p object_ cloexec -> install_fd ~cloexec p object_);
  timespec=ts_ns;clock=mono_ns;zero=(fun address size -> Guest.memset address 0 size);notify;
  timer_get=(fun kind field -> match kind with Timer timer -> (match field with Events.Timer_next -> timer.next | Events.Timer_interval -> timer.interval | Events.Timer_ticks -> timer.ticks) | _ -> assert false);
  timer_set=(fun kind field value -> match kind with Timer timer -> (match field with Events.Timer_next -> timer.next <- value | Events.Timer_interval -> timer.interval <- value | Events.Timer_ticks -> timer.ticks <- value) | _ -> assert false);
  member=Hashtbl.mem;find=Hashtbl.find_opt;remove=Hashtbl.remove;insert=Hashtbl.replace;
  entry=(fun ev data eobj last lastgen -> {ev;data;eobj;last;lastgen});entry_object=(fun entry -> entry.eobj);
  entry_get=(fun entry -> function Events.Entry_mask -> entry.ev | Events.Entry_data -> entry.data | Events.Entry_last -> entry.last | Events.Entry_generation -> entry.lastgen);
  entry_set=(fun entry field value -> match field with Events.Entry_mask -> entry.ev <- value | Events.Entry_data -> entry.data <- value | Events.Entry_last -> entry.last <- value | Events.Entry_generation -> entry.lastgen <- value);
  generation=gen_of;ready=ready_mask;report=epi_events;
  read32=Guest.get_u32;read64=Guest.get_u64;write32=Guest.set_u32;write64=Guest.set_u64;
  counter=ref;counter_get=(fun counter -> !counter);counter_set=(fun counter value -> counter:=value);
  iter=(fun table body -> Hashtbl.iter (fun _ entry -> body entry) table);
  filter=(fun table keep -> Hashtbl.filter_map_inplace (fun _ entry -> if keep entry then Some entry else None) table);
  objects=(fun table -> Hashtbl.fold (fun _ entry objects -> entry.eobj::objects) table []);refs=(fun object_ -> object_.refs);
  read_i32=Guest.get_i32;write16=Guest.set_u16;indices=(fun count -> List.init count Fun.id);poll=poll_obj;
  wait;sleep=sleep_ns
}

(* ---------------- signals ----------------

   Synchronous signals (SIGILL from an undefined instruction, SIGSEGV from a
   data abort, ...) and queued asynchronous ones are delivered the Linux/arm64
   way: an rt_sigframe (siginfo + ucontext with the general and FP/SIMD
   registers) is built on the guest stack, or on its sigaltstack with
   SA_ONSTACK, and the thread resumes in the handler with lr = sa_restorer.
   rt_sigreturn restores the frame.  OpenSSL-style CPU probing (execute an
   instruction, catch SIGILL, siglongjmp) and Rust's stack-overflow handler
   depend on this. *)

let signal_state th =
  let sp, flags, size = th.altstack in
  { Signal.context_address = th.ctx; current_mask = th.sigmask; alternate_sp = sp;
    alternate_flags = flags; alternate_size = size; return_pc = (th.proc).process_state.Process.proc_sigreturn_pc }

let signal_effects th =
  { Signal.context = th.ctx;
    lookup = (fun number -> Hashtbl.find_opt (th.proc).process_state.Process.proc_sigact number);
    set_mask = (fun value -> th.sigmask <- value);
    reset = (fun number -> Hashtbl.remove (th.proc).process_state.Process.proc_sigact number);
    set_pending = (fun numbers -> th.pending <- numbers);
    exit = (fun status -> proc_exit th.proc status) }

let deliver th signo ~code ~addr =
  Signal.perform signal_memory (signal_effects th) (Signal.deliver (signal_state th) signo code addr)

let sigreturn th = Signal.perform signal_memory (signal_effects th) (Signal.sigreturn (signal_state th))

let deliver_pending th =
  Signal.perform signal_memory (signal_effects th) (Signal.deliver_pending (signal_state th) th.pending)

(* sockaddr_in / sockaddr_in6 (v4-mapped) <-> dotted quad *)
let read_sockaddr address = Socket_memory.perform (Socket.read_sockaddr string_of_int address)

let write_sockaddr domain address length_pointer ip port =
  Socket_memory.perform (Socket.write_sockaddr domain address length_pointer ip port)

module Network = Kernel_network
module Network_runtime = Kernel_network
let network_native = {Network.data_length=String.length;data_byte=(fun text offset -> Char.code text.[offset]);data_slice=String.sub}
let network_effects th arg = {
  Network_runtime.NativeBindings.arg; pid=(fun p -> p.process_state.Process.proc_pid);
  pipe=(fun capacity readers writers generation -> {pbuf=Buffer.create capacity;readers;writers;pgen=generation});
  pair=(fun flags creator rx tx -> mkobj ~fl:flags (Sockpair {rx;tx;creator_pid=creator}));
  socket=(fun capacity initial -> {
    domain=initial.Network.socket_domain; stype=initial.Network.socket_type; flow=initial.Network.socket_flow;
    connecting=initial.Network.socket_connecting; rx=Buffer.create capacity; eof=initial.Network.socket_eof;
    serr=initial.Network.socket_error; lport=initial.Network.socket_port; peer=initial.Network.socket_peer;
    udpq=Queue.create (); wq=Lwt.return_unit; sgen=initial.Network.socket_generation});
  object_=(fun flags socket -> mkobj ~fl:flags (Sock socket));
  install=(fun p object_ cloexec -> install_fd ~cloexec p object_);
  write16=Guest.set_u16; write32=Guest.set_u32; read32=Guest.get_u32;
  fd=(fun p number -> Option.map (fun f -> f.obj) (get_fd p number));
  view=(fun o -> {Network.object_flags=o.fl;object_type=(match o.k with Sock k -> Network.Object_socket k | Sockpair _ -> Network.Object_pair | _ -> Network.Object_other)});
  state=(fun k -> {Network.socket_domain=k.domain;socket_type=k.stype;socket_flow=k.flow;socket_connecting=k.connecting;
    socket_eof=k.eof;socket_error=k.serr;socket_port=k.lport;socket_peer=k.peer;socket_generation=k.sgen});
  get=(fun k -> function Network.Socket_type -> k.stype | Network.Socket_domain -> k.domain
    | Network.Socket_connecting -> Bool.to_int k.connecting | Network.Socket_eof -> Bool.to_int k.eof
    | Network.Socket_error -> k.serr | Network.Socket_port -> k.lport | Network.Socket_generation -> k.sgen);
  set=(fun k field value -> match field with Network.Socket_connecting -> k.connecting <- value <> 0
    | Network.Socket_eof -> k.eof <- value <> 0 | Network.Socket_error -> k.serr <- value | Network.Socket_port -> k.lport <- value
    | Network.Socket_generation -> k.sgen <- value | Network.Socket_type | Network.Socket_domain -> assert false);
  peer=(fun k peer -> k.peer <- Some peer);
  read_address=read_sockaddr; write_address=write_sockaddr;
  stack=(fun () -> !Net.stack); local_ip=(fun net -> net.Net.local_ip ()); allowed=(fun ip port -> !Net.allowed ip port);
  denied=(fun p ip port -> Log.info (fun m -> m "[%d] connect to %s:%d denied by egress policy" p.process_state.Process.proc_pid ip port));
  trace=(fun () -> !trace);
  log_connect=(fun p ip port -> Log.info (fun m -> m "[%d] connect %s:%d" p.process_state.Process.proc_pid ip port));
  connect=(fun net ip port -> net.Net.connect ip port); async=Lwt.async;
  flow=(fun k flow -> k.flow <- Some flow); append=(fun k data -> Buffer.add_string k.rx data); read=(fun flow -> flow.Net.read ());
  notify;
  log_failed=(fun p ip port message -> Log.info (fun m -> m "[%d] connect %s:%d failed: %s" p.process_state.Process.proc_pid ip port message));
  peek=Guest.peek;read64=Guest.get_u64;write64=Guest.set_u64;
  queue_empty=(fun k -> Queue.is_empty k.udpq);
  queue_peek=(fun k -> let ip,port,data=Queue.peek k.udpq in (ip,port),data);
  queue_peek_opt=(fun k -> Option.map (fun (ip,port,data) -> (ip,port),data) (Queue.peek_opt k.udpq));
  builder=Buffer.create;builder_length=Buffer.length;builder_append=Buffer.add_string;
  builder_char=(fun builder byte -> Buffer.add_char builder (Char.chr byte));
  log_dns=(fun builder -> Log.info (fun m -> m "udp send: dns query %s" (Buffer.contents builder)));
  read_object=(fun object_ address size -> obj_read th object_ address size);
  write_object=(fun object_ data -> obj_write th object_ data);
  send=(fun k object_ data destination -> sock_send th k object_ data destination)
}

module Process_calls = Kernel_process_calls
module Process_calls_runtime = Kernel_process_calls.NativeBindings
let process_call_effects ~arg ~path = {
  Process_calls_runtime.selection={
    field=(fun p field -> match field with Process_calls.Process_pid -> p.process_state.Process.proc_pid
      | Process_calls.Process_ppid -> p.process_state.Process.proc_ppid | Process_calls.Process_pgid -> p.process_state.Process.proc_pgid);
    reaped=(fun p -> p.process_state.Process.proc_reaped);status=(fun p -> p.process_state.Process.proc_status);
    fold=(fun predicate -> Hashtbl.fold (fun _ p acc -> if predicate p then p::acc else acc) procs [])};
  reaping={pid=(fun p -> p.process_state.Process.proc_pid);status=(fun p -> p.process_state.Process.proc_status);
    mark=(fun p -> p.process_state <- Process.with_reaped p.process_state true);remove=(Hashtbl.remove procs);store=Guest.set_u32};
  initialization={log=(fun argv errno -> Log.err(fun m -> m "cannot execute %s: errno %d" (List.hd argv) errno));
    threads=(fun p -> p.process_state.Process.proc_threads);spawn=(fun th -> !spawn_thread_ref th);exited=init_exit};
  arg;path;array=Guest.cstring_array;lookup=(Hashtbl.find_opt procs);owner=(fun th -> th.proc);
  threads=(fun p -> p.process_state.Process.proc_threads);thread_exit;exit=proc_exit;
  clear_tid=(fun th address -> th.clear_tid <- address);tid=(fun th -> th.tid);store=Guest.set_u32;
  group=(fun p group -> p.process_state <- Process.with_pgid p.process_state group);
  session=(fun p -> p.process_state <- Process.create_session p.process_state);
  mask=(fun p value -> let state,previous=Process.set_umask p.process_state value in p.process_state <- state;previous);
  trace=(fun () -> !trace);log=(fun p path argv -> Log.info(fun m -> m "[%d] execve %s %s" p.process_state.Process.proc_pid path (String.concat " " argv)));
  exec=do_execve;wait=(fun th condition -> wait_until th condition);
  console=(fun tty -> console_tty := Some tty);new_process=(fun () -> new_proc ());init_pid=(fun pid -> init_pid := pid);
  cwd=(fun p cwd -> p.process_state <- Process.with_cwd p.process_state cwd);
  object_new=(function None -> mkobj Null | Some tty -> mkobj(Tty tty));install=(fun p obj -> ignore(install_fd p obj));
  context=Guest.ctx_new;thread=(fun p pid context -> new_thread ~tid:pid p context)
}

(* ---------------- the system call table ---------------- *)

module Signal_calls = Kernel_signal_calls
module Signal_calls_runtime = Kernel_signal_calls
let signal_call_effects arg = {
  Signal_calls_runtime.arg;process_member=(fun pid -> Hashtbl.mem procs pid);process_find=(fun pid -> Hashtbl.find_opt procs pid);same=(==);
  pid=(fun p -> p.process_state.Process.proc_pid);threads=(fun p -> p.process_state.Process.proc_threads);tid=(fun th -> th.tid);
  pending=(fun th -> th.pending);pending_set=(fun th values -> th.pending <- values);append_pending=List.append;filter_pending=List.filter;
  interrupt=(fun th -> th.interrupt);interrupt_call=(fun interrupt -> interrupt ());notify;exit=proc_exit;
  lookup=(fun p number -> Hashtbl.find_opt p.process_state.Process.proc_sigact number);
  replace=(fun p number bytes -> Hashtbl.replace p.process_state.Process.proc_sigact number bytes);
  peek=Guest.peek;poke=Guest.poke;clear_memory=(fun address length -> Guest.memset address 0 length);hi=(fun () -> !Mem.hi);
  read32=Guest.get_u32;read64=Guest.get_u64;write32=Guest.set_u32;write64=Guest.set_u64;
  mask=(fun th -> th.sigmask);mask_set=(fun th mask -> th.sigmask <- mask);stack=(fun th -> th.altstack);stack_set=(fun th pointer flags size -> th.altstack <- (pointer,flags,size));
  wait=(fun th -> wait_until th (fun () -> (None:unit option)));
  get=(fun th index -> Guest.get th.ctx index);set=(fun th index value -> Guest.set th.ctx index value);
  deliver=(fun th number code address -> deliver th number ~code ~addr:address);timespec=ts_ns;sleep=sleep_ns;sigreturn
}

let uname_buf a = apply_abi_writes (fun () -> 0) (Abi.uname_plan a)

let ret v = Lwt.return v
let nsys = Hashtbl.create 64

let futex_effects arg = {
  Kernel_wait.arg;read32=Guest.get_u32;timespec=ts_ns;futex_clock=mono_ns;
  realtime=(fun () -> int_of_float (real_s () *. 1e9));translate=Guest.tr;
  lookup=(fun address -> Hashtbl.find_opt futexes address);
  store=(fun address values -> Hashtbl.replace futexes address values);remove=(fun address -> Hashtbl.remove futexes address);
  set_interrupt=(fun th value -> th.interrupt <- value);deliverable;wake=futex_wake;
  new_wait=Lwt.wait;map_unit=Lwt.map;futex_sleep=sleep_ns;futex_pick=Lwt.pick;immediate=Lwt.return;map_result=Lwt.map;
  wake_later=Lwt.wakeup_later;same_thread=(==);
}

let system_effects th arg = {
  Kernel_system_adapter.arg;clock=mono_ns;realtime_ns=(fun () -> int_of_float (real_s () *. 1e9));real=real_s;
  seconds=int_of_float;micros=(fun t -> int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e6));
  timespec=ts_ns;write_ts;write64=Guest.set_u64;write32=Guest.set_u32;zero=Guest.memset;
  free=Mem.total_free;random=Mirage_crypto_rng.generate;poke=Guest.poke;uname=(fun address -> ignore (uname_buf address));
  wait=(fun deadline -> wait_until ~deadline th (fun () -> (None : unit option)));pause=Lwt.pause;
}

let syscall th nr : int Lwt.t =
  let p = th.proc in
  let a i = reg th i in
  let path_arg i =
    Kernel_envelope.path_arg {
      path_arg_read=a;cstring=Guest.cstring;trace=(fun () -> !trace);
      info=(fun s -> Log.info (fun m -> m "[%d/%d] sys %d path %S" (p).process_state.Process.proc_pid th.tid nr s));
      expand=(fun s -> filesystem_perform (Filesystem.expand_path filesystem_native p s (fun value -> Filesystem.Fs_done value)));
    } i
  in
  let filesystem action = Filesystem.native_syscall {filesystem_effects with arg=a; path_arg} action in
  let events action = Events.native_perform (events_effects ~arg:a ()) action in
  let event_wait action = Events.native_syscall (events_effects ~arg:a ~wait:(fun deadline condition -> wait_until ~deadline th condition) ()) action in
  let signal_calls action = Signal_calls_runtime.perform (signal_call_effects a) action in
  match Dispatch.classify Guest.high_base a nr with
  | Dispatch.Sys_return value -> ret value
  | Dispatch.Sys_openat -> filesystem (Filesystem.sys_openat filesystem_native p)
  | Dispatch.Sys_close -> ret (close_fd p (a 0))
  | Dispatch.Sys_read -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_read p)
  | Dispatch.Sys_write -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_write p)
  | Dispatch.Sys_vector_io write_mode -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_vector p write_mode)
  | Dispatch.Sys_positional_io read_mode -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_positional p read_mode)
  | Dispatch.Sys_seek -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.seek)
  | Dispatch.Sys_getdents -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_getdents p)
  | Dispatch.Sys_stat_at legacy_stat -> filesystem (Filesystem.sys_stat_at filesystem_native p legacy_stat)
  | Dispatch.Sys_stat -> filesystem (Filesystem.sys_stat filesystem_native p)
  | Dispatch.Sys_access_at -> filesystem (Filesystem.sys_access filesystem_native p)
  | Dispatch.Sys_readlink_at -> filesystem (Filesystem.sys_readlink filesystem_native p)
  | Dispatch.Sys_getcwd -> filesystem (Filesystem.sys_getcwd filesystem_native p)
  | Dispatch.Sys_chdir -> filesystem (Filesystem.sys_chdir p)
  | Dispatch.Sys_fchdir -> filesystem (Filesystem.sys_fchdir p)
  | Dispatch.Sys_mkdir_at -> filesystem (Filesystem.sys_mkdir p)
  | Dispatch.Sys_unlink_at -> filesystem (Filesystem.sys_unlink p)
  | Dispatch.Sys_rename_at -> filesystem (Filesystem.sys_rename p)
  | Dispatch.Sys_symlink_at -> filesystem (Filesystem.sys_symlink p)
  | Dispatch.Sys_link_at -> filesystem (Filesystem.sys_link p)
  | Dispatch.Sys_truncate -> filesystem (Filesystem.sys_truncate p)
  | Dispatch.Sys_statfs -> filesystem (Filesystem.sys_statfs ())
  | Dispatch.Sys_dup -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.duplicate)
  | Dispatch.Sys_dup3 -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.duplicate_to)
  | Dispatch.Sys_fcntl -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) (Descriptor.control pipe_cap))
  | Dispatch.Sys_pipe -> Sysio_runtime.perform (sysio_effects th a) (Sysio.sys_pipe p)
  | Dispatch.Sys_ioctl -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) (Descriptor.ioctl ()))
  | Dispatch.Sys_eventfd -> ret (events (Events.sys_eventfd p))
  | Dispatch.Sys_timer_create -> ret (events (Events.sys_timer_create p))
  | Dispatch.Sys_timer_set -> ret (events (Events.sys_timer_set p))
  | Dispatch.Sys_timer_get -> ret (events (Events.sys_timer_get ()))
  | Dispatch.Sys_memfd -> filesystem (Filesystem.sys_memfd p)
  | Dispatch.Sys_epoll_create -> ret (events (Events.sys_epoll_create p))
  | Dispatch.Sys_epoll_ctl -> ret (events (Events.sys_epoll_ctl p))
  | Dispatch.Sys_epoll_wait legacy_wait -> event_wait (Events.sys_epoll_wait p legacy_wait)
  | Dispatch.Sys_ppoll -> event_wait (Events.sys_ppoll p)
  | Dispatch.Sys_pselect -> event_wait (Events.sys_pselect ())
  (* --- memory --- *)
  | Dispatch.Sys_brk -> Mapping_runtime.perform (mapping_effects p) (Mapping.brk (mapping_state p) (a 0))
  | Dispatch.Sys_mmap ->
      Mapping_runtime.perform (mapping_effects p)
        (Mapping.mmap Guest.high_base Guest.high_top (a 0) (a 1) (a 2) (a 3) (s32 (a 4)) (a 5))
  | Dispatch.Sys_high_munmap ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.high_munmap (mapping_state p) (a 0) (a 1))
  | Dispatch.Sys_high_madvise ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.high_madvise (mapping_state p) (a 0) (a 1) (a 2))
  | Dispatch.Sys_munmap ->
      Kernel_small_adapter.unmap
        (fun () -> Kernel_small_adapter.flatten (fun step initial -> Hashtbl.fold step shared_maps initial) shared_ranges)
        a Mapping.munmap (fun () -> mapping_effects p) Mapping_runtime.perform
  | Dispatch.Sys_mremap ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.mremap (mapping_state p) (a 0) (a 1) (a 2) (a 3))
  | Dispatch.Sys_dontneed ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.dontneed (mapping_state p) (a 0) (a 1))
  | Dispatch.Sys_close_range -> ret (Descriptor_runtime.perform (fd_effects ~arg:a p) Descriptor.close_range)
  | Dispatch.Sys_flock -> ret (Kernel_small_adapter.flock a (get_fd p) ebadf)
  | Dispatch.Sys_sync_cache -> Guest.sync_icache (); ret 0
  | Dispatch.Sys_clone -> do_clone th (a 0) (a 1) (a 2) (a 3) (a 4)
  | Dispatch.Sys_execve -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_execve th p
  | Dispatch.Sys_exit -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_exit th p
  | Dispatch.Sys_exit_group -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_exit_group th p
  | Dispatch.Sys_wait4 -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_wait4 th p
  | Dispatch.Sys_set_tid_address -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_set_tid th p
  | Dispatch.Sys_getpid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getpid th p
  | Dispatch.Sys_getppid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getppid th p
  | Dispatch.Sys_gettid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_gettid th p
  | Dispatch.Sys_getresid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getresid th p
  | Dispatch.Sys_getgroups -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getgroups th p
  | Dispatch.Sys_setpgid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_setpgid th p
  | Dispatch.Sys_getpgid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_getpgid th p
  | Dispatch.Sys_setsid -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_setsid th p
  | Dispatch.Sys_umask -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_umask th p
  | Dispatch.Sys_prctl -> Process_calls.native_run (process_call_effects ~arg:a ~path:path_arg) Process_calls.Call_prctl th p
  | Dispatch.Sys_signal (is_tgkill, is_kill) -> signal_calls (Signal_calls.sys_signal p is_tgkill is_kill)
  | Dispatch.Sys_sigaction -> signal_calls (Signal_calls.sys_sigaction p)
  | Dispatch.Sys_invalid_sigprocmask -> signal_calls (Signal_calls.sys_invalid_sigprocmask Guest.high_base)
  | Dispatch.Sys_sigprocmask -> signal_calls (Signal_calls.sys_sigprocmask th)
  | Dispatch.Sys_sigaltstack -> signal_calls (Signal_calls.sys_sigaltstack th)
  | Dispatch.Sys_sigsuspend -> signal_calls (Signal_calls.sys_sigsuspend th)
  | Dispatch.Sys_sigpending -> signal_calls (Signal_calls.sys_sigpending ())
  | Dispatch.Sys_sigtimedwait -> signal_calls (Signal_calls.sys_sigtimedwait ())
  | Dispatch.Sys_sigreturn -> signal_calls (Signal_calls.sys_sigreturn th)
  (* --- time --- *)
  | Dispatch.Sys_clock_gettime -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.clock_gettime ())
  | Dispatch.Sys_clock_getres -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.clock_getres ())
  | Dispatch.Sys_gettimeofday -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.gettimeofday ())
  | Dispatch.Sys_nanosleep -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.nanosleep ())
  | Dispatch.Sys_clock_nanosleep -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.clock_nanosleep ())
  | Dispatch.Sys_yield -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.yield ())
  | Dispatch.Sys_affinity -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.affinity ())
  | Dispatch.Sys_futex -> Kernel_wait.futex (futex_effects a) th
  (* --- system info --- *)
  | Dispatch.Sys_uname -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.uname ())
  | Dispatch.Sys_getlimit legacy_limit -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.getlimit legacy_limit)
  | Dispatch.Sys_getusage -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.getusage ())
  | Dispatch.Sys_times -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.times ())
  | Dispatch.Sys_sysinfo -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.sysinfo ())
  | Dispatch.Sys_getrandom -> Kernel_system_adapter.run (system_effects th a) (Kernel_system.getrandom ())
  (* --- sockets: only AF_UNIX socketpair so far; see DESIGN.md --- *)
  | Dispatch.Sys_socketpair -> Network_runtime.perform (network_effects th a) (Network.sys_socketpair p)
  | Dispatch.Sys_socket -> Network_runtime.perform (network_effects th a) (Network.sys_socket p)
  | Dispatch.Sys_connect -> Network_runtime.perform (network_effects th a) (Network.sys_connect p)
  | Dispatch.Sys_bind -> Network_runtime.perform (network_effects th a) (Network.sys_bind p)
  | Dispatch.Sys_sockname local_name -> Network_runtime.perform (network_effects th a) (Network.sys_sockname p local_name)
  | Dispatch.Sys_getsockopt ->
      let effects = {
        Kernel_envelope.arg=a;lookup=get_fd p;
        inspect=(fun descriptor ~pair ~internet ~other -> match descriptor.obj.k with
          | Sockpair s -> pair s.creator_pid | Sock socket -> internet socket | _ -> other ());
        error=(fun socket -> socket.serr);kind=(fun socket -> socket.stype);
        pair=(fun creator -> Socket.Socket_pair creator);internet_view=(fun kind error -> Socket.Socket_internet (kind,error));
        missing=(fun () -> Socket.Socket_missing);other_view=(fun () -> Socket.Socket_other);
        noop=(function Kernel_envelope.Noop_missing -> (fun () -> ())
          | Kernel_envelope.Noop_other -> (fun () -> ()) | Kernel_envelope.Noop_pair -> (fun () -> ()));
        clear=(fun socket -> fun () -> socket.serr <- 0);
        perform=(fun view clear_error level option data length -> Socket_memory.perform ~clear_error (Socket.get_option view level option data length));
      } in
      ret (Kernel_envelope.getsockopt_with effects)
  | Dispatch.Sys_sendto -> Network_runtime.perform (network_effects th a) (Network.sys_sendto network_native p)
  | Dispatch.Sys_recvfrom -> Network_runtime.perform (network_effects th a) (Network.sys_recvfrom p)
  | Dispatch.Sys_message_io send_mode -> Network_runtime.perform (network_effects th a) (Network.sys_message_io p send_mode)
  | Dispatch.Sys_unknown ->
      ret (Kernel_envelope.unimplemented {
        mem=(fun () -> Hashtbl.mem nsys nr);replace=(fun () -> Hashtbl.replace nsys nr ());
        warn=(fun () -> Log.warn (fun m -> m "[%d] unimplemented syscall %d" (p).process_state.Process.proc_pid nr));
      } enosys)

(* ---------------- the thread loop ---------------- *)

let dump th =
  let r i = Guest.get th.ctx i in
  Log.err (fun m ->
      m "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" (th.proc).process_state.Process.proc_pid th.tid
        (r Guest.r_esr) (r Guest.r_far) (r Guest.r_pc) (r Guest.r_sp) (r 30) (r 0) (r 1) (r 2))

module Runtime = Kernel_runtime
let runtime_config = {Runtime.runtime_high_base=Guest.high_base;runtime_esr=Guest.r_esr;runtime_far=Guest.r_far;runtime_pc=Guest.r_pc}
let runtime_effects = {
  Runtime.alive=(fun th -> th.alive);pending=(fun th -> th.pending<>[]);deliver_pending;
  scope=(fun th body -> Guest.with_space th.proc.process_state.Process.proc_gspace body);
  enter=(fun th -> Guest.enter_space th.ctx th.proc.process_state.Process.proc_space);
  get=(fun th index -> Guest.get th.ctx index);set=(fun th index value -> Guest.set th.ctx index value);increment=(fun () -> incr syscalls);
  syscall;classify=(function Guest.Fault -> Runtime.Runtime_guest_fault | error -> Runtime.Runtime_other error);
  state=(fun promise -> match Lwt.state promise with Lwt.Return value -> Runtime.Runtime_return value | Lwt.Fail error -> Runtime.Runtime_failed error | Lwt.Sleep -> Runtime.Runtime_pending);
  pause=Lwt.pause;trace=(fun () -> !trace);
  log_error=(fun th nr error -> Log.err (fun m -> m "[%d] syscall %d raised %s" th.proc.process_state.Process.proc_pid nr (Printexc.to_string error)));
  log_result=(fun th nr result -> Log.info (fun m -> m "[%d/%d] sys %d(%#x, %#x, %#x) = %d" th.proc.process_state.Process.proc_pid th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2) result));
  log_block=(fun th nr -> Log.info (fun m -> m "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" th.proc.process_state.Process.proc_pid th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2)));
  log_signal=(fun th signo address -> Log.info (fun m -> m "[%d/%d] signal %d at pc=%#x addr=%#x" th.proc.process_state.Process.proc_pid th.tid signo (Guest.get th.ctx Guest.r_pc) address));dump;
  hvm=(fun th -> th.proc.process_state.Process.proc_hvm);cow=(fun high -> high.high_state.Memory.space_cow);
  has_page=(fun high address -> Hashtbl.mem high.high_state.Memory.space_pages address);page=(fun th address -> ignore (hvm_page th.proc address));
  mask=(fun th -> th.sigmask);deliver=(fun th signo code address -> deliver th signo ~code ~addr:address);
  pid=(fun th -> th.proc.process_state.Process.proc_pid);init_pid=(fun () -> !init_pid);
  console=(fun signo -> Guest.console_write (Printf.sprintf "\r\n[kykeon] guest killed by signal %d; see log above\r\n" signo));
  exit=(fun th status -> proc_exit th.proc status);async=Lwt.async
}
let run th = Runtime.run runtime_effects runtime_config th
let spawn_thread th = Runtime.spawn_thread runtime_effects runtime_config th
let () = spawn_thread_ref := spawn_thread
let () = do_execve_ref := do_execve

(* Start the first process: [argv.(0)] is resolved like execve does. *)
let start_init ~argv ~env ~cwd ~tty ~stdin_null =
  let effects = process_call_effects ~arg:(fun _ -> assert false) ~path:(fun _ -> assert false) in
  let initialization = {effects.Process_calls_runtime.initialization with spawn=spawn_thread} in
  Process_calls.native_start_init {effects with initialization} argv env cwd tty stdin_null
