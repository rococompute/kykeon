(* The Linux personality: processes, threads, file descriptors and the
   system-call table, all served by OCaml/Lwt inside the unikernel.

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
  pid : int;
  mutable ppid : int;
  mutable fds : (int, fd) Hashtbl.t;
  mutable cwd : string;
  mutable exe : string;
  mutable cmdline : string list;
  mutable env : string list;
  mutable brk_lo : int;
  mutable brk : int;
  mutable brk_hi : int;
  mutable sigreturn_pc : int; (* kernel-provided fallback for sigactions without SA_RESTORER *)
  mutable threads : thread list;
  mutable status : int option; (* wait(2) status once exited *)
  mutable reaped : bool;
  mutable vfork_waiter : unit Lwt.u option;
  mutable maps : (int * int) list;
  mutable fmaps : (int * int) list; (* file-backed: ELF segments, file mmaps *)
  mutable umask : int;
  mutable pgid : int;
  sigact : (int, string) Hashtbl.t; (* raw struct sigaction bytes *)
  mutable fixed : int list; (* inodes of the fixed-address images it runs *)
  mutable space : int; (* page table while its code runs; 0: solo5's identity map *)
  mutable gspace : Guest.space option; (* translation of its private range *)
  mutable owned_space : (int * int * int) option; (* (pgd, priv, len) to free *)
  mutable hvm : hvm option; (* demand-paged memory above Guest.high_base *)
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
let u32 x = x land 0xffffffff
let s32 x = let x = u32 x in if x land 0x80000000 <> 0 then x - 0x100000000 else x

let get_fd p n = Hashtbl.find_opt p.fds n

let alloc_fd ?(min = 0) p =
  let rec go i = if Hashtbl.mem p.fds i then go (i + 1) else i in
  go min

let install_fd ?(cloexec = false) ?min p obj =
  let n = alloc_fd ?min p in
  Hashtbl.replace p.fds n { obj; cloexec };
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
  match Hashtbl.find_opt p.fds n with
  | None -> -ebadf
  | Some f ->
      Hashtbl.remove p.fds n;
      obj_close f.obj;
      0

let pipe_cap = 65536

(* MAP_SHARED file mappings: the same (file, range) always maps to the same
   guest memory, so several mappers (SQLite's WAL index, one per connection)
   see each other's stores.  write(2) on the file is mirrored into them. *)
let shared_maps : (int, (int * int * int) list) Hashtbl.t = Hashtbl.create 8 (* ino -> (foff, len, addr) *)

let shared_lookup ino off len =
  List.find_map
    (fun (fo, fl, a) -> if off >= fo && off + len <= fo + fl then Some (a + (off - fo)) else None)
    (Option.value ~default:[] (Hashtbl.find_opt shared_maps ino))

let shared_mirror_write ino pos (data : string) =
  List.iter
    (fun (fo, fl, a) ->
      let lo = max pos fo and hi = min (pos + String.length data) (fo + fl) in
      if lo < hi then Guest.poke (a + (lo - fo)) (String.sub data (lo - pos) (hi - lo)))
    (Option.value ~default:[] (Hashtbl.find_opt shared_maps ino))


(* readiness: (readable, writable, hangup) *)
let rec poll_obj o =
  match o.k with
  | Reg _ | Dirh _ | Null | Zero | Rand -> (true, true, false)
  | Tty t -> (Tty.readable t, true, false)
  | PipeR p -> (Buffer.length p.pbuf > 0 || p.writers = 0, false, p.writers = 0)
  | PipeW p -> (false, Buffer.length p.pbuf < pipe_cap || p.readers = 0, p.readers = 0)
  | Sockpair { rx; tx; _ } -> (Buffer.length rx.pbuf > 0 || rx.writers = 0, Buffer.length tx.pbuf < pipe_cap, rx.writers = 0)
  | Event e -> (e.cnt > 0, true, false)
  | Timer t -> (t.ticks > 0 || (t.next > 0 && mono_ns () >= t.next), false, false)
  | Epoll h -> (Hashtbl.fold (fun _ e acc -> acc || epi_events e <> 0) h false, false, false)
  | Sock k ->
      if k.stype = 2 then (not (Queue.is_empty k.udpq), true, false)
      else
        ( Buffer.length k.rx > 0 || k.eof || k.serr <> 0,
          (k.flow <> None && not k.eof) || k.serr <> 0,
          k.eof && Buffer.length k.rx = 0 && k.flow <> None )

and ready_mask o ev =
  let r, w, h = poll_obj o in
  (if r && ev land 1 <> 0 then 1 else 0)
  lor (if w && ev land 4 <> 0 then 4 else 0)
  lor (if h then 0x10 lor (ev land 0x2000) else 0)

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
  let m = ready_mask e.eobj e.ev in
  (* an entry with no event bits (an EPOLLONESHOT that fired) reports
     nothing, not even hangup, until EPOLL_CTL_MOD re-arms it *)
  if e.ev land 0x0fffffff = 0 then 0
  else if e.ev land (1 lsl 31) = 0 then m
  else
    let fresh = if gen_of e.eobj <> e.lastgen then m land (1 lor 0x10 lor 0x2000) else 0 in
    (m land lnot e.last) lor fresh

(* earliest timer deadline among objects, to bound waits *)
let timer_deadline objs =
  List.fold_left
    (fun acc o -> match o.k with Timer t when t.next > 0 -> min acc t.next | _ -> acc)
    max_int objs

(* Wait until [cond ()] returns Some, the deadline (mono ns) passes, or the
   thread dies. *)
let deliverable th = List.exists (fun s -> th.sigmask land (1 lsl (s - 1)) = 0 || s = 9) th.pending

let rec wait_until ?(deadline = max_int) th cond =
  if not th.alive then Lwt.return `Dead
  else
    match cond () with
    | Some v -> Lwt.return (`Ok v)
    | None when deliverable th -> Lwt.return `Intr
    | None ->
        let now = mono_ns () in
        if now >= deadline then Lwt.return `Timeout
        else
          let w = Lwt_condition.wait changed in
          let w = if deadline = max_int then w else Lwt.pick [ w; sleep_ns (deadline - now) ] in
          w >>= fun () -> wait_until ~deadline th cond

(* timespec -> ns *)
let ts_ns a = if a = 0 then None else Some ((Guest.get_u64 a * 1_000_000_000) + Guest.get_u64 (a + 8))

let write_ts a ns =
  Guest.set_u64 a (ns / 1_000_000_000);
  Guest.set_u64 (a + 8) (ns mod 1_000_000_000)

(* ---------------- read / write on objects ---------------- *)

let tty_write t s = Tty.write t s

let rec obj_read th o addr len : int Lwt.t =
  let nonblock = o.fl land o_nonblock <> 0 in
  let from_buffer b n =
    let n = min n (Buffer.length b) in
    let s = Buffer.sub b 0 n in
    let rest = Buffer.sub b n (Buffer.length b - n) in
    Buffer.clear b;
    Buffer.add_string b rest;
    Guest.poke addr s;
    notify ();
    n
  in
  match o.k with
  | Reg n ->
      let* r = Vfs.pread_guest n o.pos addr len in
      o.pos <- o.pos + r;
      Lwt.return r
  | Dirh _ -> Lwt.return (-eisdir)
  | Null -> Lwt.return 0
  | Zero -> Guest.memset addr 0 len; Lwt.return len
  | Rand -> Guest.poke addr (Mirage_crypto_rng.generate len); Lwt.return len
  | Tty t ->
      if Tty.readable t then (let s = Tty.read t len in Guest.poke addr s; Lwt.return (String.length s))
      else if nonblock then Lwt.return (-eagain)
      else (
        wait_until th (fun () -> if Tty.readable t then Some () else None) >>= function
        | `Ok () -> obj_read th o addr len
        | _ -> Lwt.return (-eintr))
  | PipeR p | Sockpair { rx = p; _ } ->
      if Buffer.length p.pbuf > 0 then Lwt.return (from_buffer p.pbuf len)
      else if p.writers <= 0 then Lwt.return 0
      else if nonblock then Lwt.return (-eagain)
      else (
        wait_until th (fun () -> if Buffer.length p.pbuf > 0 || p.writers <= 0 then Some () else None) >>= function
        | `Ok () -> obj_read th o addr len
        | _ -> Lwt.return (-eintr))
  | Event e ->
      if len < 8 then Lwt.return (-einval)
      else if e.cnt > 0 then begin
        let v = if e.sema then 1 else e.cnt in
        e.cnt <- e.cnt - v;
        Guest.set_u64 addr v;
        notify ();
        Lwt.return 8
      end
      else if nonblock then Lwt.return (-eagain)
      else (
        wait_until th (fun () -> if e.cnt > 0 then Some () else None) >>= function
        | `Ok () -> obj_read th o addr len
        | _ -> Lwt.return (-eintr))
  | Timer t ->
      let fire () =
        let now = mono_ns () in
        if t.next > 0 && now >= t.next then begin
          if t.interval > 0 then begin
            let n = 1 + ((now - t.next) / t.interval) in
            t.ticks <- t.ticks + n;
            t.next <- t.next + (n * t.interval)
          end
          else (t.ticks <- t.ticks + 1; t.next <- 0)
        end
      in
      fire ();
      if t.ticks > 0 then (Guest.set_u64 addr t.ticks; t.ticks <- 0; Lwt.return 8)
      else if nonblock then Lwt.return (-eagain)
      else (
        wait_until ~deadline:(if t.next > 0 then t.next else max_int) th (fun () -> None) >>= fun _ ->
        obj_read th o addr len)
  | Sock k when k.stype = 2 -> (
      match Queue.take_opt k.udpq with
      | Some (_, _, d) -> let n = min len (String.length d) in Guest.poke addr (String.sub d 0 n); Lwt.return n
      | None when nonblock -> Lwt.return (-eagain)
      | None -> (wait_until th (fun () -> if Queue.is_empty k.udpq then None else Some ()) >>= function `Ok () -> obj_read th o addr len | _ -> Lwt.return (-eintr)))
  | Sock k ->
      if Buffer.length k.rx > 0 then Lwt.return (from_buffer k.rx len)
      else if k.serr <> 0 then (let e = k.serr in k.serr <- 0; Lwt.return (-e))
      else if k.eof then Lwt.return 0
      else if k.flow = None && not k.connecting then Lwt.return (-107 (* ENOTCONN *))
      else if nonblock then Lwt.return (-eagain)
      else (
        wait_until th (fun () -> if Buffer.length k.rx > 0 || k.eof || k.serr <> 0 then Some () else None) >>= function
        | `Ok () -> obj_read th o addr len
        | _ -> Lwt.return (-eintr))
  | PipeW _ | Epoll _ -> Lwt.return (-ebadf)

let rec obj_write th o (s : string) : int Lwt.t =
  let len = String.length s in
  match o.k with
  | Reg n ->
      let pos = if o.fl land o_append <> 0 then Vfs.size n else o.pos in
      if Hashtbl.mem shared_maps n.ino then shared_mirror_write n.ino pos s;
      let* r = Vfs.write_bytes n pos (Bytes.unsafe_of_string s) 0 len in
      o.pos <- pos + r;
      Lwt.return r
  | Tty t -> tty_write t s; Lwt.return len
  | Null | Zero | Rand -> Lwt.return len
  | PipeW p | Sockpair { tx = p; _ } ->
      if p.readers <= 0 then Lwt.return (-epipe)
      else if Buffer.length p.pbuf < pipe_cap || len = 0 then begin
        let n = min len (max 1 (pipe_cap - Buffer.length p.pbuf)) in
        Buffer.add_string p.pbuf (String.sub s 0 n);
        p.pgen <- p.pgen + 1;
        notify ();
        Lwt.return n
      end
      else if o.fl land o_nonblock <> 0 then Lwt.return (-eagain)
      else (
        wait_until th (fun () -> if Buffer.length p.pbuf < pipe_cap || p.readers <= 0 then Some () else None) >>= function
        | `Ok () -> obj_write th o s
        | _ -> Lwt.return (-eintr))
  | Event e ->
      if len < 8 then Lwt.return (-einval)
      else (e.cnt <- e.cnt + Int64.to_int (String.get_int64_le s 0); e.egen <- e.egen + 1; notify (); Lwt.return 8)
  | Sock k -> sock_send th k o s None
  | _ -> Lwt.return (-ebadf)

and sock_send th k o s dest =
  let len = String.length s in
  if k.stype = 2 then
    match (dest, k.peer, !Net.stack) with
    | Some (ip, port), _, Some net | None, Some (ip, port), Some net ->
        if not (!Net.allowed ip port) then Lwt.return (-eperm)
        else begin
          sock_bind_udp k net;
          Lwt.async (fun () -> net.udp_send ~src_port:k.lport ip port s);
          Lwt.return len
        end
    | _, _, None -> Lwt.return (-101 (* ENETUNREACH *))
    | None, None, _ -> Lwt.return (-89 (* EDESTADDRREQ *))
  else
    match k.flow with
    | None -> if k.serr <> 0 then (let e = k.serr in k.serr <- 0; Lwt.return (-e)) else if k.connecting then Lwt.return (-eagain) else Lwt.return (-epipe)
    | Some f ->
        if k.eof then Lwt.return (-epipe)
        else begin
          (* queue behind earlier writes; report success immediately *)
          k.wq <- Lwt.bind k.wq (fun () ->
            f.write s >|= function Ok () -> () | Error _ -> k.serr <- 104 (* ECONNRESET *); k.eof <- true; notify ());
          Lwt.return len
        end

and sock_bind_udp k (net : Net.t) =
  if k.lport = 0 then begin
    k.lport <- 32768 + (Char.code (Mirage_crypto_rng.generate 1).[0] lsl 6) + (Char.code (Mirage_crypto_rng.generate 1).[0] land 63);
    net.udp_listen k.lport (fun ip port data -> Queue.add (ip, port, data) k.udpq; k.sgen <- k.sgen + 1; notify ())
  end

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
  Guest.memset a 0 128;
  Guest.set_u64 a 0x801;
  Guest.set_u64 (a + 8) ino;
  Guest.set_u32 (a + 16) mode;
  Guest.set_u32 (a + 20) 1;
  Guest.set_u32 (a + 24) 1000;
  Guest.set_u32 (a + 28) 1000;
  Guest.set_u64 (a + 32) rdev;
  Guest.set_u64 (a + 48) size;
  Guest.set_u32 (a + 56) 4096;
  Guest.set_u64 (a + 64) ((size + 511) / 512);
  let s = int_of_float mtime in
  List.iter (fun o -> Guest.set_u64 (a + o) s) [ 72; 88; 104 ]

let write_statx a (mode, ino, size, mtime, rdev) =
  Guest.memset a 0 256;
  Guest.set_u32 a 0x7ff;
  Guest.set_u32 (a + 4) 4096;
  Guest.set_u32 (a + 16) 1;
  Guest.set_u32 (a + 20) 1000;
  Guest.set_u32 (a + 24) 1000;
  Guest.set_u16 (a + 28) mode;
  Guest.set_u64 (a + 32) ino;
  Guest.set_u64 (a + 40) size;
  Guest.set_u64 (a + 48) ((size + 511) / 512);
  let s = int_of_float mtime in
  List.iter (fun o -> Guest.set_u64 (a + o) s) [ 64; 80; 96; 112 ];
  Guest.set_u32 (a + 128) (rdev lsr 8);
  Guest.set_u32 (a + 132) (rdev land 0xff);
  Guest.set_u32 (a + 136) 8;
  Guest.set_u32 (a + 140) 1

(* ---------------- paths ---------------- *)

let at_fdcwd = -100

(* Base directory for *at() calls. *)
let dir_of p dirfd path =
  if String.length path > 0 && path.[0] = '/' then Ok "/"
  else if s32 dirfd = at_fdcwd then Ok p.cwd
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
    List.sort compare (p.maps @ p.fmaps)
    |> List.fold_left (fun acc (lo, len) ->
         if len <= 0 then acc else
         match acc with
         | (start, stop) :: rest when lo <= stop -> (start, max stop (lo + len)) :: rest
         | _ -> (lo, lo + len) :: acc) []
    |> List.rev
  in
  String.concat "" (List.map (fun (lo, hi) ->
    let stack = List.exists (fun t -> let sp = reg t Guest.r_sp in sp >= lo && sp < hi) p.threads in
    Printf.sprintf "%012x-%012x rwxp 00000000 00:00 0%s\n" lo hi (if stack then " [stack]" else "")) ranges)

let proc_file p path =
  (* a few synthetic files *)
  match path with
  | "/proc/self/exe" | "/proc/thread-self/exe" -> None
  | "/proc/self/cmdline" -> Some (String.concat "" (List.map (fun a -> a ^ "\000") p.cmdline))
  | "/proc/self/environ" -> Some (String.concat "" (List.map (fun a -> a ^ "\000") p.env))
  | "/proc/self/stat" -> Some (Printf.sprintf "%d (%s) R %d %d %d 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 0 0 0\n" p.pid (Filename.basename p.exe) p.ppid p.pgid p.pgid)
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
              let n = Vfs.new_file ~mode:(mode land 0o7777 land lnot p.umask) "" in
              Vfs.add dir name n;
              Ok (mkobj ~fl:flags ~path:full (Reg n))
          | exception Vfs.Err e -> Error (-e))
      | exception Vfs.Err e -> Error (-e))

