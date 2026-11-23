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
module Process = Kernel_process
module Image = Kernel_image
module Image_runtime = Kernel_image_adapter.Make(struct
  exception Bad = Elf.Bad
  let raw_memmove = Guest.raw_memmove
  let space_new = Guest.space_new
  let space_free = Guest.space_free
end)
module Memory = Kernel_memory
module Memory_runtime = Kernel_memory_adapter.Make(Guest)
module Mapping = Kernel_mapping
module Mapping_runtime = Kernel_mapping_adapter.Make(Guest)
module Vector = Kernel_vector
module Vector_runtime = Kernel_vector_adapter.Make(Guest)
module Transport = Kernel_transport
module Transport_runtime = Kernel_transport_adapter
module Io = Kernel_io
module Io_runtime = Kernel_io_adapter.Make(Guest)
module Socket = Kernel_socket
module Socket_memory = Kernel_socket_adapter.Make(Guest)
module Signal = Kernel_signal
module Signal_memory = Kernel_signal_adapter.Make(Guest)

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
let sleep_ns n = Mirage_sleep.ns (Int64.of_int (max 0 n))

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
and hvm = {
  mutable resv : (int * int) list;
  pages : (int, int) Hashtbl.t; (* va page -> frame *)
  mutable chunks : (int * int) list;
  mutable cur : int;
  mutable cur_end : int;
  mutable spare : int list;
  mutable next_va : int;
  owner : int; (* pid that frees it *)
  cow : int * int; (* a fork child's copy-on-write range, or (0, 0) *)
  parent_pages : (int, int) Hashtbl.t option;
      (* a fork child's parent's high pages, copied on first touch *)
}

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

let alloc_fd ?(min = 0) p =
  let rec go i = if Hashtbl.mem (p).process_state.Process.proc_fds i then go (i + 1) else i in
  go min

let install_fd ?(cloexec = false) ?min p obj =
  let n = alloc_fd ?min p in
  Hashtbl.replace (p).process_state.Process.proc_fds n { obj; cloexec };
  n

let obj_open o =
  (match o.k with
  | PipeR p -> p.readers <- p.readers + 1
  | PipeW p -> p.writers <- p.writers + 1
  | Sockpair { rx; tx; _ } -> rx.readers <- rx.readers + 1; tx.writers <- tx.writers + 1
  | _ -> ());
  o.refs <- o.refs + 1

let obj_close o =
  o.refs <- o.refs - 1;
  (match o.k with
  | Sock ({ flow = Some f; _ } as k) when o.refs <= 0 ->
      k.flow <- None;
      Lwt.async (fun () -> Lwt.catch (fun () -> Lwt.bind k.wq f.close) (fun _ -> Lwt.return_unit))
  | PipeR p -> p.readers <- p.readers - 1
  | PipeW p -> p.writers <- p.writers - 1; p.pgen <- p.pgen + 1
  | Sockpair { rx; tx; _ } -> rx.readers <- rx.readers - 1; tx.writers <- tx.writers - 1; tx.pgen <- tx.pgen + 1
  | _ -> ());
  notify ()

let close_fd p n =
  match Hashtbl.find_opt (p).process_state.Process.proc_fds n with
  | None -> -ebadf
  | Some f ->
      Hashtbl.remove (p).process_state.Process.proc_fds n;
      obj_close f.obj;
      0

let pipe_cap = Policy.pipe_capacity

(* MAP_SHARED file mappings: the same (file, range) always maps to the same
   guest memory, so several mappers (SQLite's WAL index, one per connection)
   see each other's stores.  write(2) on the file is mirrored into them. *)
let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 8 (* ino -> (foff, len, addr) *)

let shared_ranges ino =
  List.map (fun (offset, size, address) -> ((offset, size), address))
    (Option.value ~default:[] (Hashtbl.find_opt shared_maps ino))

let shared_lookup ino off len = Policy.shared_lookup (shared_ranges ino) off len

let shared_mirror_write ino pos (data : string) =
  List.iter (fun ((address, offset), size) -> Guest.poke address (String.sub data offset size))
    (Policy.mirror_plan (shared_ranges ino) pos (String.length data))

(* readiness: (readable, writable, hangup) *)
let rec poll_obj o =
  let state = match o.k with
  | Reg _ | Dirh _ | Null | Zero | Rand -> Policy.Poll_always
  | Tty t -> Policy.Poll_tty (Tty.readable t)
  | PipeR p -> Policy.Poll_pipe_read (Buffer.length p.pbuf, p.writers)
  | PipeW p -> Policy.Poll_pipe_write (Buffer.length p.pbuf, p.readers)
  | Sockpair { rx; tx; _ } -> Policy.Poll_socketpair (Buffer.length rx.pbuf, rx.writers, Buffer.length tx.pbuf)
  | Event e -> Policy.Poll_event e.cnt
  | Timer t ->
      let ticks = t.ticks and deadline = t.next in
      let now = if Policy.timer_needs_clock ticks deadline then mono_ns () else 0 in
      Policy.Poll_timer (ticks, deadline, now)
  | Epoll h -> Policy.Poll_epoll (Hashtbl.fold (fun _ e acc -> acc || epi_events e <> 0) h false)
  | Sock k -> if k.stype = 2 then Policy.Poll_datagram (not (Queue.is_empty k.udpq))
      else Policy.Poll_stream (Buffer.length k.rx, k.eof, k.serr, k.flow <> None)
  in
  let ((readable, writable), hangup) = Policy.poll_state state in
  (readable, writable, hangup)

and ready_mask o ev =
  let r, w, h = poll_obj o in
  Policy.ready_mask r w h ev

(* Each wake source counts its events (a write to an eventfd or pipe, data
   on a socket, a key on the tty).  Linux's EPOLLET reports a new edge on
   every such event even when the fd was already readable; mio's waker writes
   to an eventfd it never drains, and depends on it. *)
and gen_of o =
  match o.k with
  | Event e -> e.egen
  | PipeR p -> p.pgen
  | Sockpair { rx; _ } -> rx.pgen
  | Sock k -> k.sgen
  | Tty t -> t.Tty.in_gen
  | _ -> 0

(* events to report now; for EPOLLET the bits that rose since the last
   report, plus readability again after a new event *)
and epi_events e =
  let current = ready_mask e.eobj e.ev in
  Policy.epoll_events e.ev current e.last (gen_of e.eobj) e.lastgen

(* earliest timer deadline among objects, to bound waits *)
let timer_deadline objs =
  List.fold_left (fun acc o -> match o.k with
    | Timer t -> Policy.timer_deadline_step acc t.next | _ -> acc) Policy.signed_max objs

let deliverable th = Policy.signals_deliverable th.sigmask th.pending

let rec wait_until ?(deadline = max_int) th cond =
  let rec perform = function
    | Policy.Wait_dead -> Lwt.return `Dead
    | Policy.Wait_result value -> Lwt.return (`Ok value)
    | Policy.Wait_interrupted -> Lwt.return `Intr
    | Policy.Wait_timeout -> Lwt.return `Timeout
    | Policy.Wait_condition continue -> perform (continue (cond ()))
    | Policy.Wait_signals continue -> perform (continue (deliverable th))
    | Policy.Wait_clock continue -> perform (continue (mono_ns ()))
    | Policy.Wait_pause delay ->
        let changed_wait = Lwt_condition.wait changed in
        let wake = match delay with None -> changed_wait | Some ns -> Lwt.pick [changed_wait; sleep_ns ns] in
        wake >>= fun () -> wait_until ~deadline th cond
  in
  perform (Policy.wait_step th.alive deadline)

let apply_abi_writes = Abi_memory.writes
let ts_ns = Abi_memory.timespec

let write_ts a ns = apply_abi_writes (fun () -> 0) (Abi.timespec_plan a ns)

(* ---------------- read / write on objects ---------------- *)

let tty_write t s = Tty.write t s

let io_source ~write o = match o.k with
  | Reg _ -> Io.Io_file
  | Dirh _ -> Io.Io_directory
  | Null -> Io.Io_null | Zero -> Io.Io_zero | Rand -> Io.Io_random
  | Tty t -> Io.Io_tty (if write then false else Tty.readable t)
  | PipeR p when not write -> Io.Io_pipe_read (Buffer.length p.pbuf, p.writers)
  | PipeW p when write -> Io.Io_pipe_write (Buffer.length p.pbuf, p.readers, p.pgen)
  | Sockpair {rx;tx;_} -> if write then Io.Io_pipe_write (Buffer.length tx.pbuf, tx.readers, tx.pgen)
      else Io.Io_pipe_read (Buffer.length rx.pbuf, rx.writers)
  | Event e -> Io.Io_event (e.cnt,e.sema,e.egen)
  | Timer t -> Io.Io_timer (t.ticks,t.next,t.interval)
  | Sock k -> if k.stype=2 then Io.Io_datagram (not (Queue.is_empty k.udpq))
      else Io.Io_stream (Buffer.length k.rx,k.serr,k.eof,k.flow<>None,k.connecting)
  | _ -> Io.Io_bad

let io_effects th o ~write ~send ~retry =
  let buffer () = match o.k with
    | PipeR p | PipeW p -> p.pbuf
    | Sockpair {rx;tx;_} -> (if write then tx else rx).pbuf
    | Sock k -> k.rx | _ -> assert false in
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
    wait = (fun deadline -> wait_until ~deadline th (fun () -> if Io.wait_ready (io_source ~write o) then Some () else None)
      >|= function `Ok () -> true | _ -> false);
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
    queue_write = (fun data complete -> match k.flow with None -> assert false | Some flow ->
      k.wq <- Lwt.bind k.wq (fun () -> flow.write data >|= fun result -> complete (Result.is_ok result)));
    enqueue = (fun ip port data -> Queue.add (ip,port,data) k.udpq);
    notify }

let rec obj_read th o address length : int Lwt.t =
  let source = io_source ~write:false o in
  Io_runtime.perform (io_effects th o ~write:false ~send:(fun _ -> assert false)
    ~retry:(fun () -> obj_read th o address length))
    (Io.read_object String.length source (o.fl land o_nonblock <> 0) address length)

let rec obj_write th o data : int Lwt.t =
  let source = io_source ~write:true o in
  Io_runtime.perform (io_effects th o ~write:true
    ~send:(fun data -> match o.k with Sock k -> sock_send th k o data None | _ -> assert false)
    ~retry:(fun () -> obj_write th o data))
    (Io.write_object String.length source (o.fl land o_nonblock <> 0) (o.fl land o_append <> 0) data)

and sock_send _ k _ data destination =
  let network = !Net.stack in
  let plan = Transport.send_plan k.stype k.serr k.connecting (k.flow <> None) k.eof
    (network <> None) k.peer destination data (String.length data) in
  Lwt.return (Transport_runtime.perform (transport_effects k network) plan)

(* ---------------- stat ---------------- *)

let dev_ino = ref 1_000_000

let stat_of_obj o =
  (* (mode, ino, size, mtime, rdev) *)
  match o.k with
  | Reg n | Dirh (n, _) -> (Vfs.s_ifmt n lor n.mode, n.ino, Vfs.size n, n.mtime, 0)
  | Tty _ -> (0o020620, 3, 0, 0., 0x8800)
  | Null | Zero | Rand -> (0o020666, 4, 0, 0., 0x103)
  | PipeR _ | PipeW _ -> (0o010600, 5, 0, 0., 0)
  | Sockpair _ | Sock _ -> (0o140777, 6, 0, 0., 0)
  | _ -> (0o600, 7, 0, 0., 0)

let stat_of_node (n : Vfs.node) =
  match n.kind with
  | Chr _ -> (0o020666, n.ino, 0, 0., 0x103)
  | _ -> (Vfs.s_ifmt n lor n.mode, n.ino, Vfs.size n, n.mtime, 0)

let write_stat a (mode, ino, size, mtime, rdev) =
  apply_abi_writes (fun () -> int_of_float mtime) (Abi.stat_plan a mode ino size rdev)

let write_statx a (mode, ino, size, mtime, rdev) =
  apply_abi_writes (fun () -> int_of_float mtime) (Abi.statx_plan a mode ino size rdev)

(* ---------------- paths ---------------- *)

let at_fdcwd = -100

(* Base directory for *at() calls. *)
let dir_of p dirfd path =
  if String.length path > 0 && path.[0] = '/' then Ok "/"
  else if s32 dirfd = at_fdcwd then Ok (p).process_state.Process.proc_cwd
  else
    match get_fd p (s32 dirfd) with
    | Some { obj = { k = Dirh _; opath; _ }; _ } -> Ok opath
    | Some { obj = { opath; _ }; _ } when opath <> "" -> Ok opath
    | Some _ -> Error (-enotdir)
    | None -> Error (-ebadf)

let proc_maps p =
  (* glibc's pthread_getattr_np finds the initial stack through /proc/self/maps.
     An empty file leaves Bun/JSC's thread stack bounds unset and it aborts.
     Merge overlap from the image/file maps and mmap bookkeeping, then report
     the permissions this personality actually enforces (mprotect is a no-op). *)
  let ranges =
    List.sort compare ((p).process_state.Process.proc_maps @ (p).process_state.Process.proc_fmaps)
    |> List.fold_left (fun acc (lo, len) ->
         if len <= 0 then acc else
         match acc with
         | (start, stop) :: rest when lo <= stop -> (start, max stop (lo + len)) :: rest
         | _ -> (lo, lo + len) :: acc) []
    |> List.rev
  in
  String.concat "" (List.map (fun (lo, hi) ->
    let stack = List.exists (fun t -> let sp = reg t Guest.r_sp in sp >= lo && sp < hi) (p).process_state.Process.proc_threads in
    Printf.sprintf "%012x-%012x rwxp 00000000 00:00 0%s\n" lo hi (if stack then " [stack]" else "")) ranges)

let proc_file p path =
  (* a few synthetic files *)
  match path with
  | "/proc/self/exe" | "/proc/thread-self/exe" -> None
  | "/proc/self/cmdline" -> Some (String.concat "" (List.map (fun a -> a ^ "\000") (p).process_state.Process.proc_cmdline))
  | "/proc/self/environ" -> Some (String.concat "" (List.map (fun a -> a ^ "\000") (p).process_state.Process.proc_env))
  | "/proc/self/stat" -> Some (Printf.sprintf "%d (%s) R %d %d %d 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 0 0 0\n" (p).process_state.Process.proc_pid (Filename.basename (p).process_state.Process.proc_exe) (p).process_state.Process.proc_ppid (p).process_state.Process.proc_pgid (p).process_state.Process.proc_pgid)
  | "/proc/cpuinfo" -> Some "processor\t: 0\nBogoMIPS\t: 48.00\nFeatures\t: fp asimd aes pmull sha1 sha2 crc32 atomics\nCPU implementer\t: 0x61\n\n"
  | "/proc/meminfo" -> Some "MemTotal:        3145728 kB\nMemFree:         2097152 kB\nMemAvailable:    2097152 kB\n"
  | "/proc/self/maps" -> Some (proc_maps p)
  | "/proc/self/mountinfo" | "/proc/mounts" -> Some ""
  | "/proc/sys/kernel/osrelease" -> Some "6.8.0-mirage\n"
  | "/proc/loadavg" -> Some "0.00 0.00 0.00 1/1 1\n"
  | _ -> None

let open_path p ~base path flags mode =
  let full = Vfs.normalize ~cwd:base path in
  let full =
    if String.length full >= 11 && String.sub full 0 11 = "/proc/self/" then full
    else
      (* /proc/<pid>/... -> /proc/self/... *)
      match String.split_on_char '/' full with
      | "" :: "proc" :: pid :: rest when int_of_string_opt pid <> None -> "/" ^ String.concat "/" ("proc" :: "self" :: rest)
      | _ -> full
  in
  match proc_file p full with
  | Some contents -> Ok (mkobj ~fl:flags ~path:full (Reg (Vfs.new_file contents)))
  | None -> (
      let follow = flags land o_nofollow = 0 in
      match Vfs.resolve ~follow ~cwd:"/" full with
      | n, canon -> (
          if flags land o_creat <> 0 && flags land o_excl <> 0 then Error (-eexist)
          else
            match n.kind with
            | Dir _ -> if flags land 3 <> 0 then Error (-eisdir) else Ok (mkobj ~fl:flags ~path:canon (Dirh (n, ref None)))
            | Chr "null" -> Ok (mkobj ~fl:flags (Null))
            | Chr "zero" -> Ok (mkobj ~fl:flags Zero)
            | Chr ("urandom" | "random") -> Ok (mkobj ~fl:flags Rand)
            | Chr "tty" -> (match !console_tty with Some t -> Ok (mkobj ~fl:flags (Tty t)) | None -> Error (-enoent))
            | Chr _ -> Ok (mkobj ~fl:flags Null)
            | Symlink _ -> Error (-40)
            | _ ->
                if flags land o_directory <> 0 then Error (-enotdir)
                else Ok (mkobj ~fl:flags ~path:canon (Reg n)))
      | exception Vfs.Err e when e = enoent && flags land o_creat <> 0 -> (
          match Vfs.parent ~cwd:"/" full with
          | dir, name ->
              let n = Vfs.new_file ~mode:(mode land 0o7777 land lnot (p).process_state.Process.proc_umask) "" in
              Vfs.add dir name n;
              Ok (mkobj ~fl:flags ~path:full (Reg n))
          | exception Vfs.Err e -> Error (-e))
      | exception Vfs.Err e -> Error (-e))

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

let in_resv h a = Policy.in_reservations a h.resv

let memory_effects = {
  Memory_runtime.allocate = (fun alignment length -> Mem.alloc ~align:alignment length);
  snapshot = (fun h -> {
    Memory.high_spare = h.spare; high_chunks = h.chunks; high_current = h.cur; high_end = h.cur_end;
    high_cow_low = fst h.cow; high_cow_high = snd h.cow;
    high_reservations = h.resv; high_parent = h.parent_pages <> None
  });
  current = (fun h value -> h.cur <- value); set_end = (fun h value -> h.cur_end <- value);
  spare = (fun h values -> h.spare <- values); chunks = (fun h values -> h.chunks <- values);
  lookup = (fun h page -> Hashtbl.find_opt h.pages page);
  parent_lookup = (fun h page -> match h.parent_pages with Some pages -> Hashtbl.find_opt pages page | None -> assert false);
  store_page = (fun h page frame -> Hashtbl.replace h.pages page frame);
  remove_page = (fun h page -> Hashtbl.remove h.pages page);
  count = (fun h -> Hashtbl.length h.pages);
  entries = (fun h -> Hashtbl.fold (fun page frame acc -> (page,frame)::acc) h.pages [])
}

let hvm_frame h = Memory_runtime.perform memory_effects (Memory.frame h (memory_effects.snapshot h) (fun value -> Memory.Memory_done value))

let hvm_page p address = Memory_runtime.perform memory_effects (Memory.page (p).process_state.Process.proc_hvm (p).process_state.Process.proc_space address)

let hvm_release h space address length = Memory_runtime.perform memory_effects (Memory.release h space address length)

let resv_remove h a len = h.resv <- Policy.remove_ranges a len h.resv

let ensure_hvm p =
  match (p).process_state.Process.proc_hvm with
  | Some h -> h
  | None ->
      if (p).process_state.Process.proc_space = 0 then begin
        let pgd = Guest.space_new 0 0 0 in
        if pgd = 0 then raise Guest.Fault;
        (let __kykeon_process_value = (pgd) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_space __kykeon_process_target.process_state __kykeon_process_value);
        (let __kykeon_process_value = (Some (pgd, 0, 0)) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value))
      end;
      let h = { resv = []; pages = Hashtbl.create 1024; chunks = []; cur = 0; cur_end = 0; spare = [];
                next_va = Guest.high_base; owner = (p).process_state.Process.proc_pid; cow = (0, 0); parent_pages = None } in
      (let __kykeon_process_value = (Some h) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_hvm __kykeon_process_target.process_state __kykeon_process_value);
      let lo, hi, delta = match (p).process_state.Process.proc_gspace with Some g -> (g.lo, g.hi, g.delta) | None -> (0, 0, 0) in
      (let __kykeon_process_value = (Some { Guest.lo; hi; delta; page = hvm_page p; cow_lo = 0; cow_hi = 0 }) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value);
      h

(* A fork child (clone without CLONE_VM): guest memory read-only in its page
   table, copied page by page on write, so that what it does before execve
   (musl's fork-child bookkeeping, pre_exec hooks, Rust setting `environ`
   to the child's envp) never reaches the parent, whose other threads keep
   running.  A parent with high memory (big reservations) lends its high
   pages too: the child copies each one when it first touches it. *)
let make_cow_child ~(parent : proc) p =
  let clo = Mem.lo and chi = !Mem.hi in
  let pgd = Guest.space_new_ro 0 0 0 clo chi in
  if pgd = 0 then false
  else begin
    (let __kykeon_process_value = (pgd) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_space __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = (Some (pgd, 0, 0)) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value));
    let resv, parent_pages, next_va =
      match (parent).process_state.Process.proc_hvm with Some ph -> (ph.resv, Some ph.pages, ph.next_va) | None -> ([], None, Guest.high_base)
    in
    let h = { resv; pages = Hashtbl.create 64; chunks = []; cur = 0; cur_end = 0; spare = [];
              next_va; owner = (p).process_state.Process.proc_pid; cow = (clo, chi); parent_pages } in
    (let __kykeon_process_value = (Some h) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_hvm __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = (Some { Guest.lo = 0; hi = 0; delta = 0; page = hvm_page p; cow_lo = clo; cow_hi = chi }) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value);
    true
  end

(* Decide where process [p]'s new fixed image goes (Elf.claim). *)
let image_segments segments = List.map (fun (address,length,writable) -> ((address,length),writable)) segments

let image_effects p = {
  Image_runtime.lookup = (fun inode -> Hashtbl.find_opt fixed_images inode);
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

let release_all p = Image_runtime.perform (image_effects p) (Image.release_all (p).process_state.Process.proc_maps)
let leave_fixed p = Image_runtime.perform (image_effects p) (Image.leave (p).process_state.Process.proc_fixed)
let drop_space p =
  let high = Option.map (fun h -> h.owner,h.chunks) (p).process_state.Process.proc_hvm in
  let owned = Option.map (fun (space,private_address,length) -> ((space,private_address),length)) (process_owned (p)) in
  Image_runtime.perform (image_effects p) (Image.drop_space (p).process_state.Process.proc_pid high owned)

let claim_fixed p ~ino segs =
  match Image_runtime.perform (image_effects p) (Image.claim ino (image_segments segs)) with
  | Image.Image_fresh -> `Fresh
  | Image.Image_shared false -> `Shared None
  | Image.Image_shared true -> `Shared (p).process_state.Process.proc_gspace
  | Image.Image_private -> `Private (p).process_state.Process.proc_gspace

let mapping_state p = {
  Mapping.map_ranges = (p).process_state.Process.proc_maps; file_ranges = (p).process_state.Process.proc_fmaps;
  break_lower = (p).process_state.Process.proc_brk_lo; break_current = (p).process_state.Process.proc_brk; break_upper = (p).process_state.Process.proc_brk_hi;
  has_high = (p).process_state.Process.proc_hvm <> None
}

let mapping_effects p =
  let high () = match (p).process_state.Process.proc_hvm with Some h -> h | None -> assert false in
  { Mapping_runtime.is_free = Mem.is_free;
    reserve = Mem.reserve_at; allocate = (fun length -> Mem.alloc length);
    file = (fun fd -> match get_fd p fd with Some {obj={k=Reg n;_};_} -> Some n | _ -> None);
    shared_lookup = (fun n offset length -> shared_lookup n.Vfs.ino offset length);
    record_shared = (fun n offset length address ->
      Hashtbl.replace shared_maps n.Vfs.ino ((offset,length,address)::Option.value ~default:[] (Hashtbl.find_opt shared_maps n.Vfs.ino)));
    read_file = Vfs.pread_guest;
    add = add_map p; remove = remove_range p;
    file_add = (fun address length -> (let __kykeon_process_value = ((address,length)::(p).process_state.Process.proc_fmaps) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_fmaps __kykeon_process_target.process_state __kykeon_process_value));
    ensure_high = (fun () -> let h=ensure_hvm p in h.next_va,h.resv);
    high_release = (fun address length -> hvm_release (high ()) (p).process_state.Process.proc_space address length);
    high_add = (fun address length -> let h=high () in h.resv <- (address,length)::h.resv);
    high_remove = (fun address length -> resv_remove (high ()) address length);
    high_next = (fun address -> (high ()).next_va <- address);
    high_log = (fun address stop -> if !trace then Log.info (fun m -> m "[%d] high reservation %#x-%#x" (p).process_state.Process.proc_pid address stop));
    set_break = (fun value -> (let __kykeon_process_value = (value) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk __kykeon_process_target.process_state __kykeon_process_value)); set_break_upper = (fun value -> (let __kykeon_process_value = (value) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk_hi __kykeon_process_target.process_state __kykeon_process_value))
  }

(* ---------------- process lifecycle ---------------- *)

let futexes : (int, (thread * unit Lwt.u) list) Hashtbl.t = Hashtbl.create 64

let futex_wake addr n =
  let addr = Guest.tr addr in
  match Hashtbl.find_opt futexes addr with
  | None -> 0
  | Some ws ->
      let rec go k = function
        | [] -> ([], k)
        | ws when k >= n -> (ws, k)
        | (_, u) :: r -> Lwt.wakeup_later u (); go (k + 1) r
      in
      let rest, woke = go 0 (List.rev ws) in
      if rest = [] then Hashtbl.remove futexes addr else Hashtbl.replace futexes addr (List.rev rest);
      woke

let thread_exit th =
  if th.alive then begin
    th.alive <- false;
    if th.clear_tid <> 0 then begin
      Guest.set_u32 th.clear_tid 0;
      ignore (futex_wake th.clear_tid max_int)
    end;
    (let __kykeon_process_value = (List.filter (fun t -> t != th) (th.proc).process_state.Process.proc_threads) in let __kykeon_process_target = (th.proc) in __kykeon_process_target.process_state <- Process.with_threads __kykeon_process_target.process_state __kykeon_process_value)
  end

let release_vfork p =
  match (p).process_state.Process.proc_vfork_waiter with
  | Some u -> (let __kykeon_process_value = (None) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_vfork_waiter __kykeon_process_target.process_state __kykeon_process_value); Lwt.wakeup_later u ()
  | None -> ()

let proc_exit p status =
  if (p).process_state.Process.proc_status = None then begin
    (* may run on behalf of another process (kill): use p's translation *)
    Guest.with_space (p).process_state.Process.proc_gspace (fun () -> List.iter thread_exit (p).process_state.Process.proc_threads);
    (let __kykeon_process_value = (Some status) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_status __kykeon_process_target.process_state __kykeon_process_value);
    Hashtbl.iter (fun _ f -> obj_close f.obj) (p).process_state.Process.proc_fds;
    Hashtbl.reset (p).process_state.Process.proc_fds;
    release_all p;
    leave_fixed p;
    drop_space p;
    release_vfork p;
    (* reparent children to init *)
    Hashtbl.iter (fun _ c -> if (c).process_state.Process.proc_ppid = (p).process_state.Process.proc_pid then (let __kykeon_process_value = (!init_pid) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_ppid __kykeon_process_target.process_state __kykeon_process_value)) procs;
    if (p).process_state.Process.proc_pid = !init_pid then Lwt.wakeup_later init_exit_u status;
    (* SIGCHLD to a parent that handles it (Bun and tokio reap children from
       their handlers); a thread that does not block it, woken if blocked *)
    (match Hashtbl.find_opt procs (p).process_state.Process.proc_ppid with
    | Some q when (q).process_state.Process.proc_status = None -> (
        let handler = match Hashtbl.find_opt (q).process_state.Process.proc_sigact 17 with Some s when String.length s >= 8 -> String.get_int64_le s 0 | _ -> 0L in
        if Int64.compare handler 1L > 0 then
          let open_ t = t.sigmask land (1 lsl 16) = 0 in
          match (match List.find_opt open_ (q).process_state.Process.proc_threads with Some t -> Some t | None -> List.nth_opt (q).process_state.Process.proc_threads 0) with
          | Some t ->
              if not (List.mem 17 t.pending) then t.pending <- t.pending @ [ 17 ];
              (match t.interrupt with Some f when open_ t -> f () | _ -> ())
          | None -> ())
    | _ -> ());
    notify ()
  end

let new_proc ?(parent : proc option) () =
  next_pid := Process.next_identifier !next_pid;
  let pid = !next_pid in
  let p = { process_state = Process.initial pid (Option.map (fun p -> p.process_state) parent)
    (Hashtbl.create 8) (Hashtbl.create 8) } in
  Hashtbl.replace procs pid p;
  p

let new_thread ?tid p ctx =
  let tid = match tid with Some t -> t | None -> next_pid := Process.next_identifier !next_pid; !next_pid in
  let th = { tid; proc = p; ctx; clear_tid = 0; alive = true; sigmask = 0; altstack = (0, 2, 0); pending = []; interrupt = None } in
  (let __kykeon_process_value = (th :: (p).process_state.Process.proc_threads) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_threads __kykeon_process_target.process_state __kykeon_process_value);
  th

(* ---------------- exec ---------------- *)

let close_cloexec p =
  Hashtbl.filter_map_inplace (fun _ f -> if f.cloexec then (obj_close f.obj; None) else Some f) (p).process_state.Process.proc_fds

let builtin_of_node (n : Vfs.node) = match n.kind with Builtin b -> Some b | _ -> None

(* Resolve an executable path (PATH lookup when no slash). *)
let find_exec p env path =
  if String.contains path '/' then Vfs.lookup ~cwd:(p).process_state.Process.proc_cwd path |> Option.map (fun n -> (n, Vfs.normalize ~cwd:(p).process_state.Process.proc_cwd path))
  else
    let pathvar =
      match List.find_opt (fun e -> String.length e > 5 && String.sub e 0 5 = "PATH=") env with
      | Some e -> String.sub e 5 (String.length e - 5)
      | None -> "/usr/local/bin:/usr/bin:/bin"
    in
    List.find_map
      (fun d -> let f = d ^ "/" ^ path in Vfs.lookup ~cwd:"/" f |> Option.map (fun n -> (n, f)))
      (String.split_on_char ':' pathvar)

let spawn_thread_ref : (thread -> unit) ref = ref (fun _ -> ())

let do_execve_ref : (thread -> string -> string list -> string list -> int Lwt.t) ref = ref (fun _ _ _ _ -> Lwt.return (-enosys))

(* The dummy shell's [spawn] hook for process [p]: run argv.(0), when it is
   an ELF in the guest's filesystem, as a child process of [p].  Its stdout
   and stderr are pipes drained into [out] and [err] as it writes; its stdin
   is the given input (then end of file) or, when the shell has none of its
   own to give, [p]'s fd 0, as a real shell's child inherits it.  The answer
   is its exit status, or None for a name that is not such a program. *)
let spawn_program p ~cwd ~env argv ~stdin ~out ~err =
  let envl = List.rev_map (fun (k, v) -> k ^ "=" ^ v) env in
  match argv with
  | [] -> Lwt.return_none
  | prog :: _ -> (
      let lookup = { process_state = Process.with_cwd p.process_state cwd } in
      match find_exec lookup envl prog with
      | Some ({ kind = File _; mode; _ } as node, full) when mode land 0o111 <> 0 ->
          Lwt.catch (fun () -> Elf.head node 4) (fun _ -> Lwt.return "") >>= fun head ->
          if head <> "\127ELF" then Lwt.return_none
          else begin
            let* input = match stdin with Some f -> f () >|= Option.some | None -> Lwt.return_none in
            let c = new_proc ~parent:p () in
            (* its own address space from the start, like init: the shell's
               process may still share its parent's (a vfork child) *)
            (let __kykeon_process_value = (0) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_space __kykeon_process_target.process_state __kykeon_process_value); (let __kykeon_process_value = (None) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_gspace __kykeon_process_target.process_state __kykeon_process_value); (let __kykeon_process_value = (None) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_hvm __kykeon_process_target.process_state __kykeon_process_value); (let __kykeon_process_value = (None) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_owned_space __kykeon_process_target.process_state (Option.map (fun (root,private_address,length) -> ((root,private_address),length)) __kykeon_process_value));
            (let __kykeon_process_value = (Vfs.normalize ~cwd:"/" cwd) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_cwd __kykeon_process_target.process_state __kykeon_process_value);
            (match input with
            | Some s ->
                let pp = { pbuf = Buffer.create (String.length s); readers = 1; writers = 0; pgen = 0 } in
                Buffer.add_string pp.pbuf s;
                ignore (install_fd c (mkobj ~fl:0 (PipeR pp)))
            | None -> (
                match get_fd p 0 with
                | Some f -> obj_open f.obj; ignore (install_fd c f.obj)
                | None -> ignore (install_fd c (mkobj Null))));
            let pipe () = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
            let po = pipe () and pe = pipe () in
            ignore (install_fd c (mkobj ~fl:o_wronly (PipeW po)));
            ignore (install_fd c (mkobj ~fl:o_wronly (PipeW pe)));
            let th = new_thread ~tid:(c).process_state.Process.proc_pid c (Guest.ctx_new ()) in
            if !trace then Log.info (fun m -> m "[%d] shell runs %s as [%d]" (p).process_state.Process.proc_pid (String.concat " " argv) (c).process_state.Process.proc_pid);
            let* r = !do_execve_ref th full argv envl in
            if r < 0 then begin
              proc_exit c ((126 land 0xff) lsl 8);
              (let __kykeon_process_value = (true) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_reaped __kykeon_process_target.process_state __kykeon_process_value);
              Hashtbl.remove procs (c).process_state.Process.proc_pid;
              err (Printf.sprintf "sh: %s: cannot execute (errno %d)\n" prog (-r)) >|= fun () -> Some 126
            end
            else begin
              if (c).process_state.Process.proc_threads <> [] then !spawn_thread_ref th;
              let rec drain pp sink =
                if Buffer.length pp.pbuf > 0 then begin
                  let s = Buffer.contents pp.pbuf in
                  Buffer.clear pp.pbuf;
                  notify ();
                  sink s >>= fun () -> drain pp sink
                end
                else if pp.writers <= 0 then Lwt.return_unit
                else Lwt_condition.wait changed >>= fun () -> drain pp sink
              in
              let rec exited () = match (c).process_state.Process.proc_status with Some st -> Lwt.return st | None -> Lwt_condition.wait changed >>= exited in
              let finish () =
                (* the shell gave up on it (timeout, an interrupted turn) *)
                if (c).process_state.Process.proc_status = None then proc_exit c 9;
                po.readers <- 0; pe.readers <- 0;
                (let __kykeon_process_value = (true) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_reaped __kykeon_process_target.process_state __kykeon_process_value);
                Hashtbl.remove procs (c).process_state.Process.proc_pid;
                notify ();
                Lwt.return_unit
              in
              Lwt.finalize
                (fun () ->
                  Lwt.both (Lwt.both (drain po out) (drain pe err)) (exited ()) >|= fun (_, st) ->
                  Some (if st land 0x7f = 0 then (st lsr 8) land 0xff else 128 + (st land 0x7f)))
                finish
            end
          end
      | _ -> Lwt.return_none)

(* Run a guest program to completion from the unikernel itself (setup at
   boot), with no input: its exit status, stdout and stderr. *)
let run_program ~cwd ~env argv =
  let p = new_proc () in
  (let __kykeon_process_value = (cwd) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cwd __kykeon_process_target.process_state __kykeon_process_value);
  let o = Buffer.create 256 and e = Buffer.create 256 in
  let add b s = Buffer.add_string b s; Lwt.return_unit in
  let envl = List.filter_map (fun x -> match String.index_opt x '=' with Some i -> Some (String.sub x 0 i, String.sub x (i + 1) (String.length x - i - 1)) | None -> None) env in
  Lwt.finalize
    (fun () -> spawn_program p ~cwd ~env:(List.rev envl) argv ~stdin:(Some (fun () -> Lwt.return "")) ~out:(add o) ~err:(add e))
    (fun () -> (let __kykeon_process_value = (Some 0) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_status __kykeon_process_target.process_state __kykeon_process_value); (let __kykeon_process_value = (true) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_reaped __kykeon_process_target.process_state __kykeon_process_value); Hashtbl.remove procs (p).process_state.Process.proc_pid; Lwt.return_unit)
  >|= fun rc -> (Option.value rc ~default:127, Buffer.contents o, Buffer.contents e)

(* Run a dummy-shell builtin as the body of process [p]. *)
let run_builtin p name argv env =
  let io_read fd maxb =
    match get_fd p fd with
    | None -> Lwt.return ""
    | Some f ->
        (* a scratch guest buffer is not needed: read from objects directly *)
        let rec go () =
          match f.obj.k with
          | PipeR pp | Sockpair { rx = pp; _ } ->
              if Buffer.length pp.pbuf > 0 then begin
                let n = min maxb (Buffer.length pp.pbuf) in
                let s = Buffer.sub pp.pbuf 0 n in
                let rest = Buffer.sub pp.pbuf n (Buffer.length pp.pbuf - n) in
                Buffer.clear pp.pbuf;
                Buffer.add_string pp.pbuf rest;
                notify ();
                Lwt.return s
              end
              else if pp.writers <= 0 then Lwt.return ""
              else Lwt_condition.wait changed >>= go
          | Tty t ->
              if Tty.readable t then Lwt.return (Tty.read t maxb) else Lwt_condition.wait changed >>= go
          | Reg n ->
              Vfs.read_string n >|= fun s ->
              let s = String.sub s (min f.obj.pos (String.length s)) (max 0 (String.length s - f.obj.pos)) in
              let s = String.sub s 0 (min maxb (String.length s)) in
              f.obj.pos <- f.obj.pos + String.length s;
              s
          | _ -> Lwt.return ""
        in
        go ()
  in
  let dummy = { tid = 0; proc = p; ctx = 0; clear_tid = 0; alive = true; sigmask = 0; altstack = (0, 2, 0); pending = []; interrupt = None } in
  let io_write fd s =
    match get_fd p fd with
    | None -> Lwt.return_unit
    | Some f ->
        let rec go s =
          if s = "" then Lwt.return_unit
          else
            obj_write dummy f.obj s >>= fun n ->
            if n <= 0 then Lwt.return_unit else go (String.sub s n (String.length s - n))
        in
        go s
  in
  let envl = List.filter_map (fun e -> match String.index_opt e '=' with Some i -> Some (String.sub e 0 i, String.sub e (i + 1) (String.length e - i - 1)) | None -> None) env in
  let io = Shell.make_io ~spawn:(spawn_program p) ~read:io_read ~write:io_write ~cwd:(p).process_state.Process.proc_cwd ~env:envl ~action:!action_hook () in
  Lwt.async (fun () ->
      Lwt.catch (fun () -> Shell.run io (name :: List.tl argv)) (fun _ -> Lwt.return 2) >|= fun rc ->
      if !trace then Log.info (fun m -> m "[%d] builtin %s exited %d" (p).process_state.Process.proc_pid name rc);
      proc_exit p ((rc land 0xff) lsl 8))

let rec do_execve th path argv env : int Lwt.t =
  let p = th.proc in
  match find_exec p env path with
  | None -> Lwt.return (-enoent)
  | Some (node, full) -> (
      match builtin_of_node node with
      | Some name ->
          (* the process becomes an OCaml builtin; its guest threads end *)
          List.iter (fun t -> t.alive <- false) (p).process_state.Process.proc_threads;
          (let __kykeon_process_value = ([]) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_threads __kykeon_process_target.process_state __kykeon_process_value);
          close_cloexec p;
          (let __kykeon_process_value = (full) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_exe __kykeon_process_target.process_state __kykeon_process_value);
          (let __kykeon_process_value = (argv) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cmdline __kykeon_process_target.process_state __kykeon_process_value);
          release_vfork p;
          run_builtin p name argv env;
          Lwt.return 0
      | None ->
          Lwt.catch
            (fun () ->
              (* #! scripts *)
              let* head = Elf.head node 256 in
              if String.length head > 2 && String.sub head 0 2 = "#!" then begin
                let line = match String.index_opt head '\n' with Some i -> String.sub head 2 (i - 2) | None -> String.sub head 2 (String.length head - 2) in
                let parts = List.filter (( <> ) "") (String.split_on_char ' ' (String.trim line)) in
                match parts with
                | interp :: iargs -> do_execve th interp ((interp :: iargs) @ (full :: List.tl argv)) env
                | [] -> Lwt.return (-8)
              end
              else begin
                (* a vfork child shares its parent's maps until exec; the
                   new image's maps are its own *)
                let old_maps = (p).process_state.Process.proc_maps in
                (let __kykeon_process_value = ([]) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_maps __kykeon_process_target.process_state __kykeon_process_value);
                leave_fixed p;
                drop_space p;
                (* from here on the process lives in its new image *)
                Guest.with_space None @@ fun () ->
                let* img = Elf.load ~claim:(claim_fixed p) ~resolve:(fun s -> Vfs.lookup ~cwd:"/" s) node in
                List.iter (fun (a, l) -> add_map p a l) img.maps;
                (* file-backed: MADV_DONTNEED must not zero these *)
                (let __kykeon_process_value = (img.maps @ List.map (fun (a, l, _) -> (a, l)) img.fixed) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_fmaps __kykeon_process_target.process_state __kykeon_process_value);
                let sp, (sb, sl) = Elf.setup_stack img ~argv ~envp:env ~execfn:full in
                add_map p sb sl;
                (* Linux/arm64 provides a signal return trampoline when libc
                   leaves SA_RESTORER unset. glibc relies on this; musl normally
                   supplies its own. Keep it in this image's owned mappings. *)
                let sr = match Mem.alloc 4096 with Some a -> a | None -> raise (Elf.Bad "out of memory for signal trampoline") in
                add_map p sr 4096;
                Guest.poke sr "\x68\x11\x80\xd2\x01\x00\x00\xd4"; (* mov x8,#139; svc #0 *)
                Guest.sync_icache ();
                (let __kykeon_process_value = (sr) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_sigreturn_pc __kykeon_process_target.process_state __kykeon_process_value);
                ignore old_maps;
                (* the calling thread becomes the only thread *)
                List.iter (fun t -> if t != th then t.alive <- false) (p).process_state.Process.proc_threads;
                (let __kykeon_process_value = ([ th ]) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_threads __kykeon_process_target.process_state __kykeon_process_value);
                close_cloexec p;
                (let __kykeon_process_value = (full) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_exe __kykeon_process_target.process_state __kykeon_process_value);
                (let __kykeon_process_value = (argv) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cmdline __kykeon_process_target.process_state __kykeon_process_value);
                (let __kykeon_process_value = (env) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_env __kykeon_process_target.process_state __kykeon_process_value);
                (let __kykeon_process_value = (Mem.round_up img.brk) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk_lo __kykeon_process_target.process_state __kykeon_process_value);
                (let __kykeon_process_value = ((p).process_state.Process.proc_brk_lo) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk __kykeon_process_target.process_state __kykeon_process_value);
                (let __kykeon_process_value = ((p).process_state.Process.proc_brk_lo) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk_hi __kykeon_process_target.process_state __kykeon_process_value);
                for i = 0 to 30 do set_reg th i 0 done;
                set_reg th Guest.r_sp sp;
                set_reg th Guest.r_pc img.entry;
                set_reg th Guest.r_pstate 0x3c4;
                set_reg th Guest.r_tpidr 0;
                release_vfork p;
                Lwt.return 0
              end)
            (function
              | Elf.Bad m -> Log.warn (fun f -> f "execve %s: %s" full m); Lwt.return (-8)
              | Vfs.Err e -> Lwt.return (-e)
              | e -> Lwt.fail e))

(* ---------------- clone ---------------- *)

let clone_vm = 0x100 and clone_files = 0x400 and clone_vfork = 0x4000 and clone_thread = 0x10000
and clone_settls = 0x80000 and clone_parent_settid = 0x100000
and clone_child_cleartid = 0x200000 and clone_child_settid = 0x1000000

let do_clone th flags newsp ptid tls ctid =
  let parent = th.proc in
  let ctx = Guest.ctx_copy th.ctx in
  Guest.set ctx 0 0;
  if newsp <> 0 then Guest.set ctx Guest.r_sp newsp;
  if flags land clone_settls <> 0 then Guest.set ctx Guest.r_tpidr tls;
  if flags land clone_thread <> 0 then begin
    let t = new_thread parent ctx in
    t.sigmask <- th.sigmask;
    if flags land clone_parent_settid <> 0 then Guest.set_u32 ptid t.tid;
    if flags land clone_child_settid <> 0 then Guest.set_u32 ctid t.tid;
    if flags land clone_child_cleartid <> 0 then t.clear_tid <- ctid;
    !spawn_thread_ref t;
    Lwt.return t.tid
  end
  else begin
    (* A new process in the same address space.  With CLONE_VM|CLONE_VFORK
       (posix_spawn) that is exactly right.  A plain fork is treated like
       vfork; see docs/DESIGN.md. *)
    let p = new_proc ~parent () in
    (let __kykeon_process_value = ((parent).process_state.Process.proc_exe) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_exe __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_cmdline) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cmdline __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_env) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_env __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_umask) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_umask __kykeon_process_target.process_state __kykeon_process_value);
    (let __kykeon_process_value = ((parent).process_state.Process.proc_brk_lo) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk_lo __kykeon_process_target.process_state __kykeon_process_value); (let __kykeon_process_value = ((parent).process_state.Process.proc_brk) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk __kykeon_process_target.process_state __kykeon_process_value); (let __kykeon_process_value = ((parent).process_state.Process.proc_brk_hi) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_brk_hi __kykeon_process_target.process_state __kykeon_process_value);
    Hashtbl.iter (fun n f -> obj_open f.obj; Hashtbl.replace (p).process_state.Process.proc_fds n { obj = f.obj; cloexec = f.cloexec }) (parent).process_state.Process.proc_fds;
    let t = new_thread ~tid:(p).process_state.Process.proc_pid p ctx in
    t.sigmask <- th.sigmask;
    if flags land clone_vm = 0 || flags land clone_vfork <> 0 then t.altstack <- th.altstack;
    if flags land clone_parent_settid <> 0 then Guest.set_u32 ptid (p).process_state.Process.proc_pid;
    if flags land clone_child_settid <> 0 then Guest.set_u32 ctid (p).process_state.Process.proc_pid;
    if flags land clone_child_cleartid <> 0 then t.clear_tid <- ctid;
    (* Without CLONE_VM the child would need its own copy of memory; we run it
       vfork-style and save/restore the parent's stack page range so that the
       child's writes to the shared stack do not corrupt the parent. *)
    let cow_ok =
      match ((parent).process_state.Process.proc_hvm, (parent).process_state.Process.proc_gspace) with
      | None, _ -> (parent).process_state.Process.proc_space = 0
      | Some ph, Some g -> g.Guest.lo = g.Guest.hi && ph.cow = (0, 0) && ph.parent_pages = None (* no private remap *)
      | Some _, None -> false
    in
    let cow = flags land clone_vm = 0 && cow_ok && make_cow_child ~parent p in
    let saved =
      if flags land clone_vm = 0 && not cow then begin
        let sp = Guest.get th.ctx Guest.r_sp in
        let stack = List.find_opt (fun (s, n) -> sp >= s && sp < s + n) (parent).process_state.Process.proc_maps in
        match stack with
        | Some (s, n) -> let lo = max s (sp - 4096) in Some (lo, Guest.peek lo (s + n - lo))
        | None -> None
      end
      else None
    in
    let waiter, u = Lwt.wait () in
    (let __kykeon_process_value = (Some u) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_vfork_waiter __kykeon_process_target.process_state __kykeon_process_value);
    !spawn_thread_ref t;
    if flags land (clone_vfork lor clone_vm) <> 0 || saved <> None then
      waiter >|= fun () ->
      (match saved with Some (lo, data) -> Guest.poke lo data | None -> ());
      (p).process_state.Process.proc_pid
    else Lwt.return (p).process_state.Process.proc_pid
  end

(* ---------------- epoll / poll ---------------- *)

let epoll_collect p h evaddr maxev =
  let n = ref 0 in
  Hashtbl.iter
    (fun _ e ->
      let now = ready_mask e.eobj e.ev in
      let report = epi_events e in
      (* falling bits re-arm the edge *)
      e.last <- e.last land now;
      if !n < maxev && report <> 0 then begin
        let a = evaddr + (!n * 16) in
        Guest.set_u32 a report;
        Guest.set_u64 (a + 8) e.data;
        incr n;
        e.last <- e.last lor report;
        e.lastgen <- gen_of e.eobj;
        if e.ev land (1 lsl 30) <> 0 then e.ev <- 0 (* EPOLLONESHOT *)
      end)
    h;
  !n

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
  { Signal_memory.context = th.ctx;
    lookup = (fun number -> Hashtbl.find_opt (th.proc).process_state.Process.proc_sigact number);
    set_mask = (fun value -> th.sigmask <- value);
    reset = (fun number -> Hashtbl.remove (th.proc).process_state.Process.proc_sigact number);
    set_pending = (fun numbers -> th.pending <- numbers);
    exit = (fun status -> proc_exit th.proc status) }

let deliver th signo ~code ~addr =
  Signal_memory.perform (signal_effects th) (Signal.deliver (signal_state th) signo code addr)

let sigreturn th = Signal_memory.perform (signal_effects th) (Signal.sigreturn (signal_state th))

let deliver_pending th =
  Signal_memory.perform (signal_effects th) (Signal.deliver_pending (signal_state th) th.pending)

(* sockaddr_in / sockaddr_in6 (v4-mapped) <-> dotted quad *)
let read_sockaddr address = Socket_memory.perform (Socket.read_sockaddr string_of_int address)

let write_sockaddr domain address length_pointer ip port =
  Socket_memory.perform (Socket.write_sockaddr domain address length_pointer ip port)

(* ---------------- the system call table ---------------- *)

let uname_buf a = apply_abi_writes (fun () -> 0) (Abi.uname_plan a)

let ret v = Lwt.return v
let nsys = Hashtbl.create 64

let syscall th nr : int Lwt.t =
  let p = th.proc in
  let a i = reg th i in
  let path_arg i =
    let s = Guest.cstring (a i) in
    if !trace then Log.info (fun m -> m "[%d/%d] sys %d path %S" (p).process_state.Process.proc_pid th.tid nr s);
    (* /proc/self/fd/N/REST (or /proc/PID/fd/N/REST) goes through the
       directory fd N names, as on Linux; Claude Code makes its temp dirs
       relative to an O_PATH fd this way.  A bare /proc/self/fd/N stays
       itself (readlinkat answers it). *)
    match String.split_on_char '/' s with
    | "" :: "proc" :: ("self" | "thread-self") :: "fd" :: n :: (_ :: _ as rest)
    | "" :: "proc" :: _ :: "fd" :: n :: (_ :: _ as rest) -> (
        match Option.bind (int_of_string_opt n) (get_fd p) with
        | Some { obj = { opath; _ }; _ } when opath <> "" -> opath ^ "/" ^ String.concat "/" rest
        | _ -> s)
    | _ -> s
  in
  match Dispatch.classify Guest.high_base a nr with
  | Dispatch.Sys_return value -> ret value
  | Dispatch.Sys_openat -> (
      let path = path_arg 1 and flags = u32 (a 2) and mode = a 3 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base -> (
          match open_path p ~base path flags mode with
          | Ok o ->
              (match o.k with
              | Reg n when flags land o_trunc <> 0 && flags land 3 <> 0 -> Vfs.truncate n 0
              | _ -> Lwt.return_unit)
              >|= fun () -> install_fd ~cloexec:(flags land o_cloexec <> 0) p o
          | Error e -> ret e))
  | Dispatch.Sys_close -> ret (close_fd p (a 0))
  | Dispatch.Sys_read -> (
      match get_fd p (a 0) with None -> ret (-ebadf) | Some f -> obj_read th f.obj (a 1) (a 2))
  | Dispatch.Sys_write -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          let data = Guest.peek (a 1) (a 2) in
          if !trace && a 0 = 2 then Log.info (fun m -> m "[%d] stderr: %S" (p).process_state.Process.proc_pid (String.sub data 0 (min 400 (String.length data))));
          obj_write th f.obj data)
  | Dispatch.Sys_vector_io write_mode -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          Vector_runtime.perform {
            Vector_runtime.read = (fun base length -> obj_read th f.obj base length);
            write = (fun data -> obj_write th f.obj data);
            entry = (fun _ -> assert false); set_position = (fun _ -> assert false)
          } (Vector.begin_vector write_mode (a 1) (a 2)))
  | Dispatch.Sys_positional_io read_mode -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Reg n; _ }; _ } ->
          if read_mode then Vfs.pread_guest n (a 3) (a 1) (a 2)
          else begin
            let data = Guest.peek (a 1) (a 2) in
            if Hashtbl.mem shared_maps n.ino then shared_mirror_write n.ino (a 3) data;
            Vfs.write_bytes n (a 3) (Bytes.of_string data) 0 (a 2)
          end
      | Some { obj = ({ k = (Null | Zero | Rand); _ } as o); _ } ->
          (* These Linux character devices accept positional I/O. Bun reads
             noninteractive stdin with pread even when fd 0 is /dev/null. *)
          if read_mode then obj_read th o (a 1) (a 2)
          else obj_write th o (Guest.peek (a 1) (a 2))
      | Some _ -> ret (-espipe)
      | None -> ret (-ebadf))
  | Dispatch.Sys_seek -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Reg n; _ } as o; _ } ->
          let base = match a 2 with 0 -> 0 | 1 -> o.pos | 2 -> Vfs.size n | _ -> -1 in
          if base < 0 then ret (-einval) else (o.pos <- base + a 1; ret o.pos)
      | Some { obj = { k = Dirh (_, snap); _ } as o; _ } -> o.pos <- a 1; if a 1 = 0 then snap := None; ret o.pos
      | Some { obj = { k = (Null | Zero | Rand); _ }; _ } -> ret 0
      | Some _ -> ret (-espipe)
      | None -> ret (-ebadf))
  | Dispatch.Sys_getdents -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Dirh (n, snap); _ } as o; _ } ->
          let ents =
            match !snap with
            | Some e -> e
            | None ->
                let h = Vfs.entries n in
                let e = Array.of_list ((".", n) :: ("..", n) :: List.sort compare (Hashtbl.fold (fun k v acc -> (k, v) :: acc) h [])) in
                snap := Some e;
                e
          in
          Vector_runtime.perform {
            Vector_runtime.read = (fun _ _ -> assert false); write = (fun _ -> assert false);
            entry = (fun position -> let name,node = ents.(position) in name,node.Vfs.ino,Vfs.dtype node);
            set_position = (fun position -> o.pos <- position)
          } (Vector.begin_directory (a 1) (a 2) (Array.length ents) o.pos)
      | Some _ -> ret (-enotdir)
      | None -> ret (-ebadf))
  | Dispatch.Sys_stat_at legacy_stat -> (
      let path = path_arg 1 in
      let flags = if legacy_stat then a 3 else a 2 in
      let out = if legacy_stat then a 2 else a 4 in
      let w = if legacy_stat then write_stat out else write_statx out in
      if path = "" && flags land 0x1000 <> 0 then
        match get_fd p (a 0) with Some f -> w (stat_of_obj f.obj); ret 0 | None -> ret (-ebadf)
      else
        match dir_of p (a 0) path with
        | Error e -> ret e
        | Ok base -> (
            let full = Vfs.normalize ~cwd:base path in
            match proc_file p full with
            | Some s -> w (0o100444, 99, String.length s, 0., 0); ret 0
            | None -> (
                match Vfs.resolve ~follow:(flags land 0x100 = 0) ~cwd:"/" full with
                | n, _ -> w (stat_of_node n); ret 0
                | exception Vfs.Err e -> ret (-e))))
  | Dispatch.Sys_stat -> (
      match get_fd p (a 0) with Some f -> write_stat (a 1) (stat_of_obj f.obj); ret 0 | None -> ret (-ebadf))
  | Dispatch.Sys_access_at -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base ->
          let full = Vfs.normalize ~cwd:base path in
          if proc_file p full <> None then ret 0
          else (match Vfs.resolve ~cwd:"/" full with _ -> ret 0 | exception Vfs.Err e -> ret (-e)))
  | Dispatch.Sys_readlink_at -> (
      let path = path_arg 1 in
      let reply s = let s = String.sub s 0 (min (String.length s) (a 3)) in Guest.poke (a 2) s; ret (String.length s) in
      match path with
      | "/proc/self/exe" | "/proc/thread-self/exe" -> reply (p).process_state.Process.proc_exe
      | _ when String.length path > 14 && String.sub path 0 14 = "/proc/self/fd/" -> (
          match int_of_string_opt (String.sub path 14 (String.length path - 14)) with
          | Some fd -> (match get_fd p fd with Some { obj = { opath; k; _ }; _ } -> reply (if opath <> "" then opath else match k with Tty _ -> "/dev/pts/0" | PipeR _ | PipeW _ -> "pipe:[1]" | _ -> "anon_inode:[x]") | None -> ret (-ebadf))
          | None -> ret (-enoent))
      | _ -> (
          match dir_of p (a 0) path with
          | Error e -> ret e
          | Ok base -> (
              match Vfs.resolve ~follow:false ~cwd:base path with
              | { kind = Symlink s; _ }, _ -> reply s
              | _ -> ret (-einval)
              | exception Vfs.Err e -> ret (-e))))
  | Dispatch.Sys_getcwd ->
      let s = (p).process_state.Process.proc_cwd ^ "\000" in
      if String.length s > a 1 then ret (-erange) else (Guest.poke (a 0) s; ret (String.length s))
  | Dispatch.Sys_chdir -> (
      match Vfs.resolve ~cwd:(p).process_state.Process.proc_cwd (path_arg 0) with
      | { kind = Dir _; _ }, canon -> (let __kykeon_process_value = (canon) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cwd __kykeon_process_target.process_state __kykeon_process_value); ret 0
      | _ -> ret (-enotdir)
      | exception Vfs.Err e -> ret (-e))
  | Dispatch.Sys_fchdir -> (
      match get_fd p (a 0) with Some { obj = { k = Dirh _; opath; _ }; _ } -> (let __kykeon_process_value = (opath) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cwd __kykeon_process_target.process_state __kykeon_process_value); ret 0 | _ -> ret (-enotdir))
  | Dispatch.Sys_mkdir_at -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base -> (
          match Vfs.lookup ~follow:false ~cwd:base path with
          | Some _ -> ret (-eexist)
          | None -> (
              match Vfs.parent ~cwd:base path with
              | dir, name -> let d = Vfs.mk (Dir (Hashtbl.create 8)) (a 2 land 0o7777) in d.mtime <- real_s (); Vfs.add dir name d; ret 0
              | exception Vfs.Err e -> ret (-e))))
  | Dispatch.Sys_unlink_at -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base -> (
          match Vfs.parent ~cwd:base path with
          | dir, name -> (
              let h = Vfs.entries dir in
              match Hashtbl.find_opt h name with
              | None -> ret (-enoent)
              | Some { kind = Dir d; _ } when a 2 land 0x200 = 0 -> ret (-eisdir)
              | Some { kind = Dir d; _ } when Hashtbl.length d > 0 -> ret (-enotempty)
              | Some _ -> Hashtbl.remove h name; ret 0)
          | exception Vfs.Err e -> ret (-e)))
  | Dispatch.Sys_rename_at -> (
      let op = path_arg 1 and np = path_arg 3 in
      match (dir_of p (a 0) op, dir_of p (a 2) np) with
      | Ok ob, Ok nb -> (
          match (Vfs.parent ~cwd:ob op, Vfs.parent ~cwd:nb np) with
          | (od, on), (nd, nn) -> (
              match Hashtbl.find_opt (Vfs.entries od) on with
              | None -> ret (-enoent)
              | Some n -> Hashtbl.remove (Vfs.entries od) on; Vfs.add nd nn n; ret 0)
          | exception Vfs.Err e -> ret (-e))
      | Error e, _ | _, Error e -> ret e)
  | Dispatch.Sys_symlink_at -> (
      let target = path_arg 0 and path = path_arg 2 in
      match dir_of p (a 1) path with
      | Error e -> ret e
      | Ok base -> (match Vfs.parent ~cwd:base path with dir, name -> Vfs.add dir name (Vfs.mk (Symlink target) 0o777); ret 0 | exception Vfs.Err e -> ret (-e)))
  | Dispatch.Sys_link_at -> (
      let op = path_arg 1 and np = path_arg 3 in
      match (dir_of p (a 0) op, dir_of p (a 2) np) with
      | Ok ob, Ok nb -> (
          match (Vfs.resolve ~cwd:ob op, Vfs.parent ~cwd:nb np) with
          | (n, _), (nd, nn) -> Vfs.add nd nn n; ret 0
          | exception Vfs.Err e -> ret (-e))
      | Error e, _ | _, Error e -> ret e)
  | Dispatch.Sys_truncate -> (
      match get_fd p (a 0) with Some { obj = { k = Reg n; _ }; _ } -> Vfs.truncate n (a 1) >|= fun () -> 0 | _ -> ret (-einval))
  | Dispatch.Sys_statfs ->
      let b = a 1 in
      Guest.memset b 0 120;
      Guest.set_u64 b 0x01021994;
      Guest.set_u64 (b + 8) 4096;
      Guest.set_u64 (b + 16) 1_000_000;
      Guest.set_u64 (b + 24) 500_000;
      Guest.set_u64 (b + 32) 500_000;
      ret 0
  | Dispatch.Sys_dup -> (
      match get_fd p (a 0) with Some f -> obj_open f.obj; ret (install_fd p f.obj) | None -> ret (-ebadf))
  | Dispatch.Sys_dup3 -> (
      let o = a 0 and n = a 1 in
      if o = n then ret (-einval)
      else
        match get_fd p o with
        | None -> ret (-ebadf)
        | Some f ->
            ignore (close_fd p n);
            obj_open f.obj;
            Hashtbl.replace (p).process_state.Process.proc_fds n { obj = f.obj; cloexec = a 2 land o_cloexec <> 0 };
            ret n)
  | Dispatch.Sys_fcntl -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f -> (
          match a 1 with
          | 0 | 1030 -> obj_open f.obj; ret (install_fd ~cloexec:(a 1 = 1030) ~min:(a 2) p f.obj)
          | 1 -> ret (if f.cloexec then 1 else 0)
          | 2 -> f.cloexec <- a 2 land 1 <> 0; ret 0
          | 3 -> ret f.obj.fl
          | 4 -> f.obj.fl <- (f.obj.fl land lnot (o_nonblock lor o_append)) lor (a 2 land (o_nonblock lor o_append)); ret 0
          | 5 | 36 (* F_GETLK / F_OFD_GETLK: nobody else holds a lock *) -> Guest.set_u16 (a 2) 2 (* F_UNLCK *); ret 0
          | 6 | 7 | 37 | 38 -> ret 0 (* locks always succeed: one kernel, one agent *)
          | 1031 | 1032 -> ret pipe_cap
          | _ -> ret (-einval)))
  | Dispatch.Sys_pipe ->
      let pp = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
      let ce = a 1 land o_cloexec <> 0 and nb = a 1 land o_nonblock in
      let r = install_fd ~cloexec:ce p (mkobj ~fl:nb (PipeR pp)) in
      let w = install_fd ~cloexec:ce p (mkobj ~fl:(o_wronly lor nb) (PipeW pp)) in
      Guest.set_u32 (a 0) r;
      Guest.set_u32 (a 0 + 4) w;
      ret 0
  | Dispatch.Sys_ioctl -> (
      let req = u32 (a 1) and arg = a 2 in
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f when req = 0x5451 || req = 0x5450 ->
          f.cloexec <- req = 0x5451; ret 0 (* FIOCLEX / FIONCLEX, including ttys *)
      | Some { obj = { k = Tty t; _ } as o; _ } -> (
          match req with
          | 0x5401 (* TCGETS *) -> Guest.poke_sub arg t.termios 0 36; ret 0
          | 0x5402 | 0x5403 | 0x5404 (* TCSETS* *) ->
              let b = Guest.peek arg 36 in
              Bytes.blit_string b 0 t.termios 0 36;
              ret 0
          | 0x802c542a (* TCGETS2: termios + c_ispeed/c_ospeed *) ->
              Guest.poke_sub arg t.termios 0 36; Guest.set_u32 (arg + 36) 38400; Guest.set_u32 (arg + 40) 38400; ret 0
          | 0x402c542b | 0x402c542c | 0x402c542d (* TCSETS2, TCSETSW2, TCSETSF2 *) ->
              Bytes.blit_string (Guest.peek arg 36) 0 t.termios 0 36; ret 0
          | 0x5413 (* TIOCGWINSZ *) ->
              Guest.set_u16 arg t.ws_rows; Guest.set_u16 (arg + 2) t.ws_cols;
              Guest.set_u16 (arg + 4) 0; Guest.set_u16 (arg + 6) 0; ret 0
          | 0x5414 (* TIOCSWINSZ *) -> Tty.resize t (Guest.get_u32 arg land 0xffff) (Guest.get_u32 arg lsr 16); ret 0
          | 0x540f (* TIOCGPGRP *) -> Guest.set_u32 arg t.pgrp; ret 0
          | 0x5410 (* TIOCSPGRP *) -> t.pgrp <- Guest.get_u32 arg; ret 0
          | 0x5429 (* TIOCGSID *) -> Guest.set_u32 arg 1; ret 0
          | 0x541b (* FIONREAD *) -> Guest.set_u32 arg (Buffer.length t.input); ret 0
          | 0x540e | 0x5422 | 0x540b | 0x5409 (* TIOCSCTTY, TIOCNOTTY, TCFLSH, TCSBRK *) -> ret 0
          | 0x5421 (* FIONBIO *) -> o.fl <- (if Guest.get_u32 arg <> 0 then o.fl lor o_nonblock else o.fl land lnot o_nonblock); ret 0
          | 0x5430 (* TIOCGPTN *) -> ret (-enotty)
          | _ -> ret (-einval))
      | Some { obj; _ } -> (
          match req with
          | 0x541b -> (
              match obj.k with
              | PipeR pp -> Guest.set_u32 arg (Buffer.length pp.pbuf); ret 0
              | Sock k -> Guest.set_u32 arg (Buffer.length k.rx); ret 0
              | Reg n -> Guest.set_u32 arg (max 0 (Vfs.size n - obj.pos)); ret 0
              | _ -> Guest.set_u32 arg 0; ret 0)
          | 0x5421 -> obj.fl <- (if Guest.get_u32 arg <> 0 then obj.fl lor o_nonblock else obj.fl land lnot o_nonblock); ret 0
          | _ -> ret (-enotty)))
  | Dispatch.Sys_eventfd ->
      let fl = a 1 in
      ret (install_fd ~cloexec:(fl land o_cloexec <> 0) p (mkobj ~fl:(fl land o_nonblock) (Event { cnt = a 0; sema = fl land 1 <> 0; egen = 0 })))
  | Dispatch.Sys_timer_create ->
      ret (install_fd ~cloexec:(a 1 land o_cloexec <> 0) p (mkobj ~fl:(a 1 land o_nonblock) (Timer { next = 0; interval = 0; ticks = 0 })))
  | Dispatch.Sys_timer_set -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Timer t; _ }; _ } ->
          let its = a 2 in
          let interval = Option.value ~default:0 (ts_ns its) and value = Option.value ~default:0 (ts_ns (its + 16)) in
          if a 3 <> 0 then Guest.memset (a 3) 0 32;
          t.interval <- interval;
          t.ticks <- 0;
          t.next <- (if value = 0 then 0 else if a 1 land 1 <> 0 then value else mono_ns () + value);
          notify ();
          ret 0
      | _ -> ret (-einval))
  | Dispatch.Sys_timer_get -> Guest.memset (a 1) 0 32; ret 0
  | Dispatch.Sys_memfd ->
      let n = Vfs.new_file "" in
      ret (install_fd ~cloexec:(a 1 land 1 <> 0) p (mkobj ~path:("/memfd:" ^ path_arg 0) (Reg n)))
  | Dispatch.Sys_epoll_create -> ret (install_fd ~cloexec:(a 0 land o_cloexec <> 0) p (mkobj (Epoll (Hashtbl.create 8))))
  | Dispatch.Sys_epoll_ctl -> (
      match (get_fd p (a 0), get_fd p (a 2)) with
      | Some { obj = { k = Epoll h; _ }; _ }, Some target -> (
          let fd = a 2 and ev = a 3 in
          match a 1 with
          | 1 -> if Hashtbl.mem h fd then ret (-eexist) else (Hashtbl.replace h fd { ev = u32 (Guest.get_u32 ev); data = Guest.get_u64 (ev + 8); eobj = target.obj; last = 0; lastgen = gen_of target.obj }; notify (); ret 0)
          | 2 -> Hashtbl.remove h fd; ret 0
          | 3 -> (match Hashtbl.find_opt h fd with Some e -> e.ev <- u32 (Guest.get_u32 ev); e.data <- Guest.get_u64 (ev + 8); e.last <- 0; e.lastgen <- gen_of e.eobj - 1; notify (); ret 0 | None -> ret (-enoent))
          | _ -> ret (-einval))
      | Some { obj = { k = Epoll h; _ }; _ }, None -> if a 1 = 2 then (Hashtbl.remove h (a 2); ret 0) else ret (-ebadf)
      | _ -> ret (-ebadf))
  | Dispatch.Sys_epoll_wait legacy_wait -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Epoll h; _ }; _ } -> (
          let evaddr = a 1 and maxev = a 2 in
          let timeout_ns =
            if legacy_wait then (let t = s32 (a 3) in if t < 0 then None else Some (t * 1_000_000))
            else ts_ns (a 3)
          in
          (* drop entries whose fd was closed *)
          Hashtbl.filter_map_inplace (fun _ e -> if e.eobj.refs <= 0 then None else Some e) h;
          let objs = Hashtbl.fold (fun _ e acc -> e.eobj :: acc) h [] in
          let deadline = match timeout_ns with None -> max_int | Some t -> mono_ns () + t in
          let td = timer_deadline objs in
          let rec loop () =
            wait_until ~deadline:(min deadline td) th (fun () -> let n = epoll_collect p h evaddr maxev in if n > 0 then Some n else None) >>= function
            | `Ok n -> ret n
            | `Timeout -> if mono_ns () >= deadline then ret 0 else loop ()
            | `Dead | `Intr -> ret (-eintr)
          in
          match timeout_ns with Some 0 -> ret (epoll_collect p h evaddr maxev) | _ -> loop ())
      | _ -> ret (-ebadf))
  | Dispatch.Sys_ppoll -> (
      let fds = a 0 and nfds = a 1 in
      let timeout = ts_ns (a 2) in
      let scan () =
        let n = ref 0 in
        for i = 0 to nfds - 1 do
          let e = fds + (8 * i) in
          let fd = Guest.get_i32 e and events = Guest.get_u32 (e + 4) land 0xffff in
          let rev =
            if fd < 0 then 0
            else
              match get_fd p fd with
              | None -> 0x20
              | Some f ->
                  let r, w, hup = poll_obj f.obj in
                  (if r && events land 1 <> 0 then 1 else 0) lor (if w && events land 4 <> 0 then 4 else 0) lor if hup then 0x10 else 0
          in
          Guest.set_u16 (e + 6) rev;
          if rev <> 0 then incr n
        done;
        !n
      in
      let objs = List.filter_map (fun i -> match get_fd p (Guest.get_i32 (fds + (8 * i))) with Some f -> Some f.obj | None -> None) (List.init nfds Fun.id) in
      let deadline = match timeout with None -> max_int | Some t -> mono_ns () + t in
      let rec loop () =
        wait_until ~deadline:(min deadline (timer_deadline objs)) th (fun () -> let n = scan () in if n > 0 then Some n else None) >>= function
        | `Ok n -> ret n
        | `Timeout -> if mono_ns () >= deadline then ret 0 else loop ()
        | `Dead | `Intr -> ret (-eintr)
      in
      match timeout with Some 0 -> ret (scan ()) | _ -> loop ())
  | Dispatch.Sys_pselect -> (
      (* only used as a sleep in practice *)
      match ts_ns (a 4) with
      | Some t -> sleep_ns t >|= fun () -> 0
      | None -> ret (-enosys))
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
      let shared = Hashtbl.fold (fun ino _ acc -> List.rev_append (shared_ranges ino) acc) shared_maps [] in
      Mapping_runtime.perform (mapping_effects p) (Mapping.munmap shared (a 0) (a 1))
  | Dispatch.Sys_mremap ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.mremap (mapping_state p) (a 0) (a 1) (a 2) (a 3))
  | Dispatch.Sys_dontneed ->
      Mapping_runtime.perform (mapping_effects p) (Mapping.dontneed (mapping_state p) (a 0) (a 1))
  | Dispatch.Sys_close_range ->
      let lo = u32 (a 0) and hi = u32 (a 1) and cloexec = a 2 land 4 <> 0 in
      let fds = Hashtbl.fold (fun n _ acc -> if n >= lo && n <= hi then n :: acc else acc) (p).process_state.Process.proc_fds [] in
      List.iter (fun n -> if cloexec then (Hashtbl.find (p).process_state.Process.proc_fds n).cloexec <- true else ignore (close_fd p n)) fds;
      ret 0
  | Dispatch.Sys_flock -> ret (if get_fd p (a 0) = None then -ebadf else 0)
  | Dispatch.Sys_sync_cache -> Guest.sync_icache (); ret 0
  | Dispatch.Sys_clone -> do_clone th (a 0) (a 1) (a 2) (a 3) (a 4)
  | Dispatch.Sys_execve ->
      let path = path_arg 0 and argv = Guest.cstring_array (a 1) and env = Guest.cstring_array (a 2) in
      if !trace then Log.info (fun m -> m "[%d] execve %s %s" (p).process_state.Process.proc_pid path (String.concat " " argv));
      do_execve th path argv env >|= fun r -> if r = 0 then min_int else r
  | Dispatch.Sys_exit ->
      thread_exit th;
      if (th.proc).process_state.Process.proc_threads = [] then proc_exit th.proc ((a 0 land 0xff) lsl 8);
      ret min_int
  | Dispatch.Sys_exit_group -> proc_exit p ((a 0 land 0xff) lsl 8); ret min_int
  | Dispatch.Sys_wait4 -> (
      let want = s32 (a 0) and status = a 1 and opts = a 2 in
      let mine c = (c).process_state.Process.proc_ppid = (p).process_state.Process.proc_pid && not (c).process_state.Process.proc_reaped && (want = -1 || want = (c).process_state.Process.proc_pid || (want = 0 && (c).process_state.Process.proc_pgid = (p).process_state.Process.proc_pgid) || (want < -1 && (c).process_state.Process.proc_pgid = -want)) in
      let children () = Hashtbl.fold (fun _ c acc -> if mine c then c :: acc else acc) procs [] in
      if children () = [] then ret (-echild)
      else
        let find () = List.find_opt (fun c -> (c).process_state.Process.proc_status <> None) (children ()) in
        let reap c =
          (let __kykeon_process_value = (true) in let __kykeon_process_target = (c) in __kykeon_process_target.process_state <- Process.with_reaped __kykeon_process_target.process_state __kykeon_process_value);
          Hashtbl.remove procs (c).process_state.Process.proc_pid;
          if status <> 0 then Guest.set_u32 status (Option.get (c).process_state.Process.proc_status);
          (c).process_state.Process.proc_pid
        in
        match find () with
        | Some c -> ret (reap c)
        | None when opts land 1 <> 0 -> ret 0
        | None -> (
            wait_until th find >>= function `Ok c -> ret (reap c) | _ -> ret (-eintr)))
  | Dispatch.Sys_set_tid_address -> th.clear_tid <- a 0; ret th.tid
  | Dispatch.Sys_getpid -> ret (p).process_state.Process.proc_pid
  | Dispatch.Sys_getppid -> ret (p).process_state.Process.proc_ppid
  | Dispatch.Sys_gettid -> ret th.tid
  | Dispatch.Sys_getresid -> List.iter (fun i -> if a i <> 0 then Guest.set_u32 (a i) 1000) [ 0; 1; 2 ]; ret 0
  | Dispatch.Sys_getgroups -> if a 0 > 0 then Guest.set_u32 (a 1) 1000; ret 1
  | Dispatch.Sys_setpgid ->
      let pid = Process.select_pid p.process_state.Process.proc_pid (a 0) in
      (match Hashtbl.find_opt procs pid with
      | Some q -> q.process_state <- Process.with_pgid q.process_state (Process.select_group pid (a 1)); ret 0
      | None -> ret (-esrch))
  | Dispatch.Sys_getpgid ->
      (match Hashtbl.find_opt procs (Process.select_pid p.process_state.Process.proc_pid (a 0)) with
      | Some q -> ret q.process_state.Process.proc_pgid | None -> ret (-esrch))
  | Dispatch.Sys_setsid -> p.process_state <- Process.create_session p.process_state; ret p.process_state.Process.proc_pid
  | Dispatch.Sys_umask ->
      let state, previous = Process.set_umask p.process_state (a 0) in p.process_state <- state; ret previous
  | Dispatch.Sys_prctl -> (match a 0 with 15 | 16 | 38 | 4 | 3 | 36 | 1 | 59 | 0x53564d41 -> ret 0 | _ -> ret (-einval))
  | Dispatch.Sys_signal (is_tgkill, is_kill) -> (
      let pid, signo = if is_tgkill then (a 1, a 2) else (s32 (a 0), a 1) in
      if signo = 0 then ret (if Hashtbl.mem procs pid || List.exists (fun t -> t.tid = pid) (p).process_state.Process.proc_threads then 0 else -esrch)
      else
        match Hashtbl.find_opt procs pid with
        | Some q when q != p && List.mem signo [ 1; 2; 9; 15; 3; 6 ] ->
            (* no signal handlers in other processes: default action = terminate *)
            proc_exit q signo; ret 0
        | Some _ | None -> (
            (* queue for a thread of ours: the named one (tgkill/tkill) or any *)
            let target =
              if is_kill then (if pid = (p).process_state.Process.proc_pid || pid = 0 then List.nth_opt (List.rev (p).process_state.Process.proc_threads) 0 else None)
              else List.find_opt (fun t -> t.tid = pid) (p).process_state.Process.proc_threads
            in
            match target with
            | Some t ->
                if not (List.mem signo t.pending) then t.pending <- t.pending @ [ signo ];
                (match t.interrupt with Some f -> f () | None -> ());
                notify ();
                ret 0
            | None -> ret (-esrch)))
  | Dispatch.Sys_sigaction ->
      let signo = a 0 in
      if a 2 <> 0 then (match Hashtbl.find_opt (p).process_state.Process.proc_sigact signo with Some s -> Guest.poke (a 2) s | None -> Guest.memset (a 2) 0 32);
      if a 1 <> 0 then Hashtbl.replace (p).process_state.Process.proc_sigact signo (Guest.peek (a 1) 32);
      ret 0
  | Dispatch.Sys_invalid_sigprocmask ->
      (* an invalid how: Linux reads the set first, so EFAULT for an
         unreadable one, else EINVAL; libunwind probes addresses this way *)
      let addr = a 1 in
      ret (if addr <> 0 && (addr < 0x10000 || (addr >= !Mem.hi && addr < Guest.high_base)) then -efault else -einval)
  | Dispatch.Sys_sigprocmask ->
      if a 2 <> 0 then Guest.set_u64 (a 2) th.sigmask;
      if a 1 <> 0 then begin
        let s = Guest.get_u64 (a 1) in
        th.sigmask <- (match a 0 with 0 -> th.sigmask lor s | 1 -> th.sigmask land lnot s | _ -> s)
      end;
      ret 0
  | Dispatch.Sys_sigaltstack ->
      let osp, ofl, osz = th.altstack in
      if a 1 <> 0 then (Guest.set_u64 (a 1) osp; Guest.set_u32 (a 1 + 8) ofl; Guest.set_u32 (a 1 + 12) 0; Guest.set_u64 (a 1 + 16) osz);
      if a 0 <> 0 then th.altstack <- (Guest.get_u64 (a 0), Guest.get_u32 (a 0 + 8), Guest.get_u64 (a 0 + 16));
      ret 0
  | Dispatch.Sys_sigsuspend -> (
      let old = th.sigmask in
      th.sigmask <- Guest.get_u64 (a 0);
      wait_until th (fun () -> None) >|= fun _ ->
      (* deliver now, with the frame restoring the pre-suspend mask *)
      match List.find_opt (fun s -> th.sigmask land (1 lsl (s - 1)) = 0 || s = 9) th.pending with
      | Some signo ->
          th.pending <- List.filter (( <> ) signo) th.pending;
          Guest.set th.ctx 0 (-eintr);
          if deliver th signo ~code:(-6) ~addr:0 then begin
            Guest.set_u64 (Guest.get th.ctx 2 + 40) old;
            min_int
          end
          else (th.sigmask <- old; -eintr)
      | None -> th.sigmask <- old; -eintr)
  | Dispatch.Sys_sigpending -> Guest.set_u64 (a 0) 0; ret 0
  | Dispatch.Sys_sigtimedwait -> (match ts_ns (a 2) with Some t -> sleep_ns t >|= fun () -> -eagain | None -> sleep_ns 1_000_000_000 >|= fun () -> -eintr)
  | Dispatch.Sys_sigreturn -> sigreturn th; ret min_int
  (* --- time --- *)
  | Dispatch.Sys_clock_gettime ->
      let ns = match a 0 with 0 | 8 | 11 | 5 -> int_of_float (real_s () *. 1e9) | _ -> mono_ns () in
      write_ts (a 1) ns;
      ret 0
  | Dispatch.Sys_clock_getres -> if a 1 <> 0 then write_ts (a 1) 1; ret 0
  | Dispatch.Sys_gettimeofday ->
      let t = real_s () in
      if a 0 <> 0 then (Guest.set_u64 (a 0) (int_of_float t); Guest.set_u64 (a 0 + 8) (int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e6)));
      ret 0
  | Dispatch.Sys_nanosleep -> (
      match ts_ns (a 0) with
      | Some t -> wait_until ~deadline:(mono_ns () + t) th (fun () -> None) >|= (function `Intr -> -eintr | _ -> 0)
      | None -> ret (-efault))
  | Dispatch.Sys_clock_nanosleep -> (
      match ts_ns (a 2) with
      | Some t ->
          let rel = if a 1 land 1 <> 0 then (if a 0 = 1 || a 0 = 4 || a 0 = 7 then t - mono_ns () else t - int_of_float (real_s () *. 1e9)) else t in
          wait_until ~deadline:(mono_ns () + rel) th (fun () -> None) >|= (function `Intr -> -eintr | _ -> 0)
      | None -> ret (-efault))
  | Dispatch.Sys_yield -> Lwt.pause () >|= fun () -> 0
  | Dispatch.Sys_affinity -> Guest.memset (a 2) 0 (min (a 1) 128); Guest.set_u64 (a 2) 1; ret 8
  | Dispatch.Sys_futex -> (
      let uaddr = a 0 and op = a 1 land 0x7f and v = u32 (a 2) in
      match op with
      | 0 | 9 (* WAIT, WAIT_BITSET *) -> (
          if Guest.get_u32 uaddr <> v then ret (-eagain)
          else
            let deadline =
              match ts_ns (a 3) with
              | None -> max_int
              | Some t -> if op = 9 then (if a 1 land 256 <> 0 then mono_ns () + (t - int_of_float (real_s () *. 1e9)) else t) else mono_ns () + t
            in
            let w, u = Lwt.wait () in
            let uaddr = Guest.tr uaddr (* key futexes by physical address *) in
            Hashtbl.replace futexes uaddr ((th, u) :: Option.value ~default:[] (Hashtbl.find_opt futexes uaddr));
            let intr, intr_u = Lwt.wait () in
            (* several signals can arrive before this wait resumes (two
               children exiting): wake it once *)
            th.interrupt <- Some (fun () -> if Lwt.is_sleeping intr then Lwt.wakeup_later intr_u ());
            let waits = [ (w >|= fun () -> 0); (intr >|= fun () -> -eintr) ] in
            let waits = if deadline = max_int then waits else (sleep_ns (deadline - mono_ns ()) >|= fun () -> -etimedout) :: waits in
            let timed = if deliverable th then Lwt.return (-eintr) else Lwt.pick waits in
            timed >|= fun r ->
            th.interrupt <- None;
            (if r <> 0 then match Hashtbl.find_opt futexes uaddr with
              | Some ws -> let ws = List.filter (fun (t, _) -> t != th) ws in if ws = [] then Hashtbl.remove futexes uaddr else Hashtbl.replace futexes uaddr ws
              | None -> ());
            r)
      | 1 | 10 (* WAKE, WAKE_BITSET *) -> ret (futex_wake uaddr v)
      | 3 | 4 (* REQUEUE / CMP_REQUEUE: wake them all; spurious wakeups are allowed *) -> ret (futex_wake uaddr max_int)
      | 5 (* WAKE_OP *) -> ret (futex_wake uaddr v + futex_wake (a 4) (a 3))
      | _ -> ret (-enosys))
  (* --- system info --- *)
  | Dispatch.Sys_uname -> uname_buf (a 0); ret 0
  | Dispatch.Sys_getlimit legacy_limit ->
      let res, out = if legacy_limit then (a 0, a 1) else (a 1, a 3) in
      if out <> 0 then begin
        let cur, max = match res with 3 -> (8 lsl 20, -1) | 7 -> (4096, 4096) | _ -> (-1, -1) in
        Guest.set_u64 out cur; Guest.set_u64 (out + 8) max
      end;
      ret 0
  | Dispatch.Sys_getusage -> Guest.memset (a 1) 0 144; ret 0
  | Dispatch.Sys_times -> if a 0 <> 0 then Guest.memset (a 0) 0 32; ret (mono_ns () / 10_000_000)
  | Dispatch.Sys_sysinfo ->
      let b = a 0 in
      Guest.memset b 0 112;
      Guest.set_u64 b (mono_ns () / 1_000_000_000);
      Guest.set_u64 (b + 32) 3_221_225_472;
      Guest.set_u64 (b + 40) (Mem.total_free ());
      Guest.set_u32 (b + 104) 1;
      ret 0
  | Dispatch.Sys_getrandom -> Guest.poke (a 0) (Mirage_crypto_rng.generate (a 1)); ret (a 1)
  (* --- sockets: only AF_UNIX socketpair so far; see DESIGN.md --- *)
  | Dispatch.Sys_socketpair ->
      let x = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } and y = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
      let ce = a 1 land o_cloexec <> 0 and nb = a 1 land o_nonblock in
      let s0 = install_fd ~cloexec:ce p (mkobj ~fl:(o_rdwr lor nb) (Sockpair { rx = x; tx = y; creator_pid = (p).process_state.Process.proc_pid })) in
      let s1 = install_fd ~cloexec:ce p (mkobj ~fl:(o_rdwr lor nb) (Sockpair { rx = y; tx = x; creator_pid = (p).process_state.Process.proc_pid })) in
      Guest.set_u32 (a 3) s0; Guest.set_u32 (a 3 + 4) s1;
      ret 0
  | Dispatch.Sys_socket -> (
      let domain = a 0 and ty = a 1 land 0xf in
      if (domain <> 2 && domain <> 10) || (ty <> 1 && ty <> 2) then ret (-eafnosupport)
      else
        let k = { domain; stype = ty; flow = None; connecting = false; rx = Buffer.create 4096; eof = false; serr = 0;
                  lport = 0; peer = None; udpq = Queue.create (); wq = Lwt.return_unit; sgen = 0 } in
        ret (install_fd ~cloexec:(a 1 land o_cloexec <> 0) p (mkobj ~fl:(o_rdwr lor (a 1 land o_nonblock)) (Sock k))))
  | Dispatch.Sys_connect -> (
      match (get_fd p (a 0), read_sockaddr (a 1)) with
      | None, _ -> ret (-ebadf)
      | Some { obj = { k = Sock k; fl; _ }; _ }, Some (ip, port) -> (
          if k.stype = 2 then (k.peer <- Some (ip, port); ret 0)
          else if k.flow <> None then ret (-106 (* EISCONN *))
          else if k.connecting then ret (-114 (* EALREADY *))
          else
            match !Net.stack with
            | None -> ret (-101 (* ENETUNREACH *))
            | Some _ when not (!Net.allowed ip port) ->
                Log.info (fun m -> m "[%d] connect to %s:%d denied by egress policy" (p).process_state.Process.proc_pid ip port);
                ret (-eacces)
            | Some net ->
                k.connecting <- true;
                k.peer <- Some (ip, port);
                if !trace then Log.info (fun m -> m "[%d] connect %s:%d" (p).process_state.Process.proc_pid ip port);
                let conn =
                  net.connect ip port >|= function
                  | Ok f ->
                      k.flow <- Some f;
                      k.connecting <- false;
                      k.sgen <- k.sgen + 1;
                      notify ();
                      Lwt.async (fun () ->
                          let rec rd () =
                            f.read () >>= function
                            | `Data d -> Buffer.add_string k.rx d; k.sgen <- k.sgen + 1; notify (); rd ()
                            | `Eof -> k.eof <- true; k.sgen <- k.sgen + 1; notify (); Lwt.return_unit
                            | `Error _ -> k.serr <- 104; k.eof <- true; k.sgen <- k.sgen + 1; notify (); Lwt.return_unit
                          in
                          rd ());
                      0
                  | Error e ->
                      Log.info (fun m -> m "[%d] connect %s:%d failed: %s" (p).process_state.Process.proc_pid ip port e);
                      k.connecting <- false;
                      k.serr <- econnrefused;
                      notify ();
                      -econnrefused
                in
                if fl land o_nonblock <> 0 then (Lwt.async (fun () -> conn >|= ignore); ret (-115 (* EINPROGRESS *)))
                else conn)
      | Some { obj = { k = Sock _; _ }; _ }, None -> ret (-eafnosupport)
      | Some _, _ -> ret (-enotsock))
  | Dispatch.Sys_bind -> (
      match (get_fd p (a 0), read_sockaddr (a 1)) with
      | Some { obj = { k = Sock k; _ }; _ }, Some (_, port) -> if port <> 0 then k.lport <- port; ret 0
      | Some { obj = { k = Sock _; _ }; _ }, None -> ret 0
      | Some _, _ -> ret (-enotsock)
      | None, _ -> ret (-ebadf))
  | Dispatch.Sys_sockname local_name -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sockpair _; _ }; _ } ->
          (* An unnamed AF_UNIX socketpair has a family-only sockaddr.
             CPython queries it when wrapping each returned descriptor. *)
          if Guest.get_u32 (a 2) >= 2 then Guest.set_u16 (a 1) 1;
          Guest.set_u32 (a 2) 2;
          ret 0
      | Some { obj = { k = Sock k; _ }; _ } ->
          let ip, port =
            if local_name then ((match !Net.stack with Some n -> n.local_ip () | None -> "0.0.0.0"), if k.lport = 0 then 40000 + (a 0) else k.lport)
            else Option.value k.peer ~default:("0.0.0.0", 0)
          in
          if (not local_name) && k.peer = None then ret (-107) else (write_sockaddr k.domain (a 1) (a 2) ip port; ret 0)
      | Some _ -> ret (-enotsock)
      | None -> ret (-ebadf))
  | Dispatch.Sys_getsockopt ->
      let view, clear_error = match get_fd p (a 0) with
        | Some { obj = { k = Sockpair s; _ }; _ } -> Socket.Socket_pair s.creator_pid, (fun () -> ())
        | Some { obj = { k = Sock k; _ }; _ } -> Socket.Socket_internet (k.stype, k.serr), (fun () -> k.serr <- 0)
        | Some _ -> Socket.Socket_other, (fun () -> ())
        | None -> Socket.Socket_missing, (fun () -> ()) in
      ret (Socket_memory.perform ~clear_error (Socket.get_option view (a 1) (a 2) (a 3) (a 4)))
  | Dispatch.Sys_sendto -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sock k; _ } as o; _ } ->
          let data = Guest.peek (a 1) (a 2) in
          (* a DNS query: name it in the trace, so a lookup that fails is visible *)
          if !trace && k.stype = 2 && String.length data > 12 then begin
            let b = Buffer.create 64 in
            let rec labels i = if i < String.length data then let l = Char.code data.[i] in if l > 0 && i + 1 + l <= String.length data then (if Buffer.length b > 0 then Buffer.add_char b '.'; Buffer.add_string b (String.sub data (i + 1) l); labels (i + 1 + l)) in
            labels 12;
            Log.info (fun m -> m "udp send: dns query %s" (Buffer.contents b))
          end;
          sock_send th k o data (if a 4 <> 0 then read_sockaddr (a 4) else None)
      | Some f -> obj_write th f.obj (Guest.peek (a 1) (a 2))
      | None -> ret (-ebadf))
  | Dispatch.Sys_recvfrom -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sock ({ stype = 2; _ } as k); _ } as o; _ } when not (Queue.is_empty k.udpq) ->
          let ip, port, _ = Queue.peek k.udpq in
          let* r = obj_read th o (a 1) (a 2) in
          if a 4 <> 0 then write_sockaddr k.domain (a 4) (a 5) ip port;
          ret r
      | Some f ->
          let* r = obj_read th f.obj (a 1) (a 2) in
          (match f.obj.k with Sock { stype = 2; peer = Some (ip, port); domain; _ } when a 4 <> 0 -> write_sockaddr domain (a 4) (a 5) ip port | _ -> ());
          ret r
      | None -> ret (-ebadf))
  | Dispatch.Sys_message_io send_mode -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          let msg = a 1 in
          let name = Guest.get_u64 msg and iov = Guest.get_u64 (msg + 16) and iovlen = Guest.get_u64 (msg + 24) in
          let iovs = List.init iovlen (fun i -> (Guest.get_u64 (iov + (16 * i)), Guest.get_u64 (iov + (16 * i) + 8))) in
          if send_mode then begin
            let data = String.concat "" (List.map (fun (b, l) -> Guest.peek b l) iovs) in
            match f.obj.k with
            | Sock k -> sock_send th k f.obj data (if name <> 0 then read_sockaddr name else None)
            | _ -> obj_write th f.obj data
          end
          else begin
            Guest.set_u64 (msg + 40) 0; (* no control data *)
            Guest.set_u32 (msg + 48) 0;
            let src = match f.obj.k with Sock ({ stype = 2; _ } as k) -> (match Queue.peek_opt k.udpq with Some (ip, port, _) -> Some (k.domain, ip, port) | None -> None) | _ -> None in
            match iovs with
            | (b, l) :: _ ->
                let* r = obj_read th f.obj b l in
                (match src with Some (d, ip, port) when name <> 0 -> write_sockaddr d name (msg + 8) ip port | _ -> if name <> 0 then Guest.set_u32 (msg + 8) 0);
                ret r
            | [] -> ret 0
          end)
  | Dispatch.Sys_unknown ->
      if not (Hashtbl.mem nsys nr) then begin
        Hashtbl.replace nsys nr ();
        Log.warn (fun m -> m "[%d] unimplemented syscall %d" (p).process_state.Process.proc_pid nr)
      end;
      ret (-enosys)

(* ---------------- the thread loop ---------------- *)

let dump th =
  let r i = Guest.get th.ctx i in
  Log.err (fun m ->
      m "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" (th.proc).process_state.Process.proc_pid th.tid
        (r Guest.r_esr) (r Guest.r_far) (r Guest.r_pc) (r Guest.r_sp) (r 30) (r 0) (r 1) (r 2))

let rec run th : unit Lwt.t =
  let rec loop n =
    if not th.alive then Lwt.return_unit
    else if n = 0 then Lwt.pause () >>= fun () -> run th
    else Guest.with_space (th.proc).process_state.Process.proc_gspace (fun () -> step n)
  and step n =
    begin
      if th.pending <> [] then deliver_pending th;
      Guest.enter_space th.ctx (th.proc).process_state.Process.proc_space;
      let esr = Guest.get th.ctx Guest.r_esr in
      let ec = (esr lsr 26) land 0x3f in
      if ec = 0x15 then begin
        incr syscalls;
        let nr = Guest.get th.ctx 8 in
        let pc_before = Guest.get th.ctx Guest.r_pc in
        let p = Lwt.catch (fun () -> syscall th nr) (function
          | Guest.Fault -> Lwt.return (-efault)
          | e ->
          Log.err (fun m -> m "[%d] syscall %d raised %s" (th.proc).process_state.Process.proc_pid nr (Printexc.to_string e));
          Lwt.return (-eio)) in
        let finish r =
          if !trace then Log.info (fun m -> m "[%d/%d] sys %d(%#x, %#x, %#x) = %d" (th.proc).process_state.Process.proc_pid th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2) r);
          (* min_int: no return value (execve replaced the image, or exit) *)
          if r <> min_int && Guest.get th.ctx Guest.r_pc = pc_before then Guest.set th.ctx 0 r
        in
        match Lwt.state p with
        | Lwt.Return r -> finish r; loop (n - 1)
        | Lwt.Fail e -> Lwt.fail e
        | Lwt.Sleep ->
            if !trace then Log.info (fun m -> m "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" (th.proc).process_state.Process.proc_pid th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2));
            p >>= fun r -> finish r; run th
      end
      else
        let far = Guest.get th.ctx Guest.r_far in
        let populated =
          (ec = 0x20 || ec = 0x21 || ec = 0x24 || ec = 0x25)
          && (far >= Guest.high_base
              || match (th.proc).process_state.Process.proc_hvm with Some { cow = (clo, chi); _ } -> far >= clo && far < chi | None -> false)
          && (match (th.proc).process_state.Process.proc_hvm with
             | Some h when not (Hashtbl.mem h.pages (far land lnot 0xfff)) ->
                 (try ignore (hvm_page th.proc far); true with Guest.Fault -> false)
             | _ -> false)
        in
        if populated then loop (n - 1)
        else begin
        let signo, code =
          match ec with
          | 0x00 | 0x0e | 0x18 | 0x19 | 0x1c | 0x1d -> (4, 1) (* SIGILL: undefined, sysreg, SVE, FPAC, SME *)
          | 0x20 | 0x21 | 0x24 | 0x25 -> (11, 1) (* SIGSEGV, SEGV_MAPERR *)
          | 0x22 | 0x26 -> (7, 1) (* SIGBUS, BUS_ADRALN *)
          | 0x2c -> (8, 0) (* SIGFPE *)
          | 0x3c -> (5, 1) (* SIGTRAP *)
          | _ -> (11, 0)
        in
        let addr = if signo = 4 || signo = 5 then Guest.get th.ctx Guest.r_pc else far in
        if !trace then Log.info (fun m -> m "[%d/%d] signal %d at pc=%#x addr=%#x" (th.proc).process_state.Process.proc_pid th.tid signo (Guest.get th.ctx Guest.r_pc) addr);
        if th.sigmask land (1 lsl (signo - 1)) = 0 && deliver th signo ~code ~addr then loop (n - 1)
        else begin
          dump th;
          if (th.proc).process_state.Process.proc_pid = !init_pid then Guest.console_write (Printf.sprintf "\r\n[kykeon] guest killed by signal %d; see log above\r\n" signo);
          proc_exit th.proc signo;
          Lwt.return_unit
        end
      end
    end
  in
  loop 256

let spawn_thread th = Lwt.async (fun () -> run th)
let () = spawn_thread_ref := spawn_thread
let () = do_execve_ref := do_execve

(* Start the first process: [argv.(0)] is resolved like execve does. *)
let start_init ~argv ~env ~cwd ~tty ~stdin_null =
  console_tty := Some tty;
  let p = new_proc () in
  init_pid := (p).process_state.Process.proc_pid;
  (let __kykeon_process_value = (cwd) in let __kykeon_process_target = (p) in __kykeon_process_target.process_state <- Process.with_cwd __kykeon_process_target.process_state __kykeon_process_value);
  let o () = mkobj (Tty tty) in
  ignore (install_fd p (if stdin_null then mkobj Null else o ()));
  ignore (install_fd p (o ()));
  ignore (install_fd p (o ()));
  let th = new_thread ~tid:(p).process_state.Process.proc_pid p (Guest.ctx_new ()) in
  do_execve th (List.hd argv) argv env >>= fun r ->
  if r < 0 then begin
    Log.err (fun m -> m "cannot execute %s: errno %d" (List.hd argv) (-r));
    Lwt.return (127 lsl 8)
  end
  else begin
    if (p).process_state.Process.proc_threads <> [] then spawn_thread th;
    init_exit
  end
