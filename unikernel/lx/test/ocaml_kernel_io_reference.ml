(* Object read/write bodies copied from aabafbd. Runtime primitives below
   are instrumented; transport sending remains an explicit primitive. *)
open Lwt.Infix
let ( let* ) = Lwt.bind
exception Fault
let events = ref []
let failure = ref None
let index = ref 0
let emit name value =
  events := (name,value) :: !events;
  let i = !index in incr index; if Some i = !failure then raise Fault
let ints values = String.concat "," (List.map string_of_int values)
module Buffer = struct
  include Stdlib.Buffer
  let sub b off len = emit "buffer.sub" (ints [off;len]); sub b off len
  let clear b = emit "buffer.clear" ""; clear b
  let add_string b s = emit "buffer.add" s; add_string b s
end
module Guest = struct
  let memset a v n = emit "zero" (ints [a;v;n])
  let poke a s = emit ("poke:"^string_of_int a) s
  let set_u64 a v = emit "store64" (ints [a;v])
end
module Mirage_crypto_rng = struct
  let generate n = emit "random" (string_of_int n);
    if n > 1024 then invalid_arg "fixture random length";
    String.make n 'r'
end
module Tty = struct
  type t = { mutable ready : bool; mutable input : string }
  let readable t = t.ready
  let read t len = emit "tty.read" (string_of_int len);
    let n = min len (String.length t.input) in
    let s = String.sub t.input 0 n in t.input <- String.sub t.input n (String.length t.input-n); s
  let write _ data = emit "tty.write" data
end
let result = ref 3
let on_read = ref (fun () -> ())
module Vfs = struct
  type node = { ino : int; size : int }
  let size n = n.size
  let pread_guest _ position address length =
    emit "file.read" (ints [position;address;length]); Lwt.pause () >|= fun () -> !on_read (); !result
  let write_bytes _ position data off length =
    emit ("file.write:"^ints [position;off;length]) (Bytes.sub_string data off length); Lwt.pause () >|= fun () -> !on_read (); !result
end
type pipe = {pbuf : Buffer.t; mutable readers : int; mutable writers : int; mutable pgen : int}
type obj = { mutable k : okind; mutable fl : int; mutable pos : int }
and okind =
 | Reg of Vfs.node | Dirh of unit | Null | Zero | Rand | Tty of Tty.t
 | PipeR of pipe | PipeW of pipe | Sockpair of {rx : pipe; tx : pipe}
 | Event of {mutable cnt : int; sema : bool; mutable egen : int}
 | Timer of {mutable ticks : int; mutable next : int; interval : int}
 | Sock of sock | Epoll of unit
and sock = {stype : int; rx : Buffer.t; mutable serr : int; mutable eof : bool;
 mutable flow : unit option; mutable connecting : bool; udpq : (string*int*string) Queue.t}
let o_nonblock = 0o4000 and o_append = 0o2000
let eisdir=21 and eagain=11 and eintr=4 and einval=22 and ebadf=9 and epipe=32
let pipe_cap=65536
let shared_maps : (int,unit) Hashtbl.t = Hashtbl.create 4
let shared_mirror_write ino pos data = emit ("mirror:"^ints [ino;pos]) data
let notify () = emit "notify" ""
let tty_write = Tty.write
let clock = ref 20
let mono_ns () = emit "clock" ""; !clock
let after_wait = ref (fun () -> ())
let wait_success = ref false
let wait_until ?(deadline=max_int) _ cond =
  emit "wait" (string_of_int deadline);
  !after_wait ();
  emit "condition" (string_of_bool (Option.is_some (cond ())));
  Lwt.return (if !wait_success then `Ok () else `Interrupted)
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

and sock_send _ _ _ data _ = emit "socket.send" data; Lwt.return (String.length data)