(* ---------------- memory ---------------- *)

let add_map p a l = p.maps <- (a, l) :: p.maps

let remove_range p a l =
  let e = a + l in
  p.maps <-
    List.concat_map
      (fun (s, n) ->
        let se = s + n in
        if se <= a || s >= e then [ (s, n) ]
        else (if s < a then [ (s, a - s) ] else []) @ if se > e then [ (e, se - e) ] else [])
      p.maps;
  Mem.release a l

let release_all p =
  List.iter (fun (a, l) -> Mem.release a l) p.maps;
  p.maps <- []

let map_len_at p a = List.find_map (fun (s, n) -> if s = a then Some n else None) p.maps

(* ---------------- fixed-address images ----------------

   An ET_EXEC program must sit at its link address.  The first process to
   run it maps it there; a later process running the same file (Bun's
   `claude` re-executes itself, e.g. as its embedded ripgrep) shares the
   read-only segments and gets a private page table whose writable range
   maps to frames of its own (Guest.space_new).  The span stays reserved
   until the last process using it is gone. *)

type fimg = { span : int * int; segs : (int * int * bool) list; mutable refs : int }

let fixed_images : (int, fimg) Hashtbl.t = Hashtbl.create 4

let leave_fixed p =
  List.iter
    (fun ino ->
      match Hashtbl.find_opt fixed_images ino with
      | Some f ->
          f.refs <- f.refs - 1;
          if f.refs <= 0 then begin
            Hashtbl.remove fixed_images ino;
            let s, e = f.span in
            Mem.release s (e - s)
          end
      | None -> ())
    p.fixed;
  p.fixed <- []

let drop_space p =
  (match p.hvm with
  | Some h when h.owner = p.pid -> List.iter (fun (c, l) -> Mem.release c l) h.chunks
  | _ -> ());
  p.hvm <- None;
  (match p.owned_space with
  | Some (pgd, priv, len) -> Guest.space_free pgd; Mem.release priv len
  | None -> ());
  p.owned_space <- None;
  p.space <- 0;
  p.gspace <- None

let in_resv h a = List.exists (fun (s, l) -> a >= s && a < s + l) h.resv

let hvm_frame h =
  match h.spare with
  | f :: r -> h.spare <- r; Guest.raw_memset f 0 Mem.page; f
  | [] ->
      if h.cur >= h.cur_end then begin
        match Mem.alloc ~align:0x200000 0x200000 with
        | None -> raise Guest.Fault (* out of guest memory *)
        | Some c -> h.chunks <- (c, 0x200000) :: h.chunks; h.cur <- c; h.cur_end <- c + 0x200000
      end;
      let f = h.cur in
      h.cur <- h.cur + Mem.page;
      f

(* the frame behind high address [va] of [p], mapping one if reserved *)
let hvm_page p va =
  match p.hvm with
  | None -> raise Guest.Fault
  | Some h -> (
      let pg = va land lnot 0xfff in
      match Hashtbl.find_opt h.pages pg with
      | Some f -> f
      | None ->
          let clo, chi = h.cow in
          let cow = pg >= clo && pg < chi in
          let inherited = match h.parent_pages with Some pp -> Hashtbl.find_opt pp pg | None -> None in
          if not (cow || inherited <> None || in_resv h pg) then raise Guest.Fault;
          let f = hvm_frame h in
          if cow then Guest.raw_memmove f pg Mem.page;
          (match inherited with Some pf -> Guest.raw_memmove f pf Mem.page | None -> ());
          if not (Guest.space_map p.space pg f) then raise Guest.Fault;
          Hashtbl.replace h.pages pg f;
          f)

