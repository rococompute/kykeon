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

let o_rdwr = 2
let mkobj ?(fl = o_rdwr) ?(path = "") k = { k; fl; pos = 0; refs = 1; opath = path }