(* drop the frames of [a, a+len): they read back as zero *)
let hvm_release h space a len =
  let e = a + len in
  let drop pg f = Guest.space_unmap space pg; h.spare <- f :: h.spare in
  if len / Mem.page < Hashtbl.length h.pages then begin
    let pg = ref (a land lnot 0xfff) in
    while !pg < e do
      (match Hashtbl.find_opt h.pages !pg with Some f -> drop !pg f; Hashtbl.remove h.pages !pg | None -> ());
      pg := !pg + Mem.page
    done
  end
  else begin
    let gone = Hashtbl.fold (fun pg f acc -> if pg >= a && pg < e then (pg, f) :: acc else acc) h.pages [] in
    List.iter (fun (pg, f) -> drop pg f; Hashtbl.remove h.pages pg) gone
  end

let resv_remove h a len =
  let e = a + len in
  h.resv <-
    List.concat_map
      (fun (s, n) ->
        let se = s + n in
        if se <= a || s >= e then [ (s, n) ]
        else (if s < a then [ (s, a - s) ] else []) @ if se > e then [ (e, se - e) ] else [])
      h.resv

let ensure_hvm p =
  match p.hvm with
  | Some h -> h
  | None ->
      if p.space = 0 then begin
        let pgd = Guest.space_new 0 0 0 in
        if pgd = 0 then raise Guest.Fault;
        p.space <- pgd;
        p.owned_space <- Some (pgd, 0, 0)
      end;
      let h = { resv = []; pages = Hashtbl.create 1024; chunks = []; cur = 0; cur_end = 0; spare = [];
                next_va = Guest.high_base; owner = p.pid; cow = (0, 0); parent_pages = None } in
      p.hvm <- Some h;
      let lo, hi, delta = match p.gspace with Some g -> (g.lo, g.hi, g.delta) | None -> (0, 0, 0) in
      p.gspace <- Some { Guest.lo; hi; delta; page = hvm_page p; cow_lo = 0; cow_hi = 0 };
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
    p.space <- pgd;
    p.owned_space <- Some (pgd, 0, 0);
    let resv, parent_pages, next_va =
      match parent.hvm with Some ph -> (ph.resv, Some ph.pages, ph.next_va) | None -> ([], None, Guest.high_base)
    in
    let h = { resv; pages = Hashtbl.create 64; chunks = []; cur = 0; cur_end = 0; spare = [];
              next_va; owner = p.pid; cow = (clo, chi); parent_pages } in
    p.hvm <- Some h;
    p.gspace <- Some { Guest.lo = 0; hi = 0; delta = 0; page = hvm_page p; cow_lo = clo; cow_hi = chi };
    true
  end

(* Decide where process [p]'s new fixed image goes (Elf.claim). *)
let claim_fixed p ~ino segs =
  let lo = List.fold_left (fun a (s, _, _) -> min a s) max_int segs in
  let hi = List.fold_left (fun a (s, l, _) -> max a (s + l)) 0 segs in
  match Hashtbl.find_opt fixed_images ino with
  | Some f when f.segs = segs -> (
      let rw = List.filter (fun (_, _, w) -> w) segs in
      let wlo = List.fold_left (fun a (s, _, _) -> min a s) max_int rw in
      let whi = List.fold_left (fun a (s, l, _) -> max a (s + l)) 0 rw in
      if rw = [] then (f.refs <- f.refs + 1; p.fixed <- ino :: p.fixed; `Shared None)
      else
        let len = whi - wlo in
        match Mem.alloc len with
        | None -> raise (Elf.Bad "out of memory for a second instance's writable segments")
        | Some priv ->
            let pgd = Guest.space_new wlo whi priv in
            if pgd = 0 then (Mem.release priv len; raise (Elf.Bad "out of memory for a page table"));
            (* edge pages may hold read-only bytes of neighbouring segments *)
            Guest.raw_memmove priv wlo Mem.page;
            Guest.raw_memmove (priv + len - Mem.page) (whi - Mem.page) Mem.page;
            f.refs <- f.refs + 1;
            p.fixed <- ino :: p.fixed;
            p.space <- pgd;
            p.gspace <- Some { Guest.lo = wlo; hi = whi; delta = priv - wlo; page = (fun a -> hvm_page p a); cow_lo = 0; cow_hi = 0 };
            p.owned_space <- Some (pgd, priv, len);
            Log.info (fun m -> m "[%d] second instance of a fixed-address image: private %d MiB at %#x for %#x-%#x" p.pid (len lsr 20) priv wlo whi);
            `Shared p.gspace)
  | _ ->
      let busy =
        Hashtbl.fold (fun _ f acc -> acc || (let s, e = f.span in s < hi && lo < e)) fixed_images false
        || not (Mem.is_free lo (hi - lo))
      in
      if busy then begin
        (* another program sits at these addresses: map the whole image
           privately, and hold the free holes of its span so that this
           process's own allocations never land under its private window *)
        let len = hi - lo in
        match Mem.alloc len with
        | None -> raise (Elf.Bad "out of memory for a private image")
        | Some priv ->
            let pgd = Guest.space_new lo hi priv in
            if pgd = 0 then (Mem.release priv len; raise (Elf.Bad "out of memory for a page table"));
            List.iter (fun (a, l) -> add_map p a l) (Mem.reserve_free_in lo hi);
            p.space <- pgd;
            p.gspace <- Some { Guest.lo; hi; delta = priv - lo; page = (fun a -> hvm_page p a); cow_lo = 0; cow_hi = 0 };
            p.owned_space <- Some (pgd, priv, len);
            Log.info (fun m -> m "[%d] fixed-address image %#x-%#x overlaps another program: private %d MiB at %#x" p.pid lo hi (len lsr 20) priv);
            `Private p.gspace
      end
      else begin
        ignore (Mem.reserve_at lo (hi - lo));
        Hashtbl.replace fixed_images ino { span = (lo, hi); segs; refs = 1 };
        p.fixed <- ino :: p.fixed;
        `Fresh
      end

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
    th.proc.threads <- List.filter (fun t -> t != th) th.proc.threads
  end

let release_vfork p =
  match p.vfork_waiter with
  | Some u -> p.vfork_waiter <- None; Lwt.wakeup_later u ()
  | None -> ()

let proc_exit p status =
  if p.status = None then begin
    (* may run on behalf of another process (kill): use p's translation *)
    Guest.with_space p.gspace (fun () -> List.iter thread_exit p.threads);
    p.status <- Some status;
    Hashtbl.iter (fun _ f -> obj_close f.obj) p.fds;
    Hashtbl.reset p.fds;
    release_all p;
    leave_fixed p;
    drop_space p;
    release_vfork p;
    (* reparent children to init *)
    Hashtbl.iter (fun _ c -> if c.ppid = p.pid then c.ppid <- !init_pid) procs;
    if p.pid = !init_pid then Lwt.wakeup_later init_exit_u status;
    (* SIGCHLD to a parent that handles it (Bun and tokio reap children from
       their handlers); a thread that does not block it, woken if blocked *)
    (match Hashtbl.find_opt procs p.ppid with
    | Some q when q.status = None -> (
        let handler = match Hashtbl.find_opt q.sigact 17 with Some s when String.length s >= 8 -> String.get_int64_le s 0 | _ -> 0L in
        if Int64.compare handler 1L > 0 then
          let open_ t = t.sigmask land (1 lsl 16) = 0 in
          match (match List.find_opt open_ q.threads with Some t -> Some t | None -> List.nth_opt q.threads 0) with
          | Some t ->
              if not (List.mem 17 t.pending) then t.pending <- t.pending @ [ 17 ];
              (match t.interrupt with Some f when open_ t -> f () | _ -> ())
          | None -> ())
    | _ -> ());
    notify ()
  end

let new_proc ?(parent : proc option) () =
  incr next_pid;
  let pid = !next_pid in
  let p =
    {
      pid;
      ppid = (match parent with Some q -> q.pid | None -> 0);
      fds = Hashtbl.create 8;
      cwd = (match parent with Some q -> q.cwd | None -> "/");
      exe = "";
      cmdline = [];
      env = [];
      brk_lo = 0;
      brk = 0;
      brk_hi = 0;
      sigreturn_pc = (match parent with Some q -> q.sigreturn_pc | None -> 0);
      threads = [];
      status = None;
      reaped = false;
      vfork_waiter = None;
      maps = [];
      fmaps = [];
      umask = 0o022;
      pgid = (match parent with Some q -> q.pgid | None -> pid);
      sigact = Hashtbl.create 8;
      fixed = [];
      (* a vfork/fork child runs in its parent's memory until it execs *)
      space = (match parent with Some q -> q.space | None -> 0);
      gspace = (match parent with Some q -> q.gspace | None -> None);
      owned_space = None;
      hvm = (match parent with Some q -> q.hvm | None -> None);
    }
  in
  Hashtbl.replace procs pid p;
  p

let new_thread ?tid p ctx =
  let tid = match tid with Some t -> t | None -> incr next_pid; !next_pid in
  let th = { tid; proc = p; ctx; clear_tid = 0; alive = true; sigmask = 0; altstack = (0, 2, 0); pending = []; interrupt = None } in
  p.threads <- th :: p.threads;
  th

(* ---------------- exec ---------------- *)

let close_cloexec p =
  Hashtbl.filter_map_inplace (fun _ f -> if f.cloexec then (obj_close f.obj; None) else Some f) p.fds

let builtin_of_node (n : Vfs.node) = match n.kind with Builtin b -> Some b | _ -> None

(* Resolve an executable path (PATH lookup when no slash). *)
let find_exec p env path =
  if String.contains path '/' then Vfs.lookup ~cwd:p.cwd path |> Option.map (fun n -> (n, Vfs.normalize ~cwd:p.cwd path))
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
      let lookup = { p with cwd } in
      match find_exec lookup envl prog with
      | Some ({ kind = File _; mode; _ } as node, full) when mode land 0o111 <> 0 ->
          Lwt.catch (fun () -> Elf.head node 4) (fun _ -> Lwt.return "") >>= fun head ->
          if head <> "\127ELF" then Lwt.return_none
          else begin
            let* input = match stdin with Some f -> f () >|= Option.some | None -> Lwt.return_none in
            let c = new_proc ~parent:p () in
            (* its own address space from the start, like init: the shell's
               process may still share its parent's (a vfork child) *)
            c.space <- 0; c.gspace <- None; c.hvm <- None; c.owned_space <- None;
            c.cwd <- Vfs.normalize ~cwd:"/" cwd;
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
            let th = new_thread ~tid:c.pid c (Guest.ctx_new ()) in
            if !trace then Log.info (fun m -> m "[%d] shell runs %s as [%d]" p.pid (String.concat " " argv) c.pid);
            let* r = !do_execve_ref th full argv envl in
            if r < 0 then begin
              proc_exit c ((126 land 0xff) lsl 8);
              c.reaped <- true;
              Hashtbl.remove procs c.pid;
              err (Printf.sprintf "sh: %s: cannot execute (errno %d)\n" prog (-r)) >|= fun () -> Some 126
            end
            else begin
              if c.threads <> [] then !spawn_thread_ref th;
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
              let rec exited () = match c.status with Some st -> Lwt.return st | None -> Lwt_condition.wait changed >>= exited in
              let finish () =
                (* the shell gave up on it (timeout, an interrupted turn) *)
                if c.status = None then proc_exit c 9;
                po.readers <- 0; pe.readers <- 0;
                c.reaped <- true;
                Hashtbl.remove procs c.pid;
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
  p.cwd <- cwd;
  let o = Buffer.create 256 and e = Buffer.create 256 in
  let add b s = Buffer.add_string b s; Lwt.return_unit in
  let envl = List.filter_map (fun x -> match String.index_opt x '=' with Some i -> Some (String.sub x 0 i, String.sub x (i + 1) (String.length x - i - 1)) | None -> None) env in
  Lwt.finalize
    (fun () -> spawn_program p ~cwd ~env:(List.rev envl) argv ~stdin:(Some (fun () -> Lwt.return "")) ~out:(add o) ~err:(add e))
    (fun () -> p.status <- Some 0; p.reaped <- true; Hashtbl.remove procs p.pid; Lwt.return_unit)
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
  let io = Shell.make_io ~spawn:(spawn_program p) ~read:io_read ~write:io_write ~cwd:p.cwd ~env:envl ~action:!action_hook () in
  Lwt.async (fun () ->
      Lwt.catch (fun () -> Shell.run io (name :: List.tl argv)) (fun _ -> Lwt.return 2) >|= fun rc ->
      if !trace then Log.info (fun m -> m "[%d] builtin %s exited %d" p.pid name rc);
      proc_exit p ((rc land 0xff) lsl 8))

let rec do_execve th path argv env : int Lwt.t =
  let p = th.proc in
  match find_exec p env path with
  | None -> Lwt.return (-enoent)
  | Some (node, full) -> (
      match builtin_of_node node with
      | Some name ->
          (* the process becomes an OCaml builtin; its guest threads end *)
          List.iter (fun t -> t.alive <- false) p.threads;
          p.threads <- [];
          close_cloexec p;
          p.exe <- full;
          p.cmdline <- argv;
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
                let old_maps = p.maps in
                p.maps <- [];
                leave_fixed p;
                drop_space p;
                (* from here on the process lives in its new image *)
                Guest.with_space None @@ fun () ->
                let* img = Elf.load ~claim:(claim_fixed p) ~resolve:(fun s -> Vfs.lookup ~cwd:"/" s) node in
                List.iter (fun (a, l) -> add_map p a l) img.maps;
                (* file-backed: MADV_DONTNEED must not zero these *)
                p.fmaps <- img.maps @ List.map (fun (a, l, _) -> (a, l)) img.fixed;
                let sp, (sb, sl) = Elf.setup_stack img ~argv ~envp:env ~execfn:full in
                add_map p sb sl;
                (* Linux/arm64 provides a signal return trampoline when libc
                   leaves SA_RESTORER unset. glibc relies on this; musl normally
                   supplies its own. Keep it in this image's owned mappings. *)
                let sr = match Mem.alloc 4096 with Some a -> a | None -> raise (Elf.Bad "out of memory for signal trampoline") in
                add_map p sr 4096;
                Guest.poke sr "\x68\x11\x80\xd2\x01\x00\x00\xd4"; (* mov x8,#139; svc #0 *)
                Guest.sync_icache ();
                p.sigreturn_pc <- sr;
                ignore old_maps;
                (* the calling thread becomes the only thread *)
                List.iter (fun t -> if t != th then t.alive <- false) p.threads;
                p.threads <- [ th ];
                close_cloexec p;
                p.exe <- full;
                p.cmdline <- argv;
                p.env <- env;
                p.brk_lo <- Mem.round_up img.brk;
                p.brk <- p.brk_lo;
                p.brk_hi <- p.brk_lo;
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
    p.exe <- parent.exe;
    p.cmdline <- parent.cmdline;
    p.env <- parent.env;
    p.umask <- parent.umask;
    p.brk_lo <- parent.brk_lo; p.brk <- parent.brk; p.brk_hi <- parent.brk_hi;
    Hashtbl.iter (fun n f -> obj_open f.obj; Hashtbl.replace p.fds n { obj = f.obj; cloexec = f.cloexec }) parent.fds;
    let t = new_thread ~tid:p.pid p ctx in
    t.sigmask <- th.sigmask;
    if flags land clone_vm = 0 || flags land clone_vfork <> 0 then t.altstack <- th.altstack;
    if flags land clone_parent_settid <> 0 then Guest.set_u32 ptid p.pid;
    if flags land clone_child_settid <> 0 then Guest.set_u32 ctid p.pid;
    if flags land clone_child_cleartid <> 0 then t.clear_tid <- ctid;
    (* Without CLONE_VM the child would need its own copy of memory; we run it
       vfork-style and save/restore the parent's stack page range so that the
       child's writes to the shared stack do not corrupt the parent. *)
    let cow_ok =
      match (parent.hvm, parent.gspace) with
      | None, _ -> parent.space = 0
      | Some ph, Some g -> g.Guest.lo = g.Guest.hi && ph.cow = (0, 0) && ph.parent_pages = None (* no private remap *)
      | Some _, None -> false
    in
    let cow = flags land clone_vm = 0 && cow_ok && make_cow_child ~parent p in
    let saved =
      if flags land clone_vm = 0 && not cow then begin
        let sp = Guest.get th.ctx Guest.r_sp in
        let stack = List.find_opt (fun (s, n) -> sp >= s && sp < s + n) parent.maps in
        match stack with
        | Some (s, n) -> let lo = max s (sp - 4096) in Some (lo, Guest.peek lo (s + n - lo))
        | None -> None
      end
      else None
    in
    let waiter, u = Lwt.wait () in
    p.vfork_waiter <- Some u;
    !spawn_thread_ref t;
    if flags land (clone_vfork lor clone_vm) <> 0 || saved <> None then
      waiter >|= fun () ->
      (match saved with Some (lo, data) -> Guest.poke lo data | None -> ());
      p.pid
    else Lwt.return p.pid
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

let sa_onstack = 0x08000000 and sa_restorer = 0x04000000 and sa_nodefer = 0x40000000
and sa_resethand = 0x80000000

let sigaction p signo =
  match Hashtbl.find_opt p.sigact signo with
  | None -> (0, 0, 0, 0)
  | Some s ->
      let g o = Int64.to_int (String.get_int64_le s o) in
      (g 0, g 8, g 16, g 24)

let uc_off = 128 (* ucontext within the frame *)
let mc_off = uc_off + 176 (* sigcontext within the frame *)
let fp_off = mc_off + 288 (* fpsimd_context *)
let frame_size = 1184

(* Returns false when the signal has no handler (caller applies the default). *)
let deliver th signo ~code ~addr =
  let p = th.proc in
  let handler, flags, restorer, mask = sigaction p signo in
  if handler = 0 || handler = 1 then false
  else begin
    let r i = Guest.get th.ctx i in
    let ss_sp, ss_flags, ss_size = th.altstack in
    let sp = r Guest.r_sp in
    let on_alt = ss_flags land 2 = 0 && ss_size > 0 && sp >= ss_sp && sp < ss_sp + ss_size in
    let top =
      if flags land sa_onstack <> 0 && ss_flags land 2 = 0 && ss_size > 0 && not on_alt then ss_sp + ss_size
      else sp
    in
    let f = (top - frame_size) land lnot 15 in
    Guest.memset f 0 frame_size;
    (* siginfo *)
    Guest.set_u32 f signo;
    Guest.set_u32 (f + 8) code;
    Guest.set_u64 (f + 16) addr;
    (* ucontext *)
    Guest.set_u64 (f + uc_off + 16) ss_sp;
    Guest.set_u32 (f + uc_off + 24) (if on_alt then 1 else ss_flags);
    Guest.set_u64 (f + uc_off + 32) ss_size;
    Guest.set_u64 (f + uc_off + 40) th.sigmask;
    (* sigcontext *)
    Guest.set_u64 (f + mc_off) addr;
    for i = 0 to 30 do Guest.set_u64 (f + mc_off + 8 + (8 * i)) (r i) done;
    Guest.set_u64 (f + mc_off + 256) sp;
    Guest.set_u64 (f + mc_off + 264) (r Guest.r_pc);
    Guest.set_u64 (f + mc_off + 272) (r Guest.r_pstate);
    (* fpsimd_context: magic, size, fpsr, fpcr, v0..v31 *)
    Guest.set_u32 (f + fp_off) 0x46508001;
    Guest.set_u32 (f + fp_off + 4) 528;
    Guest.set_u32 (f + fp_off + 8) (r 36);
    Guest.set_u32 (f + fp_off + 12) (r 35);
    Guest.memmove (f + fp_off + 16) (th.ctx + 320) 512;
    (* frame record for unwinders *)
    let fr = f + frame_size - 16 in
    Guest.set_u64 fr (r 29);
    Guest.set_u64 (fr + 8) (r Guest.r_pc);
    th.sigmask <- th.sigmask lor mask lor (if flags land sa_nodefer = 0 then 1 lsl (signo - 1) else 0);
    if flags land sa_resethand <> 0 then Hashtbl.remove p.sigact signo;
    Guest.set th.ctx 0 signo;
    Guest.set th.ctx 1 f;
    Guest.set th.ctx 2 (f + uc_off);
    Guest.set th.ctx 29 fr;
    Guest.set th.ctx 30 (if flags land sa_restorer <> 0 then restorer else p.sigreturn_pc);
    Guest.set th.ctx Guest.r_sp f;
    Guest.set th.ctx Guest.r_pc handler;
    true
  end

let sigreturn th =
  let f = Guest.get th.ctx Guest.r_sp in
  for i = 0 to 30 do Guest.set th.ctx i (Guest.get_u64 (f + mc_off + 8 + (8 * i))) done;
  Guest.set th.ctx Guest.r_sp (Guest.get_u64 (f + mc_off + 256));
  Guest.set th.ctx Guest.r_pc (Guest.get_u64 (f + mc_off + 264));
  Guest.set th.ctx Guest.r_pstate ((Guest.get_u64 (f + mc_off + 272) land 0xf0000000) lor 0x3c4);
  if Guest.get_u32 (f + fp_off) = 0x46508001 then begin
    Guest.set th.ctx 36 (Guest.get_u32 (f + fp_off + 8));
    Guest.set th.ctx 35 (Guest.get_u32 (f + fp_off + 12));
    Guest.memmove (th.ctx + 320) (f + fp_off + 16) 512
  end;
  th.sigmask <- Guest.get_u64 (f + uc_off + 40)

(* Deliver one pending, unmasked asynchronous signal, if any. *)
let deliver_pending th =
  match List.find_opt (fun s -> th.sigmask land (1 lsl (s - 1)) = 0 || s = 9) th.pending with
  | None -> ()
  | Some s ->
      th.pending <- List.filter (( <> ) s) th.pending;
      if not (deliver th s ~code:(-6) ~addr:0) then begin
        let handler, _, _, _ = sigaction th.proc s in
        (* default actions: ignore SIGCHLD/SIGWINCH/SIGURG/SIGCONT, else terminate *)
        if handler = 0 && not (List.mem s [ 17; 28; 23; 18 ]) then proc_exit th.proc s
      end


(* sockaddr_in / sockaddr_in6 (v4-mapped) <-> dotted quad *)
let read_sockaddr a =
  if a = 0 then None
  else
    let fam = Guest.get_u32 a land 0xffff in
    let port = let b = Guest.peek (a + 2) 2 in (Char.code b.[0] lsl 8) lor Char.code b.[1] in
    let quad s o = Printf.sprintf "%d.%d.%d.%d" (Char.code s.[o]) (Char.code s.[o + 1]) (Char.code s.[o + 2]) (Char.code s.[o + 3]) in
    if fam = 2 then Some (quad (Guest.peek (a + 4) 4) 0, port)
    else if fam = 10 then
      let b = Guest.peek (a + 8) 16 in
      if String.sub b 0 12 = "\000\000\000\000\000\000\000\000\000\000\255\255" then Some (quad b 12, port)
      else if b = String.make 15 '\000' ^ "\001" then Some ("127.0.0.1", port)
      else None
    else None

let write_sockaddr domain a lenp ip port =
  if a <> 0 then begin
    let parts = List.map int_of_string (String.split_on_char '.' ip) in
    let pb = Printf.sprintf "%c%c" (Char.chr (port lsr 8)) (Char.chr (port land 255)) in
    let q = String.concat "" (List.map (fun x -> String.make 1 (Char.chr x)) parts) in
    if domain = 10 then begin
      Guest.memset a 0 28;
      Guest.set_u16 a 10;
      Guest.poke (a + 2) pb;
      Guest.poke (a + 8) ("\000\000\000\000\000\000\000\000\000\000\255\255" ^ q);
      if lenp <> 0 then Guest.set_u32 lenp 28
    end
    else begin
      Guest.memset a 0 16;
      Guest.set_u16 a 2;
      Guest.poke (a + 2) pb;
      Guest.poke (a + 4) q;
      if lenp <> 0 then Guest.set_u32 lenp 16
    end
  end

(* ---------------- the system call table ---------------- *)

let uname_buf a =
  let field i s = Guest.memset (a + (65 * i)) 0 65; Guest.poke (a + (65 * i)) s in
  List.iteri field [ "Linux"; "mirage"; "6.8.0-mirage"; "#1 SMP PREEMPT kykeon"; "aarch64"; "(none)" ]

let ret v = Lwt.return v
let nsys = Hashtbl.create 64

let syscall th nr : int Lwt.t =
  let p = th.proc in
  let a i = reg th i in
  let path_arg i =
    let s = Guest.cstring (a i) in
    if !trace then Log.info (fun m -> m "[%d/%d] sys %d path %S" p.pid th.tid nr s);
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
  match nr with
  (* --- files --- *)
  | 56 (* openat *) -> (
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
  | 57 (* close *) -> ret (close_fd p (a 0))
  | 63 (* read *) -> (
      match get_fd p (a 0) with None -> ret (-ebadf) | Some f -> obj_read th f.obj (a 1) (a 2))
  | 64 (* write *) -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          let data = Guest.peek (a 1) (a 2) in
          if !trace && a 0 = 2 then Log.info (fun m -> m "[%d] stderr: %S" p.pid (String.sub data 0 (min 400 (String.length data))));
          obj_write th f.obj data)
  | 65 | 66 (* readv / writev *) -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          let iov = a 1 and cnt = a 2 in
          let rec go i acc =
            if i >= cnt then ret acc
            else
              let base = Guest.get_u64 (iov + (16 * i)) and len = Guest.get_u64 (iov + (16 * i) + 8) in
              if len = 0 then go (i + 1) acc
              else
                let* r =
                  if nr = 65 then obj_read th f.obj base len
                  else begin
                    let data = Guest.peek base len in
                    if !trace && a 0 = 2 then Log.info (fun m -> m "[%d] stderr: %S" p.pid (String.sub data 0 (min 400 len)));
                    obj_write th f.obj data
                  end
                in
                if r < 0 then ret (if acc > 0 then acc else r)
                else if r < len then ret (acc + r)
                else go (i + 1) (acc + r)
          in
          if nr = 66 then begin
            (* gather into one write so that tty output stays atomic *)
            let b = Buffer.create 256 in
            for i = 0 to cnt - 1 do
              let base = Guest.get_u64 (iov + (16 * i)) and len = Guest.get_u64 (iov + (16 * i) + 8) in
              if len > 0 then Buffer.add_string b (Guest.peek base len)
            done;
            obj_write th f.obj (Buffer.contents b)
          end
          else go 0 0)
  | 67 | 68 (* pread64 / pwrite64 *) -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Reg n; _ }; _ } ->
          if nr = 67 then Vfs.pread_guest n (a 3) (a 1) (a 2)
          else begin
            let data = Guest.peek (a 1) (a 2) in
            if Hashtbl.mem shared_maps n.ino then shared_mirror_write n.ino (a 3) data;
            Vfs.write_bytes n (a 3) (Bytes.of_string data) 0 (a 2)
          end
      | Some { obj = ({ k = (Null | Zero | Rand); _ } as o); _ } ->
          (* These Linux character devices accept positional I/O. Bun reads
             noninteractive stdin with pread even when fd 0 is /dev/null. *)
          if nr = 67 then obj_read th o (a 1) (a 2)
          else obj_write th o (Guest.peek (a 1) (a 2))
      | Some _ -> ret (-espipe)
      | None -> ret (-ebadf))
  | 62 (* lseek *) -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Reg n; _ } as o; _ } ->
          let base = match a 2 with 0 -> 0 | 1 -> o.pos | 2 -> Vfs.size n | _ -> -1 in
          if base < 0 then ret (-einval) else (o.pos <- base + a 1; ret o.pos)
      | Some { obj = { k = Dirh (_, snap); _ } as o; _ } -> o.pos <- a 1; if a 1 = 0 then snap := None; ret o.pos
      | Some { obj = { k = (Null | Zero | Rand); _ }; _ } -> ret 0
      | Some _ -> ret (-espipe)
      | None -> ret (-ebadf))
  | 61 (* getdents64 *) -> (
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
          let buf = a 1 and cap = a 2 in
          let off = ref 0 in
          let rec go () =
            if o.pos < Array.length ents then begin
              let name, node = ents.(o.pos) in
              let reclen = (19 + String.length name + 1 + 7) land lnot 7 in
              if !off + reclen <= cap then begin
                let e = buf + !off in
                Guest.memset e 0 reclen;
                Guest.set_u64 e node.Vfs.ino;
                Guest.set_u64 (e + 8) (o.pos + 1);
                Guest.set_u16 (e + 16) reclen;
                Guest.poke (e + 18) (String.make 1 (Char.chr (Vfs.dtype node)));
                Guest.poke (e + 19) name;
                off := !off + reclen;
                o.pos <- o.pos + 1;
                go ()
              end
            end
          in
          go ();
          ret (if !off = 0 && o.pos < Array.length ents then -einval else !off)
      | Some _ -> ret (-enotdir)
      | None -> ret (-ebadf))
  | 79 | 291 (* newfstatat / statx *) -> (
      let path = path_arg 1 in
      let flags = if nr = 79 then a 3 else a 2 in
      let out = if nr = 79 then a 2 else a 4 in
      let w = if nr = 79 then write_stat out else write_statx out in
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
  | 80 (* fstat *) -> (
      match get_fd p (a 0) with Some f -> write_stat (a 1) (stat_of_obj f.obj); ret 0 | None -> ret (-ebadf))
  | 48 | 439 (* faccessat / faccessat2 *) -> (
      let path = path_arg 1 in
      match dir_of p (a 0) path with
      | Error e -> ret e
      | Ok base ->
          let full = Vfs.normalize ~cwd:base path in
          if proc_file p full <> None then ret 0
          else (match Vfs.resolve ~cwd:"/" full with _ -> ret 0 | exception Vfs.Err e -> ret (-e)))
  | 78 (* readlinkat *) -> (
      let path = path_arg 1 in
      let reply s = let s = String.sub s 0 (min (String.length s) (a 3)) in Guest.poke (a 2) s; ret (String.length s) in
      match path with
      | "/proc/self/exe" | "/proc/thread-self/exe" -> reply p.exe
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
  | 17 (* getcwd *) ->
      let s = p.cwd ^ "\000" in
      if String.length s > a 1 then ret (-erange) else (Guest.poke (a 0) s; ret (String.length s))
  | 49 (* chdir *) -> (
      match Vfs.resolve ~cwd:p.cwd (path_arg 0) with
      | { kind = Dir _; _ }, canon -> p.cwd <- canon; ret 0
      | _ -> ret (-enotdir)
      | exception Vfs.Err e -> ret (-e))
  | 50 (* fchdir *) -> (
      match get_fd p (a 0) with Some { obj = { k = Dirh _; opath; _ }; _ } -> p.cwd <- opath; ret 0 | _ -> ret (-enotdir))
  | 34 (* mkdirat *) -> (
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
  | 35 (* unlinkat *) -> (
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
  | 38 | 276 (* renameat / renameat2 *) -> (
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
  | 36 (* symlinkat *) -> (
      let target = path_arg 0 and path = path_arg 2 in
      match dir_of p (a 1) path with
      | Error e -> ret e
      | Ok base -> (match Vfs.parent ~cwd:base path with dir, name -> Vfs.add dir name (Vfs.mk (Symlink target) 0o777); ret 0 | exception Vfs.Err e -> ret (-e)))
  | 37 (* linkat *) -> (
      let op = path_arg 1 and np = path_arg 3 in
      match (dir_of p (a 0) op, dir_of p (a 2) np) with
      | Ok ob, Ok nb -> (
          match (Vfs.resolve ~cwd:ob op, Vfs.parent ~cwd:nb np) with
          | (n, _), (nd, nn) -> Vfs.add nd nn n; ret 0
          | exception Vfs.Err e -> ret (-e))
      | Error e, _ | _, Error e -> ret e)
  | 46 (* ftruncate *) -> (
      match get_fd p (a 0) with Some { obj = { k = Reg n; _ }; _ } -> Vfs.truncate n (a 1) >|= fun () -> 0 | _ -> ret (-einval))
  | 52 | 53 | 54 | 55 | 88 | 82 | 83 | 81 | 223 (* chmod/chown/utimens/fsync/sync/fadvise *) -> ret 0
  | 43 | 44 (* statfs / fstatfs *) ->
      let b = a 1 in
      Guest.memset b 0 120;
      Guest.set_u64 b 0x01021994;
      Guest.set_u64 (b + 8) 4096;
      Guest.set_u64 (b + 16) 1_000_000;
      Guest.set_u64 (b + 24) 500_000;
      Guest.set_u64 (b + 32) 500_000;
      ret 0
  | 23 (* dup *) -> (
      match get_fd p (a 0) with Some f -> obj_open f.obj; ret (install_fd p f.obj) | None -> ret (-ebadf))
  | 24 (* dup3 *) -> (
      let o = a 0 and n = a 1 in
      if o = n then ret (-einval)
      else
        match get_fd p o with
        | None -> ret (-ebadf)
        | Some f ->
            ignore (close_fd p n);
            obj_open f.obj;
            Hashtbl.replace p.fds n { obj = f.obj; cloexec = a 2 land o_cloexec <> 0 };
            ret n)
  | 25 (* fcntl *) -> (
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
  | 59 (* pipe2 *) ->
      let pp = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
      let ce = a 1 land o_cloexec <> 0 and nb = a 1 land o_nonblock in
      let r = install_fd ~cloexec:ce p (mkobj ~fl:nb (PipeR pp)) in
      let w = install_fd ~cloexec:ce p (mkobj ~fl:(o_wronly lor nb) (PipeW pp)) in
      Guest.set_u32 (a 0) r;
      Guest.set_u32 (a 0 + 4) w;
      ret 0
  | 29 (* ioctl *) -> (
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
  | 19 (* eventfd2 *) ->
      let fl = a 1 in
      ret (install_fd ~cloexec:(fl land o_cloexec <> 0) p (mkobj ~fl:(fl land o_nonblock) (Event { cnt = a 0; sema = fl land 1 <> 0; egen = 0 })))
  | 85 (* timerfd_create *) ->
      ret (install_fd ~cloexec:(a 1 land o_cloexec <> 0) p (mkobj ~fl:(a 1 land o_nonblock) (Timer { next = 0; interval = 0; ticks = 0 })))
  | 86 (* timerfd_settime *) -> (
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
  | 87 (* timerfd_gettime *) -> Guest.memset (a 1) 0 32; ret 0
  | 279 (* memfd_create *) ->
      let n = Vfs.new_file "" in
      ret (install_fd ~cloexec:(a 1 land 1 <> 0) p (mkobj ~path:("/memfd:" ^ path_arg 0) (Reg n)))
  | 71 (* sendfile *) -> ret (-einval)
  (* --- epoll / poll --- *)
  | 20 (* epoll_create1 *) -> ret (install_fd ~cloexec:(a 0 land o_cloexec <> 0) p (mkobj (Epoll (Hashtbl.create 8))))
  | 21 (* epoll_ctl *) -> (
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
  | 22 | 441 (* epoll_pwait / epoll_pwait2 *) -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Epoll h; _ }; _ } -> (
          let evaddr = a 1 and maxev = a 2 in
          let timeout_ns =
            if nr = 22 then (let t = s32 (a 3) in if t < 0 then None else Some (t * 1_000_000))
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
  | 73 (* ppoll *) -> (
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
  | 72 (* pselect6 *) -> (
      (* only used as a sleep in practice *)
      match ts_ns (a 4) with
      | Some t -> sleep_ns t >|= fun () -> 0
      | None -> ret (-enosys))
  (* --- memory --- *)
  | 214 (* brk *) ->
      let want = a 0 in
      if want = 0 || want < p.brk_lo then ret p.brk
      else begin
        let want_hi = Mem.round_up want in
        if want_hi <= p.brk_hi then (p.brk <- want; ret p.brk)
        else if Mem.is_free p.brk_hi (want_hi - p.brk_hi) && Mem.reserve_at p.brk_hi (want_hi - p.brk_hi) then begin
          add_map p p.brk_hi (want_hi - p.brk_hi);
          p.brk_hi <- want_hi;
          p.brk <- want;
          ret p.brk
        end
        else ret p.brk
      end
  | 222 (* mmap *) -> (
      let addr = a 0 and len = a 1 and flags = a 3 and fd = s32 (a 4) and off = a 5 in
      if len <= 0 then ret (-einval)
      else
        let len' = Mem.round_up len in
        let fixed = flags land 0x10 <> 0 || flags land 0x100000 <> 0 in
        let anon = flags land 0x20 <> 0 in
        let prot = a 2 in
        let high_ok = anon && flags land 3 <> 1 in
        if high_ok && fixed && addr >= Guest.high_base then begin
          (* (re)map inside a high reservation: fresh zero pages *)
          let h = ensure_hvm p in
          hvm_release h p.space addr len';
          if not (in_resv h addr && in_resv h (addr + len' - 1)) then h.resv <- (addr, len') :: h.resv;
          ret addr
        end
        (* a hint inside an existing mapping is not honoured (Linux picks
           another address; V8 relies on it to keep its trusted space out
           of its sandbox) *)
        else if high_ok && (not fixed) && (len' >= 0x4000_0000 || (prot = 0 && len' >= 0x400_0000)) then begin
          (* a big reservation: high, demand-paged virtual memory *)
          let h = ensure_hvm p in
          let va = (h.next_va + 0x1f_ffff) land lnot 0x1f_ffff in
          if va + len' > Guest.high_top then ret (-enomem)
          else begin
            h.next_va <- va + len';
            h.resv <- (va, len') :: h.resv;
            if !trace then Log.info (fun m -> m "[%d] high reservation %#x-%#x" p.pid va (va + len'));
            ret va
          end
        end
        else
        let shared_file =
          if flags land 3 = 1 && flags land 0x20 = 0 && fd >= 0 then
            match get_fd p fd with Some { obj = { k = Reg n; _ }; _ } -> Some n | _ -> None
          else None
        in
        match shared_file with
        | Some n when not fixed -> (
            match shared_lookup n.ino off len' with
            | Some addr -> ret addr
            | None -> (
                match Mem.alloc len' with
                | None -> ret (-enomem)
                | Some m ->
                    Hashtbl.replace shared_maps n.ino ((off, len', m) :: Option.value ~default:[] (Hashtbl.find_opt shared_maps n.ino));
                    Vfs.pread_guest n off m len >|= fun _ -> m))
        | _ ->
        let where =
          if fixed then (if Mem.reserve_at addr len' then Some addr else None)
          else if addr <> 0 && Mem.is_free (Mem.round_down addr) len' then (if Mem.reserve_at addr len' then Some (Mem.round_down addr) else None)
          else Mem.alloc len'
        in
        match where with
        | None -> ret (-enomem)
        | Some m -> (
            if fixed then begin remove_range p m len'; ignore (Mem.reserve_at m len') end;
            add_map p m len';
            if flags land 0x20 <> 0 || fd < 0 then ret m
            else
              match get_fd p fd with
              | Some { obj = { k = Reg n; _ }; _ } ->
                  p.fmaps <- (m, len') :: p.fmaps;
                  Vfs.pread_guest n off m len >|= fun _ -> Guest.sync_icache (); m
              | _ -> ret m))
  | 215 (* munmap *) when a 0 >= Guest.high_base -> (
      match p.hvm with
      | Some h -> let l = Mem.round_up (a 1) in hvm_release h p.space (a 0) l; resv_remove h (a 0) l; ret 0
      | None -> ret (-einval))
  | 233 (* madvise *) when a 0 >= Guest.high_base -> (
      match (p.hvm, a 2) with
      | Some h, (4 | 8 | 9) (* DONTNEED, FREE, REMOVE *) -> hvm_release h p.space (a 0) (Mem.round_up (a 1)); ret 0
      | _ -> ret 0)
  | 216 (* mremap *) when a 0 >= Guest.high_base -> ret (-enomem)
  | 215 (* munmap *) ->
      let a0 = Mem.round_down (a 0) in
      let is_shared = Hashtbl.fold (fun _ l acc -> acc || List.exists (fun (_, fl, ad) -> a0 >= ad && a0 < ad + fl) l) shared_maps false in
      if not is_shared then remove_range p a0 (Mem.round_up (a 1));
      ret 0
  | 216 (* mremap *) -> (
      let old = a 0 and olen = Mem.round_up (a 1) and nlen = Mem.round_up (a 2) and flags = a 3 in
      match List.find_opt (fun (s, n) -> old >= s && old + olen <= s + n) p.maps with
      | None -> ret (-efault)
      | Some _ ->
          if nlen <= olen then (remove_range p (old + nlen) (olen - nlen); ret old)
          else if Mem.is_free (old + olen) (nlen - olen) then (ignore (Mem.reserve_at (old + olen) (nlen - olen)); add_map p (old + olen) (nlen - olen); ret old)
          else if flags land 1 = 0 then ret (-enomem)
          else (
            match Mem.alloc nlen with
            | None -> ret (-enomem)
            | Some m -> Guest.memmove m old olen; add_map p m nlen; remove_range p old olen; ret m))
  | 233 when a 2 = 4 ->
      (* MADV_DONTNEED: anonymous pages read back as zero; private file pages
         read back from the file, which (unmodified) is what they hold *)
      let lo = Mem.round_down (a 0) in
      let hi = lo + Mem.round_up (a 1) in
      let pieces =
        List.fold_left
          (fun acc (fs, fl) ->
            let fe = fs + fl in
            List.concat_map (fun (x, y) -> if fe <= x || fs >= y then [ (x, y) ] else (if x < fs then [ (x, fs) ] else []) @ if y > fe then [ (fe, y) ] else []) acc)
          [ (lo, hi) ] p.fmaps
      in
      List.iter (fun (x, y) -> Guest.memset x 0 (y - x)) pieces;
      ret 0
  | 436 (* close_range *) ->
      let lo = u32 (a 0) and hi = u32 (a 1) and cloexec = a 2 land 4 <> 0 in
      let fds = Hashtbl.fold (fun n _ acc -> if n >= lo && n <= hi then n :: acc else acc) p.fds [] in
      List.iter (fun n -> if cloexec then (Hashtbl.find p.fds n).cloexec <- true else ignore (close_fd p n)) fds;
      ret 0
  | 32 (* flock *) -> ret (if get_fd p (a 0) = None then -ebadf else 0)
  | 226 | 227 | 233 | 232 | 228 | 229 | 230 | 231 (* mprotect, msync, madvise, mincore, mlock... *) ->
      if nr = 226 then Guest.sync_icache ();
      ret 0
  (* --- processes and threads --- *)
  | 220 (* clone *) -> do_clone th (a 0) (a 1) (a 2) (a 3) (a 4)
  | 435 (* clone3 *) -> ret (-enosys)
  | 221 (* execve *) ->
      let path = path_arg 0 and argv = Guest.cstring_array (a 1) and env = Guest.cstring_array (a 2) in
      if !trace then Log.info (fun m -> m "[%d] execve %s %s" p.pid path (String.concat " " argv));
      do_execve th path argv env >|= fun r -> if r = 0 then min_int else r
  | 93 (* exit *) ->
      thread_exit th;
      if th.proc.threads = [] then proc_exit th.proc ((a 0 land 0xff) lsl 8);
      ret min_int
  | 94 (* exit_group *) -> proc_exit p ((a 0 land 0xff) lsl 8); ret min_int
  | 260 (* wait4 *) -> (
      let want = s32 (a 0) and status = a 1 and opts = a 2 in
      let mine c = c.ppid = p.pid && not c.reaped && (want = -1 || want = c.pid || (want = 0 && c.pgid = p.pgid) || (want < -1 && c.pgid = -want)) in
      let children () = Hashtbl.fold (fun _ c acc -> if mine c then c :: acc else acc) procs [] in
      if children () = [] then ret (-echild)
      else
        let find () = List.find_opt (fun c -> c.status <> None) (children ()) in
        let reap c =
          c.reaped <- true;
          Hashtbl.remove procs c.pid;
          if status <> 0 then Guest.set_u32 status (Option.get c.status);
          c.pid
        in
        match find () with
        | Some c -> ret (reap c)
        | None when opts land 1 <> 0 -> ret 0
        | None -> (
            wait_until th find >>= function `Ok c -> ret (reap c) | _ -> ret (-eintr)))
  | 95 (* waitid *) -> ret (-enosys)
  | 96 (* set_tid_address *) -> th.clear_tid <- a 0; ret th.tid
  | 99 | 100 (* set/get_robust_list *) -> ret 0
  | 293 (* rseq *) -> ret (-enosys)
  | 172 -> ret p.pid
  | 173 -> ret p.ppid
  | 178 -> ret th.tid
  | 174 | 175 | 176 | 177 -> ret 1000
  | 146 | 147 | 143 | 144 | 145 | 149 | 151 | 152 | 159 (* set*id / setgroups *) -> ret 0
  | 148 | 150 (* getresuid / getresgid *) -> List.iter (fun i -> if a i <> 0 then Guest.set_u32 (a i) 1000) [ 0; 1; 2 ]; ret 0
  | 158 (* getgroups *) -> if a 0 > 0 then Guest.set_u32 (a 1) 1000; ret 1
  | 154 (* setpgid *) -> (let pid = if a 0 = 0 then p.pid else a 0 in match Hashtbl.find_opt procs pid with Some q -> q.pgid <- (if a 1 = 0 then pid else a 1); ret 0 | None -> ret (-esrch))
  | 155 (* getpgid *) -> (match Hashtbl.find_opt procs (if a 0 = 0 then p.pid else a 0) with Some q -> ret q.pgid | None -> ret (-esrch))
  | 156 -> ret 1 (* getsid *)
  | 157 (* setsid *) -> p.pgid <- p.pid; ret p.pid
  | 166 (* umask *) -> let o = p.umask in p.umask <- a 0 land 0o777; ret o
  | 167 (* prctl *) -> (match a 0 with 15 | 16 | 38 | 4 | 3 | 36 | 1 | 59 | 0x53564d41 -> ret 0 | _ -> ret (-einval))
  | 129 | 131 | 130 (* kill / tgkill / tkill *) -> (
      let pid, signo = if nr = 131 then (a 1, a 2) else (s32 (a 0), a 1) in
      if signo = 0 then ret (if Hashtbl.mem procs pid || List.exists (fun t -> t.tid = pid) p.threads then 0 else -esrch)
      else
        match Hashtbl.find_opt procs pid with
        | Some q when q != p && List.mem signo [ 1; 2; 9; 15; 3; 6 ] ->
            (* no signal handlers in other processes: default action = terminate *)
            proc_exit q signo; ret 0
        | Some _ | None -> (
            (* queue for a thread of ours: the named one (tgkill/tkill) or any *)
            let target =
              if nr = 129 then (if pid = p.pid || pid = 0 then List.nth_opt (List.rev p.threads) 0 else None)
              else List.find_opt (fun t -> t.tid = pid) p.threads
            in
            match target with
            | Some t ->
                if not (List.mem signo t.pending) then t.pending <- t.pending @ [ signo ];
                (match t.interrupt with Some f -> f () | None -> ());
                notify ();
                ret 0
            | None -> ret (-esrch)))
  | 134 (* rt_sigaction *) ->
      let signo = a 0 in
      if a 2 <> 0 then (match Hashtbl.find_opt p.sigact signo with Some s -> Guest.poke (a 2) s | None -> Guest.memset (a 2) 0 32);
      if a 1 <> 0 then Hashtbl.replace p.sigact signo (Guest.peek (a 1) 32);
      ret 0
  | 135 (* rt_sigprocmask *) when a 0 > 2 ->
      (* an invalid how: Linux reads the set first, so EFAULT for an
         unreadable one, else EINVAL; libunwind probes addresses this way *)
      let addr = a 1 in
      ret (if addr <> 0 && (addr < 0x10000 || (addr >= !Mem.hi && addr < Guest.high_base)) then -efault else -einval)
  | 135 (* rt_sigprocmask *) ->
      if a 2 <> 0 then Guest.set_u64 (a 2) th.sigmask;
      if a 1 <> 0 then begin
        let s = Guest.get_u64 (a 1) in
        th.sigmask <- (match a 0 with 0 -> th.sigmask lor s | 1 -> th.sigmask land lnot s | _ -> s)
      end;
      ret 0
  | 132 (* sigaltstack *) ->
      let osp, ofl, osz = th.altstack in
      if a 1 <> 0 then (Guest.set_u64 (a 1) osp; Guest.set_u32 (a 1 + 8) ofl; Guest.set_u32 (a 1 + 12) 0; Guest.set_u64 (a 1 + 16) osz);
      if a 0 <> 0 then th.altstack <- (Guest.get_u64 (a 0), Guest.get_u32 (a 0 + 8), Guest.get_u64 (a 0 + 16));
      ret 0
  | 133 (* rt_sigsuspend *) -> (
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
  | 136 (* rt_sigpending *) -> Guest.set_u64 (a 0) 0; ret 0
  | 137 (* rt_sigtimedwait *) -> (match ts_ns (a 2) with Some t -> sleep_ns t >|= fun () -> -eagain | None -> sleep_ns 1_000_000_000 >|= fun () -> -eintr)
  | 139 (* rt_sigreturn *) -> sigreturn th; ret min_int
  (* --- time --- *)
  | 113 (* clock_gettime *) ->
      let ns = match a 0 with 0 | 8 | 11 | 5 -> int_of_float (real_s () *. 1e9) | _ -> mono_ns () in
      write_ts (a 1) ns;
      ret 0
  | 114 (* clock_getres *) -> if a 1 <> 0 then write_ts (a 1) 1; ret 0
  | 169 (* gettimeofday *) ->
      let t = real_s () in
      if a 0 <> 0 then (Guest.set_u64 (a 0) (int_of_float t); Guest.set_u64 (a 0 + 8) (int_of_float ((t -. Float.of_int (int_of_float t)) *. 1e6)));
      ret 0
  | 101 (* nanosleep *) -> (
      match ts_ns (a 0) with
      | Some t -> wait_until ~deadline:(mono_ns () + t) th (fun () -> None) >|= (function `Intr -> -eintr | _ -> 0)
      | None -> ret (-efault))
  | 115 (* clock_nanosleep *) -> (
      match ts_ns (a 2) with
      | Some t ->
          let rel = if a 1 land 1 <> 0 then (if a 0 = 1 || a 0 = 4 || a 0 = 7 then t - mono_ns () else t - int_of_float (real_s () *. 1e9)) else t in
          wait_until ~deadline:(mono_ns () + rel) th (fun () -> None) >|= (function `Intr -> -eintr | _ -> 0)
      | None -> ret (-efault))
  | 124 (* sched_yield *) -> Lwt.pause () >|= fun () -> 0
  | 122 | 118 | 119 | 120 | 121 | 140 | 141 (* sched_*, priorities *) -> ret 0
  | 123 (* sched_getaffinity *) -> Guest.memset (a 2) 0 (min (a 1) 128); Guest.set_u64 (a 2) 1; ret 8
  | 98 (* futex *) -> (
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
  | 160 (* uname *) -> uname_buf (a 0); ret 0
  | 163 | 261 (* getrlimit / prlimit64 *) ->
      let res, out = if nr = 163 then (a 0, a 1) else (a 1, a 3) in
      if out <> 0 then begin
        let cur, max = match res with 3 -> (8 lsl 20, -1) | 7 -> (4096, 4096) | _ -> (-1, -1) in
        Guest.set_u64 out cur; Guest.set_u64 (out + 8) max
      end;
      ret 0
  | 164 -> ret 0 (* setrlimit *)
  | 165 (* getrusage *) -> Guest.memset (a 1) 0 144; ret 0
  | 153 (* times *) -> if a 0 <> 0 then Guest.memset (a 0) 0 32; ret (mono_ns () / 10_000_000)
  | 179 (* sysinfo *) ->
      let b = a 0 in
      Guest.memset b 0 112;
      Guest.set_u64 b (mono_ns () / 1_000_000_000);
      Guest.set_u64 (b + 32) 3_221_225_472;
      Guest.set_u64 (b + 40) (Mem.total_free ());
      Guest.set_u32 (b + 104) 1;
      ret 0
  | 278 (* getrandom *) -> Guest.poke (a 0) (Mirage_crypto_rng.generate (a 1)); ret (a 1)
  (* --- sockets: only AF_UNIX socketpair so far; see DESIGN.md --- *)
  | 199 (* socketpair *) ->
      let x = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } and y = { pbuf = Buffer.create 4096; readers = 1; writers = 1; pgen = 0 } in
      let ce = a 1 land o_cloexec <> 0 and nb = a 1 land o_nonblock in
      let s0 = install_fd ~cloexec:ce p (mkobj ~fl:(o_rdwr lor nb) (Sockpair { rx = x; tx = y; creator_pid = p.pid })) in
      let s1 = install_fd ~cloexec:ce p (mkobj ~fl:(o_rdwr lor nb) (Sockpair { rx = y; tx = x; creator_pid = p.pid })) in
      Guest.set_u32 (a 3) s0; Guest.set_u32 (a 3 + 4) s1;
      ret 0
  | 198 (* socket *) -> (
      let domain = a 0 and ty = a 1 land 0xf in
      if (domain <> 2 && domain <> 10) || (ty <> 1 && ty <> 2) then ret (-eafnosupport)
      else
        let k = { domain; stype = ty; flow = None; connecting = false; rx = Buffer.create 4096; eof = false; serr = 0;
                  lport = 0; peer = None; udpq = Queue.create (); wq = Lwt.return_unit; sgen = 0 } in
        ret (install_fd ~cloexec:(a 1 land o_cloexec <> 0) p (mkobj ~fl:(o_rdwr lor (a 1 land o_nonblock)) (Sock k))))
  | 203 (* connect *) -> (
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
                Log.info (fun m -> m "[%d] connect to %s:%d denied by egress policy" p.pid ip port);
                ret (-eacces)
            | Some net ->
                k.connecting <- true;
                k.peer <- Some (ip, port);
                if !trace then Log.info (fun m -> m "[%d] connect %s:%d" p.pid ip port);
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
                      Log.info (fun m -> m "[%d] connect %s:%d failed: %s" p.pid ip port e);
                      k.connecting <- false;
                      k.serr <- econnrefused;
                      notify ();
                      -econnrefused
                in
                if fl land o_nonblock <> 0 then (Lwt.async (fun () -> conn >|= ignore); ret (-115 (* EINPROGRESS *)))
                else conn)
      | Some { obj = { k = Sock _; _ }; _ }, None -> ret (-eafnosupport)
      | Some _, _ -> ret (-enotsock))
  | 200 (* bind *) -> (
      match (get_fd p (a 0), read_sockaddr (a 1)) with
      | Some { obj = { k = Sock k; _ }; _ }, Some (_, port) -> if port <> 0 then k.lport <- port; ret 0
      | Some { obj = { k = Sock _; _ }; _ }, None -> ret 0
      | Some _, _ -> ret (-enotsock)
      | None, _ -> ret (-ebadf))
  | 204 | 205 (* getsockname / getpeername *) -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sockpair _; _ }; _ } ->
          (* An unnamed AF_UNIX socketpair has a family-only sockaddr.
             CPython queries it when wrapping each returned descriptor. *)
          if Guest.get_u32 (a 2) >= 2 then Guest.set_u16 (a 1) 1;
          Guest.set_u32 (a 2) 2;
          ret 0
      | Some { obj = { k = Sock k; _ }; _ } ->
          let ip, port =
            if nr = 204 then ((match !Net.stack with Some n -> n.local_ip () | None -> "0.0.0.0"), if k.lport = 0 then 40000 + (a 0) else k.lport)
            else Option.value k.peer ~default:("0.0.0.0", 0)
          in
          if nr = 205 && k.peer = None then ret (-107) else (write_sockaddr k.domain (a 1) (a 2) ip port; ret 0)
      | Some _ -> ret (-enotsock)
      | None -> ret (-ebadf))
  | 209 (* getsockopt *) -> (
      match get_fd p (a 0) with
      | Some { obj = { k = Sockpair s; _ }; _ } ->
          let values = match (a 1, a 2) with
            | (1, 3) | (1, 39) -> Some [1] (* SOCK_STREAM / AF_UNIX *)
            | (1, 4) | (1, 30) | (1, 38) -> Some [0] (* error, acceptconn, protocol *)
            | (1, 7) | (1, 8) -> Some [65536]
            (* Linux captures the creator's credentials when socketpair is
               created. They survive descriptor inheritance across fork. *)
            | (1, 17) -> Some [s.creator_pid; 1000; 1000] (* SO_PEERCRED *)
            | _ -> None in
          (match values with
          | None -> ret (-enoprotoopt)
          | Some _ when a 4 = 0 -> ret (-efault)
          | Some values ->
              let bytes = Bytes.create (4 * List.length values) in
              List.iteri (fun i v -> Bytes.set_int32_le bytes (4 * i) (Int32.of_int v)) values;
              let len = min (Guest.get_u32 (a 4)) (Bytes.length bytes) in
              if len > 0 && a 3 = 0 then ret (-efault)
              else begin
                if len > 0 then Guest.poke (a 3) (Bytes.sub_string bytes 0 len);
                Guest.set_u32 (a 4) len;
                ret 0
              end)
      | Some { obj = { k = Sock k; _ }; _ } ->
          let v = match (a 1, a 2) with (1, 4) -> let e = k.serr in k.serr <- 0; e | (1, 3) -> k.stype | (1, 7) | (1, 8) -> 65536 | _ -> 0 in
          if a 3 <> 0 then Guest.set_u32 (a 3) v;
          if a 4 <> 0 then Guest.set_u32 (a 4) 4;
          ret 0
      | Some _ -> if a 3 <> 0 then Guest.set_u32 (a 3) 0; ret 0
      | None -> ret (-ebadf))
  | 208 (* setsockopt *) -> ret 0
  | 210 (* shutdown *) -> ret 0
  | 206 (* sendto *) -> (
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
  | 207 (* recvfrom *) -> (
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
  | 211 | 212 (* sendmsg / recvmsg *) -> (
      match get_fd p (a 0) with
      | None -> ret (-ebadf)
      | Some f ->
          let msg = a 1 in
          let name = Guest.get_u64 msg and iov = Guest.get_u64 (msg + 16) and iovlen = Guest.get_u64 (msg + 24) in
          let iovs = List.init iovlen (fun i -> (Guest.get_u64 (iov + (16 * i)), Guest.get_u64 (iov + (16 * i) + 8))) in
          if nr = 211 then begin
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
  | 201 | 202 | 242 (* listen / accept *) -> ret (-eopnotsupp)
  | _ ->
      if not (Hashtbl.mem nsys nr) then begin
        Hashtbl.replace nsys nr ();
        Log.warn (fun m -> m "[%d] unimplemented syscall %d" p.pid nr)
      end;
      ret (-enosys)

(* ---------------- the thread loop ---------------- *)

let dump th =
  let r i = Guest.get th.ctx i in
  Log.err (fun m ->
      m "[%d/%d] fault: esr=%#x far=%#x pc=%#x sp=%#x lr=%#x x0=%#x x1=%#x x2=%#x" th.proc.pid th.tid
        (r Guest.r_esr) (r Guest.r_far) (r Guest.r_pc) (r Guest.r_sp) (r 30) (r 0) (r 1) (r 2))

let rec run th : unit Lwt.t =
  let rec loop n =
    if not th.alive then Lwt.return_unit
    else if n = 0 then Lwt.pause () >>= fun () -> run th
    else Guest.with_space th.proc.gspace (fun () -> step n)
  and step n =
    begin
      if th.pending <> [] then deliver_pending th;
      Guest.enter_space th.ctx th.proc.space;
      let esr = Guest.get th.ctx Guest.r_esr in
      let ec = (esr lsr 26) land 0x3f in
      if ec = 0x15 then begin
        incr syscalls;
        let nr = Guest.get th.ctx 8 in
        let pc_before = Guest.get th.ctx Guest.r_pc in
        let p = Lwt.catch (fun () -> syscall th nr) (function
          | Guest.Fault -> Lwt.return (-efault)
          | e ->
          Log.err (fun m -> m "[%d] syscall %d raised %s" th.proc.pid nr (Printexc.to_string e));
          Lwt.return (-eio)) in
        let finish r =
          if !trace then Log.info (fun m -> m "[%d/%d] sys %d(%#x, %#x, %#x) = %d" th.proc.pid th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2) r);
          (* min_int: no return value (execve replaced the image, or exit) *)
          if r <> min_int && Guest.get th.ctx Guest.r_pc = pc_before then Guest.set th.ctx 0 r
        in
        match Lwt.state p with
        | Lwt.Return r -> finish r; loop (n - 1)
        | Lwt.Fail e -> Lwt.fail e
        | Lwt.Sleep ->
            if !trace then Log.info (fun m -> m "[%d/%d] blocks in sys %d(%#x, %#x, %#x)" th.proc.pid th.tid nr (Guest.get th.ctx 0) (Guest.get th.ctx 1) (Guest.get th.ctx 2));
            p >>= fun r -> finish r; run th
      end
      else
        let far = Guest.get th.ctx Guest.r_far in
        let populated =
          (ec = 0x20 || ec = 0x21 || ec = 0x24 || ec = 0x25)
          && (far >= Guest.high_base
              || match th.proc.hvm with Some { cow = (clo, chi); _ } -> far >= clo && far < chi | None -> false)
          && (match th.proc.hvm with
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
        if !trace then Log.info (fun m -> m "[%d/%d] signal %d at pc=%#x addr=%#x" th.proc.pid th.tid signo (Guest.get th.ctx Guest.r_pc) addr);
        if th.sigmask land (1 lsl (signo - 1)) = 0 && deliver th signo ~code ~addr then loop (n - 1)
        else begin
          dump th;
          if th.proc.pid = !init_pid then Guest.console_write (Printf.sprintf "\r\n[kykeon] guest killed by signal %d; see log above\r\n" signo);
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
  init_pid := p.pid;
  p.cwd <- cwd;
  let o () = mkobj (Tty tty) in
  ignore (install_fd p (if stdin_null then mkobj Null else o ()));
  ignore (install_fd p (o ()));
  ignore (install_fd p (o ()));
  let th = new_thread ~tid:p.pid p (Guest.ctx_new ()) in
  do_execve th (List.hd argv) argv env >>= fun r ->
  if r < 0 then begin
    Log.err (fun m -> m "cannot execute %s: errno %d" (List.hd argv) (-r));
    Lwt.return (127 lsl 8)
  end
  else begin
    if p.threads <> [] then spawn_thread th;
    init_exit
  end
